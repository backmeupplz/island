package follow

import (
	"bytes"
	"context"
	"crypto/mlkem"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"net/netip"
	"strings"
	"sync"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// Host is what the extension gives the follower: its keychain, its tunnel and
// its log. Calls must not block; the follower may call them under its lock.
type Host interface {
	// Keep writes one of the app's kept entries (nil deletes it).
	Keep(key string, value *string)
	// Apply hands the tunnel a new configuration and the edge's island address.
	Apply(config, edge string)
	// Restart sets the whole tunnel again, starting every handshake afresh.
	Restart(reason string)
	Log(category, message string, failed bool)
	// Kept reads the app's kept entries afresh.
	Kept() map[string]string
}

// The app's kept entries (lib/island/keeper.dart).
const (
	keptPrivateKey  = "island.private-key"
	keptMembership  = "island.membership"
	keptEdgeBase    = "island.edge-base"
	keptRoster      = "island.roster"
	keptPendingEdge = "island.pending-edge"
	keptPairs       = "island.pairs"
	keptHistory     = "island.history"
	keptHubEndpoint = "island.hub-endpoint"
	keptConfirmed   = "island.confirmed"
	keptNetwork     = "island.network"
)

// Kept lists every entry the extension reads, for the host to load.
var Kept = []string{keptPrivateKey, keptMembership, keptEdgeBase, keptRoster, keptPendingEdge, keptPairs, keptHistory, keptHubEndpoint, keptConfirmed, keptNetwork}

const (
	silentFor       = 5 * time.Minute
	oneSilentFor    = 15 * time.Minute
	restartEvery    = 10 * time.Minute
	confirmFor      = 60 * time.Second
	directoryEvery  = 30 * time.Second
	applyAgainAfter = 5 * time.Second
)

type waitingKey struct {
	previous string
	at       time.Time
	key      string
}

// Follower is the app's follow task (lib/follow) for one running tunnel.
type Follower struct {
	host Host

	mu     sync.Mutex
	done   chan struct{}
	busy   map[string]bool
	rerun  map[string]bool
	queues map[string]chan func()

	kept       map[string]string
	at         *Deployment
	member     bool
	privateKey string
	membership *pb.Membership
	edgeBase   string
	own        string
	address    string
	trusted    *pb.SignedRoster
	roster     *pb.Roster
	pairKeys   map[string]string
	homeDigest []byte
	reported   []string

	plan     *Plan
	last     *Plan
	applied  string
	failure  string
	keptKeys [2]string

	rotation     Rotation
	unheardSince time.Time
	edgeAlive    bool
	// edgeKeys keeps a rotation and a rejoin from crossing at the edge.
	edgeKeys sync.Mutex
	issued   int64

	answered    map[string]bool
	waiting     map[string]waitingKey
	confirmed   map[string]string
	handshakes  map[string]int64
	tried       time.Time
	failures    map[string]int
	retries     map[string]*time.Timer
	refused     map[string]bool
	pairingNote string

	since     time.Time
	restarted time.Time
	deferred  time.Time

	streamStop context.CancelFunc
}

// Start follows home with the app's kept entries until Stop.
func Start(host Host, kept map[string]string) *Follower {
	f := &Follower{
		host:      host,
		done:      make(chan struct{}),
		busy:      map[string]bool{},
		rerun:     map[string]bool{},
		queues:    map[string]chan func(){},
		answered:  map[string]bool{},
		waiting:   map[string]waitingKey{},
		confirmed: map[string]string{},
		failures:  map[string]int{},
		retries:   map[string]*time.Timer{},
		refused:   map[string]bool{},
		since:     time.Now(),
	}
	f.mu.Lock()
	f.load(kept, true)
	f.mu.Unlock()
	go f.rejoin("the tunnel started")
	f.every(rotationEvery, 0, func() { f.drop("rotation", f.rotate) })
	f.every(rotationEvery, 2*time.Second, func() { f.drop("pairing", f.pairHome) })
	f.every(rotationEvery, 0, func() { f.drop("roster", f.syncWithHome) })
	f.every(directoryEvery, time.Second, func() { f.drop("directory", f.homeDirectory) })
	return f
}

// Stop ends every timer, stream and pending retry.
func (f *Follower) Stop() {
	f.mu.Lock()
	defer f.mu.Unlock()
	select {
	case <-f.done:
		return
	default:
	}
	close(f.done)
	if f.streamStop != nil {
		f.streamStop()
	}
	for _, timer := range f.retries {
		timer.Stop()
	}
}

// Reload reads the app's kept entries again after the app changed them,
// under the lock, so no write of the follower's own falls between the read
// and the load.
func (f *Follower) Reload() {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !f.stopped() {
		f.load(f.host.Kept(), false)
	}
}

// ApplyFailed takes the extension's word that the last configuration did not
// reach the tunnel: the follower shows why and hands it over again in five
// seconds, as the app's applied store does.
func (f *Follower) ApplyFailed(why string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	f.applied = ""
	f.failure = why
	f.note("follow", "the tunnel did not take the configuration: "+why+"; again in 5 s", true)
	time.AfterFunc(applyAgainAfter, func() {
		f.mu.Lock()
		defer f.mu.Unlock()
		f.apply()
	})
}

// Wake reopens the stream, rejoins the edge and runs whatever fell due while
// the device slept.
func (f *Follower) Wake() {
	f.mu.Lock()
	f.openStream()
	f.mu.Unlock()
	go func() {
		f.rejoinNow("the device woke")
		go f.drop("rotation", f.rotate)
		f.drop("pairing", f.pairHome)
	}()
	go f.drop("directory", f.homeDirectory)
}

// NetworkChanged takes the device's addresses ("address interface#generation").
func (f *Follower) NetworkChanged(sites []string) {
	f.mu.Lock()
	before := f.reported
	f.reported = sites
	if before != nil && f.plan != nil {
		moved := f.plan.Moved(before, sites, time.Now())
		f.note("follow", moved.Said())
		f.setPlan(&moved.Plan)
		go f.rejoin("the network changed")
	}
	f.mu.Unlock()
	go f.again("directory", f.homeDirectory)
}

// Status is the status message the app's home screen reads, as JSON.
func (f *Follower) Status() []byte {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.plan == nil {
		return nil
	}
	var failure, pairing *string
	if f.failure != "" {
		failure = &f.failure
	}
	if f.pairingNote != "" {
		pairing = &f.pairingNote
	}
	text, _ := json.Marshal(f.plan.Message(failure, pairing, Restart{}))
	return text
}

func (f *Follower) stopped() bool {
	select {
	case <-f.done:
		return true
	default:
		return false
	}
}

func (f *Follower) every(period, first time.Duration, run func()) {
	go func() {
		if first > 0 {
			select {
			case <-time.After(first):
				run()
			case <-f.done:
				return
			}
		}
		ticker := time.NewTicker(period)
		defer ticker.Stop()
		for {
			select {
			case <-ticker.C:
				run()
			case <-f.done:
				return
			}
		}
	}()
}

// drop runs one at a time and drops a call that comes while one runs.
func (f *Follower) drop(name string, run func()) { f.once(name, run, false) }

// again runs one at a time, and a call that comes while one runs runs again
// right after it (the directory's moved).
func (f *Follower) again(name string, run func()) { f.once(name, run, true) }

func (f *Follower) once(name string, run func(), rerun bool) {
	f.mu.Lock()
	if f.stopped() {
		f.mu.Unlock()
		return
	}
	if f.busy[name] {
		f.rerun[name] = f.rerun[name] || rerun
		f.mu.Unlock()
		return
	}
	f.busy[name] = true
	f.mu.Unlock()
	for {
		run()
		f.mu.Lock()
		if !f.rerun[name] || f.stopped() {
			f.busy[name] = false
			delete(f.rerun, name)
			f.mu.Unlock()
			return
		}
		delete(f.rerun, name)
		f.mu.Unlock()
	}
}

// queue runs calls one after another in the order they came. Call it under
// the lock.
func (f *Follower) queue(name string, run func()) {
	jobs, ok := f.queues[name]
	if !ok {
		jobs = make(chan func(), 256)
		f.queues[name] = jobs
		go func() {
			for {
				select {
				case job := <-jobs:
					job()
				case <-f.done:
					return
				}
			}
		}()
	}
	select {
	case jobs <- run:
	default:
		f.note("follow", "too much to do: dropped a "+name+" step", true)
	}
}

func (f *Follower) note(category, message string, failed ...bool) {
	f.host.Log(category, message, len(failed) > 0 && failed[0])
}

func (f *Follower) keep(key string, value *string) {
	// A stopped follower writes nothing: the app may be forgetting the island.
	if f.stopped() {
		return
	}
	if value == nil {
		delete(f.kept, key)
	} else {
		f.kept[key] = *value
	}
	f.host.Keep(key, value)
}

func (f *Follower) keepText(key, value string) { f.keep(key, &value) }

func (f *Follower) keepJSON(key string, value any) {
	text, _ := json.Marshal(value)
	f.keepText(key, string(text))
}

// load reads held, deployment, roster and the rest from the kept entries, as
// the follow task's stores do when it starts. Called under the lock.
func (f *Follower) load(kept map[string]string, first bool) {
	f.kept = map[string]string{}
	for key, value := range kept {
		f.kept[key] = value
	}
	before := f.at
	wasMember, wasKey, wasMembership := f.member, f.privateKey, f.membership
	f.at = nil
	if raw, err := base64.StdEncoding.DecodeString(f.kept[keptNetwork]); err == nil {
		if at, ok := DecodeNetwork(raw); ok {
			f.at = at
		}
	}
	f.member = false
	f.membership = nil
	if raw, err := base64.StdEncoding.DecodeString(f.kept[keptMembership]); err == nil && f.kept[keptPrivateKey] != "" && f.kept[keptMembership] != "" {
		membership := &pb.Membership{}
		if proto.Unmarshal(raw, membership) == nil {
			f.member = true
			f.privateKey = f.kept[keptPrivateKey]
			f.membership = membership
			f.edgeBase = f.kept[keptEdgeBase]
			if f.edgeBase == "" {
				f.edgeBase = membership.GetEdge().GetPresharedKey()
				f.keepText(keptEdgeBase, f.edgeBase)
			}
		}
	}
	f.own, f.address = "", ""
	if f.member {
		f.own, _ = PublicKey(f.privateKey)
		f.address = f.membership.GetAddress()
	}
	wasTrusted, wasRoster := f.trusted, f.roster
	f.trusted, f.roster = nil, nil
	if raw, err := base64.StdEncoding.DecodeString(f.kept[keptRoster]); err == nil && len(raw) > 0 {
		signed := &pb.SignedRoster{}
		roster := &pb.Roster{}
		if proto.Unmarshal(raw, signed) == nil && proto.Unmarshal(signed.GetRoster(), roster) == nil {
			f.trusted, f.roster = signed, roster
		}
	}
	// The app may write a roster older than the one this follower moved on
	// to: on the same island, keep the newer one.
	if !first && wasRoster != nil && f.roster != nil && f.member == wasMember &&
		proto.Equal(f.membership, wasMembership) && f.roster.GetVersion() < wasRoster.GetVersion() {
		f.trusted, f.roster = wasTrusted, wasRoster
		raw, _ := proto.Marshal(wasTrusted)
		f.keepText(keptRoster, base64.StdEncoding.EncodeToString(raw))
	}
	f.pairKeys = f.keptMap(keptPairs)
	f.confirmed = f.keptMap(keptConfirmed)
	if first && f.member {
		if pending := f.kept[keptPendingEdge]; pending != "" {
			f.rotation = Rotation{Fallback: pending, Switched: time.Now()}
		}
	}
	heldChanged := first || f.member != wasMember || f.privateKey != wasKey || !proto.Equal(f.membership, wasMembership)
	switch {
	case heldChanged:
		f.setPlan(f.fresh())
	case f.plan != nil && f.at != nil && !sameDeployment(before, f.at):
		repinned := f.plan.Repinned(f.at)
		f.setPlan(&repinned)
	}
	if heldChanged || !sameDeployment(before, f.at) {
		f.openStream()
	}
	if f.roster != nil {
		roster := f.roster
		f.queue("roster", func() { f.followNetwork(roster, nil) })
	}
}

func sameDeployment(one, other *Deployment) bool {
	if one == nil || other == nil {
		return one == other
	}
	return bytes.Equal(EncodeNetwork(one), EncodeNetwork(other))
}

func (f *Follower) keptMap(key string) map[string]string {
	found := map[string]string{}
	if text := f.kept[key]; text != "" {
		var raw map[string]any
		if json.Unmarshal([]byte(text), &raw) == nil {
			for name, value := range raw {
				found[name] = fmt.Sprint(value)
			}
		}
	}
	return found
}

func (f *Follower) history() []*pb.SignedRoster {
	var listed []string
	if json.Unmarshal([]byte(f.kept[keptHistory]), &listed) != nil {
		return nil
	}
	var found []*pb.SignedRoster
	for _, each := range listed {
		raw, err := base64.StdEncoding.DecodeString(each)
		signed := &pb.SignedRoster{}
		if err == nil && proto.Unmarshal(raw, signed) == nil {
			found = append(found, signed)
		}
	}
	return found
}

func (f *Follower) keepRoster(signed *pb.SignedRoster) {
	raw, _ := proto.Marshal(signed)
	f.keepText(keptRoster, base64.StdEncoding.EncodeToString(raw))
	kept := append(f.history(), signed)
	if len(kept) > 32 {
		kept = kept[len(kept)-32:]
	}
	var listed []string
	for _, each := range kept {
		raw, _ := proto.Marshal(each)
		listed = append(listed, base64.StdEncoding.EncodeToString(raw))
	}
	f.keepJSON(keptHistory, listed)
}

func startedAfresh() string {
	random := make([]byte, 16)
	_, _ = rand.Read(random)
	return base64.StdEncoding.EncodeToString(random)
}

func (f *Follower) fresh() *Plan {
	if !f.member || f.at == nil {
		return nil
	}
	planned := MembershipPlan(f.membership, f.privateKey, f.at)
	if planned == nil {
		return nil
	}
	next := *planned
	if hub := f.kept[keptHubEndpoint]; hub != "" {
		next = next.MovedHub(hub)
	}
	next.Start = startedAfresh()
	return &next
}

func (f *Follower) approved() bool {
	return f.at != nil && f.own != "" && (!f.at.Lockdown() || Admitting(f.roster, f.own) != nil)
}

// setPlan takes a new plan, keeps changed keys and applies its configuration.
// Called under the lock.
func (f *Follower) setPlan(next *Plan) {
	f.plan = next
	if next == nil {
		return
	}
	keys := [2]string{next.Edge.PresharedKey, next.Hub.PresharedKey}
	if keys != f.keptKeys {
		f.keptKeys = keys
		if f.membership != nil && (f.membership.GetEdge().GetPresharedKey() != keys[0] || f.membership.GetHub().GetPresharedKey() != keys[1]) {
			membership := proto.Clone(f.membership).(*pb.Membership)
			membership.Edge.PresharedKey = keys[0]
			membership.Hub.PresharedKey = keys[1]
			f.membership = membership
			raw, _ := proto.Marshal(membership)
			f.keepText(keptMembership, base64.StdEncoding.EncodeToString(raw))
		}
	}
	f.apply()
}

func (f *Follower) apply() {
	if f.plan == nil || f.stopped() {
		return
	}
	config := f.plan.Config()
	if config == f.applied {
		return
	}
	changes := f.plan.ChangesFrom(f.last)
	f.host.Apply(config, strings.Split(f.plan.Edge.AllowedIps[0], "/")[0])
	f.applied = config
	f.failure = ""
	f.since = time.Now()
	last := *f.plan
	f.last = &last
	f.note("follow", "applied: "+changes)
}

func (f *Follower) rekeyEdge(key string) {
	if f.plan != nil {
		next := f.plan.RekeyedEdge(key)
		f.setPlan(&next)
	}
}

func (f *Follower) rekeyHub(key string) {
	if f.plan != nil {
		next := f.plan.RekeyedHub(key)
		f.setPlan(&next)
	}
}

func (f *Follower) rekeyFellow(publicKey, key string) {
	f.pairKeys[publicKey] = key
	f.keepJSON(keptPairs, f.pairKeys)
	if f.plan != nil {
		next := f.plan.RekeyedFellow(publicKey, key)
		f.setPlan(&next)
	}
}

// Heard takes each peer's last handshake, base64 key to Unix milliseconds (0
// for never), or nil when the tunnel cannot say; the extension reads them
// every five seconds, as the follow task's report.
func (f *Follower) Heard(read map[string]int64) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() || f.plan == nil {
		return
	}
	now := time.Now()
	if read != nil {
		routed := f.plan.Routed(read, now)
		f.setPlan(&routed)
		f.rotationHeard(read, now)
		f.pairingHeard(read, now)
		alive := fresh(read[f.plan.Edge.PublicKey], now)
		if f.edgeAlive && !alive {
			go f.rejoin("the edge link went silent")
		}
		f.edgeAlive = alive
	}
	f.watch(read, now)
}

