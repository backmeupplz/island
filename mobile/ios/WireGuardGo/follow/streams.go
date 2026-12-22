package follow

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"net"
	"net/netip"
	"slices"
	"strconv"
	"time"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// membersStream is the edge's WatchMembers stream (lib/follow/streams.dart),
// guarded by the follower's lock.
type membersStream struct {
	stop   context.CancelFunc
	retry  *clock
	broken bool
	// spent says the backstop has fired and its stream has heard nothing yet:
	// the next break waits for an event.
	spent bool
}

func (m *membersStream) close() {
	stopClock(&m.retry)
	if m.stop != nil {
		m.stop()
		m.stop = nil
	}
}

// openMembers opens the stream afresh on an event. Called under the lock.
func (f *Follower) openMembers() {
	f.members.spent = false
	f.watchMembers()
}

// reopenMembers opens a broken stream again on an event. Called under the lock.
func (f *Follower) reopenMembers() {
	if f.members.broken || f.members.stop == nil {
		f.openMembers()
	}
}

func (f *Follower) watchMembers() {
	f.members.close()
	f.members.broken = false
	if !f.begun || !f.member || f.at == nil || f.stopped() {
		return
	}
	ctx, cancel := context.WithCancel(f.ctx)
	f.members.stop = cancel
	at, island, base := f.at, f.address, f.edgeBase
	go func() {
		f.readMembers(ctx, at, island, base)
		f.mu.Lock()
		defer f.mu.Unlock()
		if ctx.Err() != nil || f.stopped() {
			return
		}
		f.members.broken = true
		if f.members.spent {
			return
		}
		// The stream's one backstop: a broken stream is opened again on the
		// next network event, rejoin or edge link coming alive, and only if
		// none comes, once after a minute.
		f.members.retry = f.after(backstop, func() {
			f.members.retry = nil
			f.members.spent = true
			f.watchMembers()
		})
	}()
}

func (f *Follower) readMembers(ctx context.Context, at *Deployment, island, base string) {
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
		if ctx.Err() != nil {
			f.mu.Unlock()
			return
		}
		f.members.spent = false
		if signed := response.GetDirectory(); signed != nil {
			f.queue("plan", func() { f.directoryHeard(signed, false) })
		}
		if signed := response.GetRoster(); signed != nil {
			f.queue("roster", func() { f.edgeRosterHeard(signed) })
		}
		neighbours := response.GetNeighbours()
		f.queue("plan", func() { f.met(neighbours) })
		if offers := response.GetOffers(); len(offers) > 0 {
			f.queue("offers", func() { f.offered(offers) })
		}
		f.mu.Unlock()
	}
}

func (f *Follower) met(neighbours []*pb.Neighbour) {
	f.mu.Lock()
	defer f.mu.Unlock()
	named := map[string]bool{}
	for _, neighbour := range neighbours {
		named[neighbour.GetPublicKey()] = true
		delete(f.pairing.refused, neighbour.GetPublicKey())
	}
	if f.plan != nil && f.at != nil {
		var fellows []Fellow
		for _, neighbour := range neighbours {
			if fellow := NeighbourFellow(neighbour, f.roster, f.at); fellow != nil {
				fellows = append(fellows, *fellow)
			}
		}
		f.setPlan(f.plan.Met(fellows, f.pairKeys))
	}
	f.retryFailed(func(peer string) bool { return named[peer] })
}

// homeStream is home's directory stream (lib/follow/local.dart), guarded by
// the follower's lock.
type homeStream struct {
	stop     context.CancelFunc
	liveness *clock
	// streamless says home's hub is too old for WatchDirectory.
	streamless bool
}

func (h *homeStream) open() bool { return h.stop != nil }

func (h *homeStream) close() {
	stopClock(&h.liveness)
	if h.stop != nil {
		h.stop()
		h.stop = nil
	}
}

// openHome reports this device's candidates to home and watches home's own
// directory. Called under the lock.
func (f *Follower) openHome() {
	if !f.approved() || f.plan == nil || f.stopped() {
		return
	}
	f.home.close()
	f.homeSpoke()
	ctx, cancel := context.WithCancel(f.ctx)
	f.home.stop = cancel
	locals := localAddresses()
	sited := f.reported
	if sited == nil {
		sited = locals
	}
	f.setPlan(f.plan.Sited(sited, time.Now()))
	port := f.port
	if port == 0 {
		port = f.plan.ListenPort()
	}
	var endpoints []string
	for _, address := range locals {
		if endpoint := EndpointFrom(address, port); endpoint != "" {
			endpoints = append(endpoints, endpoint)
		}
	}
	var candidates []*pb.Candidate
	for _, candidate := range Accepted(f.at.Subnet(), endpoints) {
		host, _, _ := net.SplitHostPort(candidate)
		candidates = append(candidates, &pb.Candidate{Host: host, Port: uint32(port)})
	}
	start, _ := base64.StdEncoding.DecodeString(f.plan.Start)
	at, island := f.at, f.address
	if f.home.streamless {
		go func() {
			signed, err := hubCall(f.ctx, at, island, func(ctx context.Context, hub pb.HubClient) (*pb.SignedDirectory, error) {
				response, err := hub.Directory(ctx, &pb.HubDirectoryRequest{Start: start, Candidates: candidates})
				return response.GetDirectory(), err
			})
			f.homeSaid(ctx, signed, err)
		}()
		return
	}
	go func() {
		conn, err := plainConn(at.HubAddress, at.DeliverPort, island)
		if err != nil {
			return
		}
		defer conn.Close()
		stream, err := pb.NewHubClient(conn).WatchDirectory(ctx, &pb.WatchDirectoryRequest{Start: start, Candidates: candidates})
		for err == nil {
			var response *pb.WatchDirectoryResponse
			response, err = stream.Recv()
			f.homeSaid(ctx, response.GetDirectory(), err)
		}
	}()
}

