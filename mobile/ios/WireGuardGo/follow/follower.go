package follow

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"sync"
	"time"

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
	// Status hands over the home screen's status, as JSON, when it changed.
	Status(text string)
	Log(category, message string, failed bool)
	// Kept reads the app's kept entries afresh.
	Kept() map[string]string
}

// The app's kept entries (lib/island/keeper.dart).
const (
	keptPrivateKey    = "island.private-key"
	keptMembership    = "island.membership"
	keptEdgeBase      = "island.edge-base"
	keptRoster        = "island.roster"
	keptPendingEdge   = "island.pending-edge"
	keptPairs         = "island.pairs"
	keptHistory       = "island.history"
	keptHubEndpoint   = "island.hub-endpoint"
	keptHubCandidates = "island.hub-candidates"
	keptConfirmed     = "island.confirmed"
	keptNetwork       = "island.network"
	keptLogDrain      = "island.log-drain"
)

// Kept lists every entry the extension reads, for the host to load.
var Kept = []string{
	keptPrivateKey, keptMembership, keptEdgeBase, keptRoster, keptPendingEdge, keptPairs, keptHistory,
	keptHubEndpoint, keptHubCandidates, keptConfirmed, keptNetwork, keptLogDrain,
}

// Follower is the app's follow task (lib/follow) for one running tunnel. It
// runs on events, as docs/reactive.md asks: every timer below names its clock.
type Follower struct {
	host Host

	// mu guards everything below. Methods that say "under the lock" need it.
	mu     sync.Mutex
	ctx    context.Context // done once stopped
	cancel context.CancelFunc
	busy   map[string]bool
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
	wasIn      bool // whether the roster last approved this device
	homeDigest []byte
	genuine    []string // the last directories found genuine
	reported   []string

	plan     *Plan
	last     *Plan
	applied  string
	failure  string
	keptKeys [2]string
	shown    string
	ladder   *clock
	reapply  *clock
	// spent says the apply chain's backstop has fired and no event came since.
	spent bool
	// begun says the tunnel took its first configuration: before that no call
	// reaches the island.
	begun bool

	alive      map[string]bool
	handshakes map[string]int64
	port       int

	chains     int
	issued     int64
	rejoining  int
	rejoins    int
	stopRotate func()
	rotation   Rotation

	pairing pairing
	members membersStream
	home    homeStream
}