// watch is the watchdog (lib/follow/follower.dart, applied's watch).
func (f *Follower) watch(read map[string]int64, now time.Time) {
	if f.applied == "" {
		return
	}
	quiet := func(key string) time.Time {
		if heard := unixMilli(read[key]); heard.After(f.since) {
			return heard
		}
		return f.since
	}
	home, edge := quiet(f.plan.Hub.PublicKey), quiet(f.plan.Edge.PublicKey)
	latest, oldest, silentKey, silentName := home, edge, f.plan.Edge.PublicKey, "the edge"
	if edge.After(home) {
		latest, oldest, silentKey, silentName = edge, home, f.plan.Hub.PublicKey, "home"
	}
	heardSinceRestart := unixMilli(read[silentKey]).After(f.restarted)
	reason := ""
	switch {
	case now.Sub(latest) > silentFor:
		reason = fmt.Sprintf("neither home nor the edge has answered for %d min", int(now.Sub(latest).Minutes()))
	case now.Sub(oldest) > oneSilentFor && (heardSinceRestart || f.restarted.IsZero()):
		reason = fmt.Sprintf("%s has not answered for %d min while the other link works", silentName, int(now.Sub(oldest).Minutes()))
	}
	if reason == "" {
		return
	}
	if now.Sub(f.restarted) <= restartEvery {
		if now.Sub(f.deferred) > restartEvery {
			f.deferred = now
			f.note("watchdog", fmt.Sprintf("%s; the last restart was %d min ago, so it waits", reason, int(now.Sub(f.restarted).Minutes())))
		}
		return
	}
	f.restarted = now
	f.since = now
	f.note("watchdog", "restarting the tunnel: "+reason)
	f.host.Restart(reason)
	go f.rejoin("the tunnel started")
}