// homeSpoke is stream liveness (docs/reactive.md, clock 3): home speaks at
// least every 20 s, so a minute without a word means it is gone and the
// stream is opened again. A hub without the stream is asked again by the same
// timer. Called under the lock.
func (f *Follower) homeSpoke() {
	stopClock(&f.home.liveness)
	f.home.liveness = f.after(time.Minute, f.openHome)
}

func (f *Follower) homeSaid(ctx context.Context, signed *pb.SignedDirectory, err error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	switch {
	case ctx.Err() != nil || f.stopped():
	case err == nil:
		if !f.home.streamless {
			f.homeSpoke()
		}
		if signed != nil {
			f.queue("plan", func() { f.directoryHeard(signed, true) })
		}
	case status.Code(err) == codes.Unimplemented && !f.home.streamless:
		f.home.streamless = true
		f.note("follow", "home does not offer the directory stream: asking for its directory instead")
		f.openHome()
	}
}

// located verifies a signed directory (lib/follow/directory.dart). The edge
// sends the same one with every message, so the last few found genuine are
// not checked again.
func (f *Follower) located(signed *pb.SignedDirectory, at *Deployment, now time.Time, fromHome bool) *Located {
	listed := &pb.Directory{}
	if proto.Unmarshal(signed.GetDirectory(), listed) != nil {
		return nil
	}
	seen := LocatedFrom(listed, at, now, fromHome)
	if seen == nil {
		return nil
	}
	ed, _ := base64.StdEncoding.DecodeString(at.HubSigning.Ed25519)
	ml, _ := base64.StdEncoding.DecodeString(at.HubSigning.MlDsa)
	hash := sha256.New()
	for _, part := range [][]byte{ed, ml, signed.GetDirectory(), signed.GetEd25519Signature(), signed.GetMlDsaSignature()} {
		hash.Write([]byte(strconv.Itoa(len(part)) + " "))
		hash.Write(part)
	}
	checked := string(hash.Sum(nil))
	f.mu.Lock()
	known := slices.Contains(f.genuine, checked)
	f.mu.Unlock()
	if known {
		return seen
	}
	message := append([]byte("island/v1 directory\x00"), signed.GetDirectory()...)
	if !LockVerify(ed, ml, message, signed.GetEd25519Signature(), signed.GetMlDsaSignature()) {
		return nil
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.genuine = append(f.genuine, checked)
	if len(f.genuine) > 8 {
		f.genuine = f.genuine[1:]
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
	seen := f.located(signed, at, time.Now(), fromHome)
	if seen == nil {
		return
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.plan == nil || f.stopped() {
		return
	}
	// The app sends the logs home itself, when it is open: it only needs to
	// know where.
	if seen.LogDrain != nil {
		if raw, err := proto.Marshal(seen.LogDrain); err == nil {
			if drain := base64.StdEncoding.EncodeToString(raw); drain != f.kept[keptLogDrain] {
				f.keepText(keptLogDrain, drain)
			}
		}
	}
	if !fromHome {
		f.homeDigest = seen.RosterDigest
		if seen.RosterVersion > f.roster.GetVersion() {
			go f.drop("roster", f.syncWithHome)
		}
		if seen.Hub != nil && *seen.Hub != f.kept[keptHubEndpoint] {
			f.keepText(keptHubEndpoint, *seen.Hub)
		}
		f.setPlan(f.plan.Located(seen, nil, nil, f.own))
		return
	}
	if seen.RosterVersion != f.roster.GetVersion() {
		go f.drop("roster", f.syncWithHome)
	}
	current := *f.plan
	next := current.Located(seen, at.Machines, f.pairKeys, f.own)
	if kept := next.HubKept(); kept != nil {
		if before := current.HubKept(); before == nil || !before.ListedAt.Equal(kept.ListedAt) || !slices.Equal(before.Candidates, kept.Candidates) {
			if len(kept.Candidates) == 0 {
				f.keep(keptHubCandidates, nil)
			} else {
				f.keepJSON(keptHubCandidates, kept)
			}
		}
	}
	again := current.StartedAgain(seen)
	for _, fellow := range current.Neighbours {
		if current.Direct[fellow.PublicKey] && !next.Direct[fellow.PublicKey] {
			if again[fellow.PublicKey] {
				f.note("follow", fellow.Name+" started again: through home until it answers")
			} else {
				f.note("follow", fellow.Name+" goes through home until it answers on the new path")
			}
		}
	}
	f.setPlan(next)
	for key := range again {
		f.startedAgain(key)
	}
	for key := range current.FirstStarted(seen) {
		f.startedAgain(key)
	}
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