// Start follows home with the app's kept entries until Stop.
func Start(host Host, kept map[string]string) *Follower {
	ctx, cancel := context.WithCancel(context.Background())
	f := &Follower{
		host:    host,
		ctx:     ctx,
		cancel:  cancel,
		busy:    map[string]bool{},
		queues:  map[string]chan func(){},
		pairing: newPairing(),
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.load(kept, true)
	go f.policy()
	return f
}

// policy is key freshness (docs/reactive.md, clock 2): the edge key rotates
// and every link pairs again every two minutes, whatever else happens. A home
// out of reach is left alone until it answers, since no new key brings it back.
func (f *Follower) policy() {
	ticker := time.NewTicker(rotationEvery)
	defer ticker.Stop()
	for {
		select {
		case <-f.ctx.Done():
			return
		case <-ticker.C:
			go f.drop("rotation", f.rotate)
			f.mu.Lock()
			if f.plan != nil && f.pairing.unreachable != f.plan.Hub.PublicKey {
				go f.drop("pairing", f.pairAll)
			}
			f.mu.Unlock()
		}
	}
}

// Stop ends every timer, stream and pending retry.
func (f *Follower) Stop() {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	f.cancel()
	f.members.close()
	f.home.close()
	f.pairing.stop()
	stopClock(&f.ladder)
	stopClock(&f.reapply)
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

// Applied takes the extension's word that the tunnel took the last
// configuration. The first one is the tunnel's start, and sets off its chain.
func (f *Follower) Applied() {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	stopClock(&f.reapply)
	f.spent, f.failure = false, ""
	if !f.begun && f.plan != nil {
		f.begun = true
		f.setPlan(f.plan.CameUp(time.Now()))
		f.wasIn = f.approved()
		f.openMembers()
		f.followRoster()
		f.chain("the tunnel started")
	}
	f.show()
}

// ApplyFailed takes the extension's word that the last configuration did not
// reach the tunnel. It is handed over again on the next event, and only if
// none comes, once after a minute.
func (f *Follower) ApplyFailed(why string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	f.applied, f.failure = "", why
	f.note("follow", "applying failed, again on the next event: "+why, true)
	f.show()
	if f.reapply == nil && !f.spent {
		f.reapply = f.after(backstop, func() {
			f.reapply = nil
			f.spent = true
			f.apply()
		})
	}
}

// event says something happened that could make a failed apply succeed.
// Called under the lock.
func (f *Follower) event() {
	f.spent = false
	if f.failure != "" {
		stopClock(&f.reapply)
		f.apply()
	}
}

// Wake runs the wake chain.
func (f *Follower) Wake() {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.event()
	f.chain("the device woke")
}

// NetworkChanged takes the device's addresses ("address interface#generation").
func (f *Follower) NetworkChanged(sites []string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() {
		return
	}
	before := f.reported
	f.reported = sites
	if before == nil {
		// The first report comes with the tunnel's own start.
		if f.plan != nil {
			f.setPlan(f.plan.Sited(sites, time.Now()))
		}
		return
	}
	if f.plan != nil {
		moved := f.plan.Moved(before, sites, time.Now())
		f.note("follow", moved.Said())
		f.setPlan(moved.Plan)
	}
	f.event()
	f.openMembers()
	f.retryFailed(func(string) bool { return true })
	if f.pairing.homeFailures > 0 {
		go f.drop("home pairing", f.pairHome)
	}
	f.chain("the network changed")
}

// chain is what a wake, a network change and the tunnel's start set off, in
// order (docs/reactive.md): rejoin the edge, pair, reopen home's directory. A
// newer chain takes over from one still rejoining. Called under the lock.
func (f *Follower) chain(why string) {
	if !f.begun {
		return
	}
	f.chains++
	mine := f.chains
	go func() {
		f.rejoin(why)
		f.mu.Lock()
		defer f.mu.Unlock()
		if mine == f.chains && !f.stopped() {
			go f.drop("pairing", f.pairAll)
			f.openHome()
		}
	}()
}

// Heard takes each peer's last handshake, base64 key to Unix milliseconds (0
// for never), and the port the tunnel listens on, or nil when it cannot say.
// The extension reads them, the one reader of WireGuard (docs/reactive.md,
// clock 1).
func (f *Follower) Heard(read map[string]int64, port int) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.stopped() || f.plan == nil {
		return
	}
	now := time.Now()
	if read == nil {
		f.routed(f.plan.Unheard(now))
		return
	}
	f.handshakes, f.port = read, port
	f.routed(f.plan.Routed(read, now))
	if f.rotation.Heard(read[f.plan.Edge.PublicKey]) {
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
	}
	f.pairingHeard(read, now)
	alive := map[string]bool{}
	for key, at := range read {
		if fresh(at, now) {
			alive[key] = true
		}
	}
	if before := f.alive; !reflect.DeepEqual(before, alive) {
		f.alive = alive
		f.linksChanged(before, alive)
	}
}

// routed takes a plan the handshakes moved. Called under the lock.
func (f *Follower) routed(next Plan) {
	local := f.plan.HubLocal
	if _, silent := next.HubSilent[local]; local != "" && next.HubLocal == "" && silent {
		f.note("follow", "home did not answer on "+local+": back to its public endpoint "+orUnknown(next.Hub.Endpoint))
	}
	f.setPlan(next)
}

// linksChanged answers a link that went silent or came alive. Called under
// the lock.
func (f *Follower) linksChanged(before, alive map[string]bool) {
	home, edge := f.plan.Hub.PublicKey, f.plan.Edge.PublicKey
	f.retryFailed(func(peer string) bool { return alive[peer] })
	if f.pairing.failed != "" && (alive[home] || alive[edge]) {
		go f.drop("pairing", f.pairAll)
	}
	if alive[edge] {
		f.reopenMembers()
	}
	if before[edge] && !alive[edge] {
		go f.drop("rejoin", func() { f.rejoin("the edge link went silent") })
	}
	if before[home] && !alive[home] {
		f.note("follow", "the home link went silent: pairing again now")
		go f.drop("pairing", f.pairAll)
	}
	if !before[home] && alive[home] {
		f.openHome()
	}
}

// Status is the status message the app's home screen reads, as JSON.
func (f *Follower) Status() []byte {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.status()
}

func (f *Follower) status() []byte {
	if f.plan == nil {
		return nil
	}
	text, _ := json.Marshal(f.plan.Message(f.failure, f.pairing.failed))
	return text
}

// show hands the host the status when it changed. Called under the lock.
func (f *Follower) show() {
	if text := string(f.status()); text != "" && text != f.shown {
		f.shown = text
		f.host.Status(text)
	}
}

func (f *Follower) stopped() bool {
	return f.ctx.Err() != nil
}

// clock is one of the follower's timers. One stopped under the lock never
// runs, not even when it has fired and waits for the lock.
type clock struct {
	timer   *time.Timer
	stopped bool
}

func (c *clock) stop() {
	c.stopped = true
	c.timer.Stop()
}

// after runs under the lock once wait has passed, unless the clock or the
// follower stopped. Called under the lock.
func (f *Follower) after(wait time.Duration, run func()) *clock {
	made := &clock{}
	made.timer = time.AfterFunc(wait, func() {
		f.mu.Lock()
		defer f.mu.Unlock()
		if !made.stopped && !f.stopped() {
			run()
		}
	})
	return made
}

func stopClock(found **clock) {
	if *found != nil {
		(*found).stop()
		*found = nil
	}
}

// drop runs one at a time and drops a call that comes while one runs.
func (f *Follower) drop(name string, run func()) {
	f.mu.Lock()
	if f.busy[name] || f.stopped() {
		f.mu.Unlock()
		return
	}
	f.busy[name] = true
	f.mu.Unlock()
	run()
	f.mu.Lock()
	f.busy[name] = false
	f.mu.Unlock()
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
				case <-f.ctx.Done():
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
	f.pairing.confirmed = f.keptMap(keptConfirmed)
	if first && f.member {
		if pending := f.kept[keptPendingEdge]; pending != "" {
			f.rotation = Rotation{Fallback: pending, Switched: time.Now()}
		}
	}
	heldChanged := first || f.member != wasMember || f.privateKey != wasKey || !proto.Equal(f.membership, wasMembership)
	switch {
	case heldChanged || f.plan == nil:
		if planned := f.fresh(); planned != nil {
			f.setPlan(*planned)
		} else {
			f.plan = nil
		}
	case f.at != nil && !sameDeployment(before, f.at):
		repinned := f.plan.Repinned(f.at)
		f.setPlan(repinned)
	}
	if heldChanged || !sameDeployment(before, f.at) {
		f.openMembers()
	}
	f.judged()
	if f.begun {
		f.followRoster()
	}
}

// followRoster takes the network descriptor the held roster names. Called
// under the lock.
func (f *Follower) followRoster() {
	if roster := f.roster; roster != nil {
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
	var hub *KeptHub
	if text := f.kept[keptHubCandidates]; text != "" {
		hub = &KeptHub{}
		if json.Unmarshal([]byte(text), hub) != nil {
			hub = nil
		}
	}
	next = next.CameUp(time.Now()).Remembered(hub)
	return &next
}

func (f *Follower) approved() bool {
	return f.at != nil && f.own != "" && (!f.at.Lockdown() || Admitting(f.roster, f.own) != nil)
}

// judged pairs and opens home's directory the moment the roster or the
// descriptor lets this device in. Called under the lock.
func (f *Follower) judged() {
	if !f.begun {
		return
	}
	was := f.wasIn
	f.wasIn = f.approved()
	if f.wasIn && !was {
		go f.drop("pairing", f.pairAll)
		if !f.home.open() {
			f.openHome()
		}
	}
}

// setPlan takes a new plan, keeps changed keys, applies its configuration and
// sets the ladder's clock. Called under the lock.
func (f *Follower) setPlan(next Plan) {
	if f.plan != nil && reflect.DeepEqual(*f.plan, next) {
		return
	}
	f.plan = &next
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
	f.schedule()
	f.show()
}

// schedule sets the endpoint ladder's own clock: it fires only when a rung's
// time is up or an exhausted ladder is walked once more, so a neighbour that
// never answers still gets its ladder walked. Called under the lock.
func (f *Follower) schedule() {
	stopClock(&f.ladder)
	now := time.Now()
	due := f.plan.LadderDue(now)
	if due.IsZero() || f.stopped() {
		return
	}
	f.ladder = f.after(max(due.Sub(now), time.Second), func() {
		f.ladder = nil
		if f.plan == nil {
			return
		}
		// A timer may fire a little early: the ladder moves as of its deadline.
		now := time.Now()
		if now.Before(due) {
			now = due
		}
		f.routed(f.plan.Routed(f.plan.Heard, now))
	})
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
	last := *f.plan
	f.last = &last
	f.note("follow", "applying: "+changes)
}