// rotationHeard is the rotation store's handshake check. Called under the lock.
func (f *Follower) rotationHeard(read map[string]int64, now time.Time) {
	handshake := read[f.plan.Edge.PublicKey]
	if handshake > 0 {
		f.unheardSince = time.Time{}
	} else if f.unheardSince.IsZero() {
		f.unheardSince = now
	}
	judged := handshake
	if !f.unheardSince.IsZero() {
		judged = f.unheardSince.UnixMilli()
	}
	switch {
	case f.rotation.Heard(handshake):
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
	case f.member && f.rotation.Stale(judged, now):
		key, next := f.rotation.Cycled(f.plan.Edge.PresharedKey, f.edgeBase, now)
		f.note("follow", fmt.Sprintf("no handshake with the edge for %d s: trying key %d of %d", int(staleAfter.Seconds()), indexOf(next.Cycle, key)+1, len(next.Cycle)))
		f.rotation = next
		f.rekeyEdge(key)
	}
}

func indexOf(list []string, item string) int {
	for at, each := range list {
		if each == item {
			return at
		}
	}
	return -1
}

var transient = map[codes.Code]bool{codes.Unavailable: true, codes.DeadlineExceeded: true, codes.Unknown: true, codes.Canceled: true}

// rotate gives the edge link a new key (lib/follow/rotator.dart).
func (f *Follower) rotate() {
	f.edgeKeys.Lock()
	defer f.edgeKeys.Unlock()
	f.mu.Lock()
	if !f.member || f.plan == nil || f.at == nil {
		f.mu.Unlock()
		return
	}
	at, island, base, current := f.at, f.address, f.edgeBase, f.plan.Edge.PresharedKey
	f.mu.Unlock()
	next, outcome, err := rotateEdge(at, island, base, func(key string) {
		f.mu.Lock()
		f.keepText(keptPendingEdge, key)
		f.mu.Unlock()
	})
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	switch {
	case err != nil:
		f.note("follow", "rotating the edge's key: "+described(err))
	case outcome == "confirmed":
		f.rekeyEdge(next)
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
	case outcome == "unanswered":
		f.note("follow", "the edge did not confirm the new key: using it, the old one kept as a fallback")
		f.rekeyEdge(next)
		f.rotation = Rotation{Fallback: current, Switched: time.Now()}
	default:
		f.note("follow", "the edge refused to confirm a new key")
		f.keep(keptPendingEdge, nil)
	}
}

func rotateEdge(at *Deployment, island, base string, aside func(string)) (string, string, error) {
	conn, err := islandConn(at, island, base)
	if err != nil {
		return "", "", err
	}
	defer conn.Close()
	client := pb.NewIslandClient(conn)
	key, public, err := MlKemKeyPair()
	if err != nil {
		return "", "", err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	response, err := client.Rotate(ctx, &pb.RotateRequest{KemPublicKey: public})
	cancel()
	if err != nil {
		return "", "", err
	}
	secret, err := Decapsulate(key, response.GetKemCiphertext())
	if err != nil {
		return "", "", err
	}
	next, err := RotatedFrom(secret, base)
	if err != nil {
		return "", "", err
	}
	aside(next)
	deadline := time.Now().Add(confirmFor)
	for {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		_, err := client.Confirm(ctx, &pb.ConfirmRequest{Rotation: response.GetRotation()})
		cancel()
		if err == nil {
			return next, "confirmed", nil
		}
		if !transient[status.Code(err)] {
			return "", "refused", nil
		}
		if time.Now().After(deadline) {
			return next, "unanswered", nil
		}
		time.Sleep(3 * time.Second)
	}
}

// rejoin puts the edge link back on its base key, the edge first
// (lib/follow/wake.dart); a failure waits for the next event.
func (f *Follower) rejoin(why string) {
	// A rejoin asked for while one runs runs again after it: the one running
	// may be on a path that just went away.
	f.again("rejoin", func() { f.rejoinNow(why) })
}

// rejoinNow rejoins at once, waiting only for a rotation or rejoin that holds
// the edge's keys, so a wake pairs only after its own rejoin.
func (f *Follower) rejoinNow(why string) {
	f.edgeKeys.Lock()
	defer f.edgeKeys.Unlock()
	f.mu.Lock()
	if !f.member || f.at == nil || f.own == "" || f.stopped() {
		f.mu.Unlock()
		return
	}
	// The edge takes only a rejoin issued later than the last one.
	f.issued = max(time.Now().Unix(), f.issued+1)
	at, own, base, issued := f.at, f.own, f.edgeBase, f.issued
	f.mu.Unlock()
	err := rejoinEdge(at, own, base, issued)
	f.mu.Lock()
	defer f.mu.Unlock()
	switch {
	case f.stopped():
	case err != nil:
		f.note("follow", why+": the edge was not rejoined: "+described(err)+"; again on the next event")
	case f.own == own && f.edgeBase == base:
		f.rekeyEdge(base)
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
		f.note("follow", why+": rejoined the edge on the base key")
	}
}

func rejoinEdge(at *Deployment, own, base string, issued int64) error {
	conn, err := grpc.NewClient(target(at.Host, at.Port),
		grpc.WithTransportCredentials(pinnedTLS(at.Certificate)),
		grpc.WithContextDialer(publicDial))
	if err != nil {
		return err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_, err = pb.NewEnrolmentClient(conn).Rejoin(ctx, &pb.RejoinRequest{PublicKey: own, IssuedUnix: issued, Proof: RejoinProof(base, own, issued)})
	return err
}

// pairer holds what pairing needs (lib/follow/pairer.dart).
type pairer struct {
	at      *Deployment
	own     string
	address string
	private string
	base    string
}

func (f *Follower) pairer() *pairer {
	if f.at == nil || f.own == "" || !f.member {
		return nil
	}
	return &pairer{at: f.at, own: f.own, address: f.address, private: f.privateKey, base: f.edgeBase}
}

func (p *pairer) proofKey(peer string) (string, error) {
	shared, err := X25519(p.private, peer)
	if err != nil {
		return "", err
	}
	defer clear(shared)
	return IdentityProofKey(shared, p.own, peer)
}

func (p *pairer) edge() (pb.IslandClient, func(), error) {
	conn, err := islandConn(p.at, p.address, p.base)
	if err != nil {
		return nil, nil, err
	}
	return pb.NewIslandClient(conn), func() { conn.Close() }, nil
}

func (p *pairer) viaEdge(offer *pb.PairRequest) (*pb.PairResponse, error) {
	client, closing, err := p.edge()
	if err != nil {
		return nil, err
	}
	defer closing()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	return client.Pair(ctx, offer)
}

func (p *pairer) viaHub(offer *pb.PairRequest) (*pb.PairResponse, error) {
	conn, err := plainConn(p.at.HubAddress, p.at.DeliverPort, p.address)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	response, err := pb.NewHubClient(conn).Pair(ctx, &pb.HubPairRequest{Offer: offer})
	return response.GetAnswer(), err
}

func (p *pairer) viaMachine(address string) func(*pb.PairRequest) (*pb.PairResponse, error) {
	return func(offer *pb.PairRequest) (*pb.PairResponse, error) {
		conn, err := plainConn(address, p.at.DeliverPort, p.address)
		if err != nil {
			return nil, err
		}
		defer conn.Close()
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		response, err := pb.NewMachineClient(conn).Pair(ctx, &pb.MachinePairRequest{Offer: offer})
		return response.GetAnswer(), err
	}
}

// initiate offers a new pair key to peer and returns it once proven.
func (p *pairer) initiate(peer string, silent bool, hub *HubSigning, machine string) (string, error) {
	identity, err := p.proofKey(peer)
	if err != nil {
		return "", err
	}
	type offered struct {
		key      *mlkem.DecapsulationKey768
		public   []byte
		response *pb.PairResponse
	}
	offer := func(send func(*pb.PairRequest) (*pb.PairResponse, error)) (offered, error) {
		key, public, err := MlKemKeyPair()
		if err != nil {
			return offered{}, err
		}
		issued := time.Now().Unix()
		response, err := send(&pb.PairRequest{
			PeerKey:      peer,
			KemPublicKey: public,
			IssuedUnix:   issued,
			Proof:        PairMac(identity, OfferBytes(p.own, peer, public, issued)),
		})
		return offered{key, public, response}, err
	}
	var made offered
	switch {
	case machine != "":
		made, err = offer(p.viaMachine(machine))
	case hub != nil && !silent:
		made, err = offer(p.viaHub)
		if err != nil {
			made, err = offer(p.viaEdge)
		}
	default:
		made, err = offer(p.viaEdge)
	}
	if err != nil {
		return "", err
	}
	answer := AnswerBytes(p.own, peer, made.public, made.response.GetKemCiphertext())
	var trusted bool
	if hub != nil {
		ed, _ := base64.StdEncoding.DecodeString(hub.Ed25519)
		ml, _ := base64.StdEncoding.DecodeString(hub.MlDsa)
		trusted = LockVerify(ed, ml, answer, made.response.GetEd25519Signature(), made.response.GetMlDsaSignature())
	} else {
		trusted = bytes.Equal(PairMac(identity, answer), made.response.GetProof()) && len(made.response.GetProof()) > 0
	}
	if !trusted {
		return "", fmt.Errorf("the answer carries no valid proof")
	}
	secret, err := Decapsulate(made.key, made.response.GetKemCiphertext())
	if err != nil {
		return "", err
	}
	return PairedFor(secret, p.own, peer), nil
}

func (p *pairer) respond(offer *pb.PairOffer, identity string) (string, error) {
	client, closing, err := p.edge()
	if err != nil {
		return "", err
	}
	defer closing()
	ciphertext, secret, err := Encapsulate(offer.GetKemPublicKey())
	if err != nil {
		return "", err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	_, err = client.Answer(ctx, &pb.AnswerRequest{
		Offer:         offer.GetOffer(),
		KemCiphertext: ciphertext,
		Proof:         PairMac(identity, AnswerBytes(offer.GetFromKey(), p.own, offer.GetKemPublicKey(), ciphertext)),
	})
	if err != nil {
		return "", err
	}
	return PairedFor(secret, p.own, offer.GetFromKey()), nil
}

// adopted takes a new pair key and waits for a handshake on it. Called under
// the lock.
func (f *Follower) adopted(peer, previous, key string) {
	before, waited := f.waiting[peer]
	if waited {
		previous = before.previous
	} else if confirmed, ok := f.confirmed[peer]; ok {
		previous = confirmed
	}
	f.waiting[peer] = waitingKey{previous: previous, at: time.Now(), key: key}
	if f.plan != nil && peer == f.plan.Hub.PublicKey {
		f.rekeyHub(key)
	} else {
		f.rekeyFellow(peer, key)
	}
}

// pairingHeard is the pairing store's handshake check. Called under the lock.
func (f *Follower) pairingHeard(read map[string]int64, now time.Time) {
	f.handshakes = read
	keys := map[string]string{f.plan.Hub.PublicKey: f.plan.Hub.PresharedKey}
	for _, fellow := range f.plan.Neighbours {
		keys[fellow.PublicKey] = fellow.PresharedKey
	}
	changed := false
	for peer, key := range keys {
		last := unixMilli(read[peer])
		expecting, waiting := f.waiting[peer]
		var after bool
		if waiting {
			after = last.After(expecting.at) && key == expecting.key
		} else {
			_, known := f.confirmed[peer]
			after = !known && read[peer] > 0 && now.Sub(last) < 2*time.Minute
		}
		if after {
			if f.confirmed[peer] != key {
				f.confirmed[peer] = key
				changed = true
			}
			delete(f.waiting, peer)
		}
	}
	if changed {
		f.keepJSON(keptConfirmed, f.confirmed)
	}
	for peer, pending := range f.waiting {
		if now.Sub(pending.at) > 3*time.Minute {
			delete(f.waiting, peer)
			f.note("follow", "no handshake on the new key with "+short(peer)+" for three minutes: back to the previous key")
			if peer == f.plan.Hub.PublicKey {
				f.rekeyHub(pending.previous)
			} else {
				f.rekeyFellow(peer, pending.previous)
			}
		}
	}
	if home := read[f.plan.Hub.PublicKey]; f.pairingNote != "" && home > 0 && now.Sub(unixMilli(home)) < PlanFreshFor {
		f.pairingNote = ""
	}
	if !f.plan.HubFresh && now.Sub(f.tried) > 30*time.Second {
		go f.drop("pairing", f.pairHome)
	}
}

func short(key string) string {
	if len(key) > 8 {
		return key[:8]
	}
	return key
}

// pairHome pairs with home, then with the neighbours this side offers to.
func (f *Follower) pairHome() {
	f.mu.Lock()
	made := f.pairer()
	if !f.approved() || f.plan == nil || made == nil || f.stopped() {
		f.mu.Unlock()
		return
	}
	now := time.Now()
	f.tried = now
	hub, previous := f.plan.Hub.PublicKey, f.plan.Hub.PresharedKey
	silent := now.Sub(unixMilli(f.handshakes[hub])) > 3*time.Minute
	signing := f.at.HubSigning
	var neighbours []Fellow
	for _, fellow := range f.plan.Neighbours {
		if (fellow.Machine || made.own < fellow.PublicKey) && !f.refused[fellow.PublicKey] && f.retries[fellow.PublicKey] == nil {
			neighbours = append(neighbours, fellow)
		}
	}
	f.mu.Unlock()
	key, err := made.initiate(hub, silent, &signing, "")
	f.mu.Lock()
	if err != nil {
		f.note("follow", "pairing with home failed: "+described(err))
		f.pairingNote = "Pairing with home failed: " + described(err)
	} else if !f.stopped() {
		f.adopted(hub, previous, key)
		f.note("follow", "paired with home: a new key for the home link")
		f.pairingNote = ""
	}
	f.mu.Unlock()
	for _, fellow := range neighbours {
		f.pairWith(made, fellow)
	}
}

func (f *Follower) pairWith(made *pairer, fellow Fellow) {
	peer := fellow.PublicKey
	machine := ""
	if fellow.Machine {
		machine = fellow.Address
	}
	key, err := made.initiate(peer, false, nil, machine)
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	if err == nil {
		f.adopted(peer, fellow.PresharedKey, key)
		delete(f.failures, peer)
		if timer := f.retries[peer]; timer != nil {
			timer.Stop()
			delete(f.retries, peer)
		}
		return
	}
	// The edge lists only members, so only a member's refusal can be lifted.
	if status.Code(err) == codes.PermissionDenied && !fellow.Machine {
		delete(f.failures, peer)
		if timer := f.retries[peer]; timer != nil {
			timer.Stop()
			delete(f.retries, peer)
		}
		f.unconfirmed(peer)
		if !f.refused[peer] {
			f.refused[peer] = true
			f.note("follow", "the edge refuses pairing with "+fellow.Name+": "+described(err)+"; not offering again until it lists it")
		}
		return
	}
	f.failures[peer]++
	wait := retryAfter(f.failures[peer])
	if timer := f.retries[peer]; timer != nil {
		timer.Stop()
	}
	var timer *time.Timer
	timer = time.AfterFunc(wait, func() {
		f.mu.Lock()
		defer f.mu.Unlock()
		if f.retries[peer] == timer {
			delete(f.retries, peer)
		}
		f.queue("fellow", func() { f.pairFellow(peer) })
	})
	f.retries[peer] = timer
	f.unconfirmed(peer)
	if fellow.Machine {
		f.note("follow", fmt.Sprintf("pairing with %s failed: %s; trying again in %d s", fellow.Name, described(err), int(wait.Seconds())))
	}
}

// pairFellow pairs again with one neighbour, as fellowPairingDue.
func (f *Follower) pairFellow(peer string) {
	f.mu.Lock()
	made := f.pairer()
	fellow, found := f.neighbour(peer)
	if !f.approved() || made == nil || !found || f.refused[peer] || f.stopped() {
		delete(f.failures, peer)
		f.mu.Unlock()
		return
	}
	f.mu.Unlock()
	f.pairWith(made, fellow)
}

func (f *Follower) neighbour(peer string) (Fellow, bool) {
	if f.plan == nil {
		return Fellow{}, false
	}
	for _, fellow := range f.plan.Neighbours {
		if fellow.PublicKey == peer {
			return fellow, true
		}
	}
	return Fellow{}, false
}

// unconfirmed sends a direct neighbour through home after a failed pairing.
// Called under the lock.
func (f *Follower) unconfirmed(peer string) {
	if f.plan == nil || !f.plan.Direct[peer] {
		return
	}
	fellow, _ := f.neighbour(peer)
	f.note("follow", "pairing with "+fellow.Name+" failed while direct: through home until it answers again")
	next := f.plan.Unconfirmed(peer, time.Now())
	f.setPlan(&next)
}

// startedAgain pairs at once with a neighbour that started again. Called under
// the lock.
func (f *Follower) startedAgain(peer string) {
	fellow, found := f.neighbour(peer)
	if f.own == "" || !found || f.refused[peer] || !(fellow.Machine || f.own < peer) {
		return
	}
	if timer := f.retries[peer]; timer != nil {
		timer.Stop()
		delete(f.retries, peer)
	}
	f.queue("fellow", func() { f.pairFellow(peer) })
}

// offered answers neighbours' pair offers the edge relays.
func (f *Follower) offered(offers []*pb.PairOffer) {
	f.mu.Lock()
	made := f.pairer()
	if made == nil || f.plan == nil {
		f.mu.Unlock()
		return
	}
	keys := map[string]string{}
	for _, fellow := range f.plan.Neighbours {
		keys[fellow.PublicKey] = fellow.PresharedKey
	}
	f.mu.Unlock()
	now := time.Now()
	if len(offers) > 16 {
		offers = offers[:16]
	}
	for _, offer := range offers {
		current, known := keys[offer.GetFromKey()]
		identity, err := made.proofKey(offer.GetFromKey())
		if err != nil {
			continue
		}
		issued := offer.GetIssuedUnix()
		timely := abs(now.Unix()-issued) <= 30
		proven := bytes.Equal(PairMac(identity, OfferBytes(offer.GetFromKey(), made.own, offer.GetKemPublicKey(), issued)), offer.GetProof()) && len(offer.GetProof()) > 0
		digest := sha256.Sum256(offer.GetKemPublicKey())
		seen := hex.EncodeToString(digest[:])
		f.mu.Lock()
		if len(f.answered) > 1024 {
			f.answered = map[string]bool{}
		}
		fresh := !f.answered[seen]
		f.answered[seen] = true
		f.mu.Unlock()
		if !fresh || !timely || !known || !proven {
			continue
		}
		key, err := made.respond(offer, identity)
		if err != nil {
			continue
		}
		f.mu.Lock()
		if !f.stopped() {
			f.adopted(offer.GetFromKey(), current, key)
		}
		f.mu.Unlock()
	}
}

func abs(value int64) int64 {
	if value < 0 {
		return -value
	}
	return value
}

// openStream holds the edge's WatchMembers stream (lib/follow/streams.dart).
// Called under the lock.
func (f *Follower) openStream() {
	if f.streamStop != nil {
		f.streamStop()
		f.streamStop = nil
	}
	if !f.member || f.at == nil || f.stopped() {
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	f.streamStop = cancel
	at, island, base := f.at, f.address, f.edgeBase
	go func() {
		for ctx.Err() == nil {
			f.watchMembers(ctx, at, island, base)
			select {
			case <-time.After(3 * time.Second):
			case <-ctx.Done():
			}
		}
	}()
}

func (f *Follower) watchMembers(ctx context.Context, at *Deployment, island, base string) {
	conn, err := islandConn(at, island, base)
	if err != nil {
		return
	}
	defer conn.Close()
	stream, err := pb.NewIslandClient(conn).WatchMembers(ctx, &pb.WatchMembersRequest{})
	if err != nil {
		return
	}
	for {
		response, err := stream.Recv()
		if err != nil {
			return
		}
		f.mu.Lock()
		if response.Directory != nil {
			signed := response.Directory
			f.queue("plan", func() { f.directoryHeard(signed, false) })
		}
		if response.Roster != nil {
			signed := response.Roster
			f.queue("roster", func() { f.edgeRosterHeard(signed) })
		}
		neighbours := response.GetNeighbours()
		f.queue("plan", func() { f.met(neighbours) })
		if len(response.GetOffers()) > 0 {
			offers := response.GetOffers()
			f.queue("offers", func() { f.offered(offers) })
		}
		f.mu.Unlock()
	}
}

func (f *Follower) met(neighbours []*pb.Neighbour) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, neighbour := range neighbours {
		delete(f.refused, neighbour.GetPublicKey())
	}
	if f.plan == nil || f.at == nil {
		return
	}
	var fellows []Fellow
	for _, neighbour := range neighbours {
		if fellow := NeighbourFellow(neighbour, f.roster, f.at); fellow != nil {
			fellows = append(fellows, *fellow)
		}
	}
	next := f.plan.Met(fellows, f.pairKeys)
	f.setPlan(&next)
}

// located verifies a signed directory (lib/follow/directory.dart).
func located(signed *pb.SignedDirectory, at *Deployment, now time.Time, fromHome bool) *Located {
	listed := &pb.Directory{}
	if proto.Unmarshal(signed.GetDirectory(), listed) != nil {
		return nil
	}
	ed, _ := base64.StdEncoding.DecodeString(at.HubSigning.Ed25519)
	ml, _ := base64.StdEncoding.DecodeString(at.HubSigning.MlDsa)
	message := append([]byte("island/v1 directory\x00"), signed.GetDirectory()...)
	seen := LocatedFrom(listed, at, now, fromHome)
	if seen == nil || !LockVerify(ed, ml, message, signed.GetEd25519Signature(), signed.GetMlDsaSignature()) {
		return nil
	}
	return seen
}

func (f *Follower) directoryHeard(signed *pb.SignedDirectory, fromHome bool) {
	f.mu.Lock()
	at := f.at
	f.mu.Unlock()
	if at == nil {
		return
	}
	seen := located(signed, at, time.Now(), fromHome)
	if seen == nil {
		return
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.plan == nil || f.stopped() {
		return
	}
	if fromHome {
		current := *f.plan
		next := current.Located(seen, f.at.Machines, f.pairKeys, f.own)
		again := current.StartedAgain(seen)
		first := current.FirstStarted(seen)
		for _, fellow := range current.Neighbours {
			if current.Direct[fellow.PublicKey] && !next.Direct[fellow.PublicKey] {
				if again[fellow.PublicKey] {
					f.note("follow", fellow.Name+" started again: through home until it answers")
				} else {
					f.note("follow", fellow.Name+" goes through home until it answers on the new path")
				}
			}
		}
		f.setPlan(&next)
		for key := range again {
			f.startedAgain(key)
		}
		for key := range first {
			f.startedAgain(key)
		}
		return
	}
	f.homeDigest = seen.RosterDigest
	if seen.RosterVersion > f.roster.GetVersion() {
		go f.drop("roster", f.syncWithHome)
	}
	if seen.Hub != nil && *seen.Hub != f.kept[keptHubEndpoint] {
		f.keepText(keptHubEndpoint, *seen.Hub)
	}
	next := f.plan.Located(seen, nil, nil, f.own)
	f.setPlan(&next)
}

func (f *Follower) edgeRosterHeard(signed *pb.SignedRoster) {
	f.mu.Lock()
	vouched := f.homeDigest != nil && bytes.Equal(RosterDigest(signed.GetRoster()), f.homeDigest)
	f.mu.Unlock()
	if vouched {
		f.rosterHeard(signed)
	} else {
		go f.drop("roster", f.syncWithHome)
	}
}

// rosterHeard verifies a roster against the trusted one and takes it.
func (f *Follower) rosterHeard(signed *pb.SignedRoster) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.at == nil || (f.trusted != nil && bytes.Equal(f.trusted.GetRoster(), signed.GetRoster())) {
		return
	}
	accepted := Verified(signed, f.trusted, f.at)
	if accepted == nil {
		return
	}
	moved := !bytes.Equal(accepted.GetNetwork(), f.roster.GetNetwork())
	stored := signed
	if !moved {
		stored = proto.Clone(signed).(*pb.SignedRoster)
		stored.Network = nil
	}
	f.keepRoster(stored)
	f.trusted, f.roster = signed, accepted
	var carried []byte
	if moved {
		carried = signed.GetNetwork()
	}
	f.queue("network", func() { f.followNetwork(accepted, carried) })
}

// followNetwork takes the network descriptor a roster names.
func (f *Follower) followNetwork(roster *pb.Roster, carried []byte) {
	f.mu.Lock()
	named, at := roster.GetNetwork(), f.at
	if len(named) == 0 || at == nil || bytes.Equal(NetworkDigest(EncodeNetwork(at)), named) {
		f.mu.Unlock()
		return
	}
	var found []byte
	if carried != nil && bytes.Equal(NetworkDigest(carried), named) {
		found = carried
	}
	for _, kept := range f.history() {
		if found == nil && len(kept.GetNetwork()) > 0 && bytes.Equal(NetworkDigest(kept.GetNetwork()), named) {
			found = kept.GetNetwork()
		}
	}
	island := f.address
	f.mu.Unlock()
	if found == nil {
		var after uint64
		for found == nil {
			batch, err := hubHistory(at, island, after)
			if err != nil || len(batch) == 0 {
				break
			}
			for _, signed := range batch {
				if found == nil && bytes.Equal(NetworkDigest(signed.GetNetwork()), named) {
					found = signed.GetNetwork()
				}
			}
			after = rosterVersion(batch[len(batch)-1])
		}
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	next, ok := DecodeNetwork(found)
	if found == nil || !ok {
		f.note("follow", "the roster names a network descriptor this device does not hold yet")
		return
	}
	f.keepText(keptNetwork, base64.StdEncoding.EncodeToString(found))
	f.note("follow", "took the network descriptor the roster names")
	f.at = next
	if f.plan != nil {
		repinned := f.plan.Repinned(next)
		f.setPlan(&repinned)
	} else {
		f.setPlan(f.fresh())
	}
	f.openStream()
}

func rosterVersion(signed *pb.SignedRoster) uint64 {
	roster := &pb.Roster{}
	_ = proto.Unmarshal(signed.GetRoster(), roster)
	return roster.GetVersion()
}

func hubCall[T any](at *Deployment, island string, call func(context.Context, pb.HubClient) (T, error)) (T, error) {
	var none T
	conn, err := plainConn(at.HubAddress, at.DeliverPort, island)
	if err != nil {
		return none, err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	return call(ctx, pb.NewHubClient(conn))
}

func hubHistory(at *Deployment, island string, after uint64) ([]*pb.SignedRoster, error) {
	return hubCall(at, island, func(ctx context.Context, hub pb.HubClient) ([]*pb.SignedRoster, error) {
		response, err := hub.History(ctx, &pb.HistoryRequest{After: after})
		return response.GetRosters(), err
	})
}

// syncWithHome reads newer rosters from home, or from the edge while home
// does not answer, and hands home the ones it lacks.
func (f *Follower) syncWithHome() {
	f.mu.Lock()
	at, island, base, member, approved := f.at, f.address, f.edgeBase, f.member, f.approved()
	f.mu.Unlock()
	if at == nil {
		return
	}
	if approved && f.syncWithHub(at, island) == nil {
		return
	}
	if !member {
		return
	}
	conn, err := islandConn(at, island, base)
	if err != nil {
		return
	}
	defer conn.Close()
	client := pb.NewIslandClient(conn)
	after := f.rosterHeld()
	for {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		response, err := client.History(ctx, &pb.IslandHistoryRequest{After: after})
		cancel()
		if err != nil || len(response.GetRosters()) == 0 {
			return
		}
		for _, signed := range response.GetRosters() {
			f.rosterHeard(signed)
		}
		after = rosterVersion(response.GetRosters()[len(response.GetRosters())-1])
	}
}

func (f *Follower) rosterHeld() uint64 {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.roster.GetVersion()
}

func (f *Follower) syncWithHub(at *Deployment, island string) error {
	holds, err := hubCall(at, island, func(ctx context.Context, hub pb.HubClient) (*pb.CurrentResponse, error) {
		return hub.Current(ctx, &pb.CurrentRequest{})
	})
	if err != nil {
		return err
	}
	mine := f.rosterHeld()
	var theirs uint64
	if holds.GetRoster() != nil {
		theirs = rosterVersion(holds.GetRoster())
	}
	switch {
	case theirs > mine:
		after := mine
		for {
			batch, err := hubHistory(at, island, after)
			if err != nil {
				return err
			}
			if len(batch) == 0 {
				return nil
			}
			for _, signed := range batch {
				f.rosterHeard(signed)
			}
			after = rosterVersion(batch[len(batch)-1])
			if after >= theirs {
				return nil
			}
		}
	case theirs < mine:
		f.mu.Lock()
		history := f.history()
		f.mu.Unlock()
		for _, signed := range history {
			if rosterVersion(signed) > theirs {
				if _, err := hubCall(at, island, func(ctx context.Context, hub pb.HubClient) (*pb.DeliverResponse, error) {
					return hub.Deliver(ctx, &pb.DeliverRequest{Roster: signed})
				}); err != nil {
					return err
				}
			}
		}
	}
	return nil
}

// homeDirectory reports this device's candidates to home and reads home's own
// signed directory (lib/follow/local.dart).
func (f *Follower) homeDirectory() {
	f.mu.Lock()
	if !f.approved() || f.plan == nil || f.stopped() {
		f.mu.Unlock()
		return
	}
	at, island, port, start := f.at, f.address, f.plan.ListenPort(), f.plan.Start
	locals := localAddresses()
	sited := f.reported
	if sited == nil {
		sited = locals
	}
	next := f.plan.Sited(sited, time.Now())
	f.setPlan(&next)
	f.mu.Unlock()
	var endpoints []string
	for _, address := range locals {
		if endpoint := EndpointFrom(address, port); endpoint != "" {
			endpoints = append(endpoints, endpoint)
		}
	}
	var candidates []*pb.Candidate
	for _, candidate := range Accepted(at.Subnet(), endpoints) {
		host, portText, _ := net.SplitHostPort(candidate)
		var number int
		fmt.Sscan(portText, &number)
		candidates = append(candidates, &pb.Candidate{Host: host, Port: uint32(number)})
	}
	started, _ := base64.StdEncoding.DecodeString(start)
	signed, err := hubCall(at, island, func(ctx context.Context, hub pb.HubClient) (*pb.SignedDirectory, error) {
		response, err := hub.Directory(ctx, &pb.HubDirectoryRequest{Start: started, Candidates: candidates})
		return response.GetDirectory(), err
	})
	if err != nil {
		return
	}
	f.directoryHeard(signed, true)
}

// localAddresses lists the device's addresses as Dart's NetworkInterface.list
// does: no loopback, no link-local.
func localAddresses() []string {
	var found []string
	addresses, err := net.InterfaceAddrs()
	if err != nil {
		return nil
	}
	for _, address := range addresses {
		prefix, err := netip.ParsePrefix(address.String())
		if err != nil {
			continue
		}
		ip := prefix.Addr()
		if ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() {
			continue
		}
		found = append(found, ip.String())
	}
	return found
}
