package follow

import (
	"bytes"
	"context"
	"crypto/mlkem"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"island/follow/pb"
)

// pairing is the pairing store's state (lib/follow/keys.dart), guarded by the
// follower's lock.
type pairing struct {
	answered  map[string]bool
	waiting   map[string]waitingKey
	confirmed map[string]string
	// failed is what the home screen says while pairing with home fails.
	failed string
	// unreachable is home's key while a new key with it brought no handshake:
	// home is out of reach, not its key stale, so the two-minute policy leaves
	// it alone until it answers. Events still pair at once.
	unreachable string
	since       time.Time

	failures map[string]int
	retries  map[string]*clock
	// spent holds the peers whose backstop has fired: until an event names
	// them again, a failure arms no other.
	spent   map[string]bool
	refused map[string]bool

	homeFailures int
	homeRetry    *clock
	homeUnderWay chan struct{}
}

type waitingKey struct {
	previous string
	at       time.Time
	key      string
}

func newPairing() pairing {
	return pairing{
		answered:  map[string]bool{},
		waiting:   map[string]waitingKey{},
		confirmed: map[string]string{},
		failures:  map[string]int{},
		retries:   map[string]*clock{},
		spent:     map[string]bool{},
		refused:   map[string]bool{},
	}
}

func (p *pairing) stop() {
	stopClock(&p.homeRetry)
	for _, retry := range p.retries {
		retry.stop()
	}
}

// settled forgets a peer's failures.
func (p *pairing) settled(peer string) {
	delete(p.failures, peer)
	delete(p.spent, peer)
	if retry := p.retries[peer]; retry != nil {
		retry.stop()
		delete(p.retries, peer)
	}
}

func (f *Follower) rekeyHub(key string) {
	if f.plan != nil {
		f.setPlan(f.plan.RekeyedHub(key))
	}
}

func (f *Follower) rekeyFellow(publicKey, key string) {
	f.pairKeys[publicKey] = key
	f.keepJSON(keptPairs, f.pairKeys)
	if f.plan != nil {
		f.setPlan(f.plan.RekeyedFellow(publicKey, key))
	}
}

// pairer holds what pairing needs (lib/follow/pairer.dart).
type pairer struct {
	ctx     context.Context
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
	return &pairer{ctx: f.ctx, at: f.at, own: f.own, address: f.address, private: f.privateKey, base: f.edgeBase}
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
	ctx, cancel := context.WithTimeout(p.ctx, 20*time.Second)
	defer cancel()
	return client.Pair(ctx, offer)
}

func (p *pairer) viaHub(offer *pb.PairRequest) (*pb.PairResponse, error) {
	conn, err := plainConn(p.at.HubAddress, p.at.DeliverPort, p.address)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(p.ctx, 15*time.Second)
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
		ctx, cancel := context.WithTimeout(p.ctx, 15*time.Second)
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
		return "", errors.New("the answer carries no valid proof")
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
	ctx, cancel := context.WithTimeout(p.ctx, 20*time.Second)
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
	if before, ok := f.pairing.waiting[peer]; ok {
		previous = before.previous
	} else if held, ok := f.pairing.confirmed[peer]; ok {
		previous = held
	}
	f.pairing.waiting[peer] = waitingKey{previous: previous, at: time.Now(), key: key}
	if f.plan != nil && peer == f.plan.Hub.PublicKey {
		f.rekeyHub(key)
	} else {
		f.rekeyFellow(peer, key)
	}
}

// pairingHeard is the pairing store's handshake check: a new key counts only
// once a handshake followed it. Called under the lock.
func (f *Follower) pairingHeard(read map[string]int64, now time.Time) {
	pairing := &f.pairing
	if pairing.unreachable != "" && time.UnixMilli(read[pairing.unreachable]).After(pairing.since) {
		pairing.unreachable = ""
		f.note("follow", "home answers again")
	}
	keys := map[string]string{f.plan.Hub.PublicKey: f.plan.Hub.PresharedKey}
	for _, fellow := range f.plan.Neighbours {
		keys[fellow.PublicKey] = fellow.PresharedKey
	}
	changed := false
	for peer, key := range keys {
		last := time.UnixMilli(read[peer])
		var after bool
		if expecting, waiting := pairing.waiting[peer]; waiting {
			after = last.After(expecting.at) && key == expecting.key
		} else {
			_, known := pairing.confirmed[peer]
			after = !known && read[peer] > 0 && now.Sub(last) < 2*time.Minute
		}
		if after {
			if pairing.confirmed[peer] != key {
				pairing.confirmed[peer] = key
				changed = true
			}
			delete(pairing.waiting, peer)
		}
	}
	if changed {
		f.keepJSON(keptConfirmed, pairing.confirmed)
	}
	for peer, pending := range pairing.waiting {
		if now.Sub(pending.at) <= 3*time.Minute {
			continue
		}
		delete(pairing.waiting, peer)
		f.note("follow", "no handshake on the new key with "+shortKey(peer)+" for three minutes: back to the previous key")
		if peer != f.plan.Hub.PublicKey {
			f.rekeyFellow(peer, pending.previous)
			continue
		}
		f.rekeyHub(pending.previous)
		if pairing.unreachable != peer {
			pairing.unreachable, pairing.since = peer, pending.at
			at := f.plan.Hub.Endpoint
			if at == "" {
				at = "no address"
			}
			f.note("follow", "home unreachable at "+at+": no new key on the two-minute rotation until it answers")
		}
	}
	if pairing.failed != "" && fresh(read[f.plan.Hub.PublicKey], now) {
		pairing.failed = ""
		f.show()
	}
}

// pairAll pairs with home, then with the neighbours this side offers to.
func (f *Follower) pairAll() {
	f.pairHome()
	f.mu.Lock()
	made := f.pairer()
	if !f.approved() || f.plan == nil || made == nil || f.stopped() {
		f.mu.Unlock()
		return
	}
	var offered []Fellow
	for _, fellow := range f.plan.Neighbours {
		if f.offers(fellow) && f.pairing.retries[fellow.PublicKey] == nil {
			offered = append(offered, fellow)
		}
	}
	f.mu.Unlock()
	for _, fellow := range offered {
		f.pairWith(made, fellow)
	}
}

// offers says whether this side offers the pair: always to a machine, to a
// member whose key sorts after its own, never to one the edge refused.
func (f *Follower) offers(fellow Fellow) bool {
	return (fellow.Machine || f.own < fellow.PublicKey) && !f.pairing.refused[fellow.PublicKey]
}

// pairHome pairs with home, or waits for the attempt under way. Its calls give
// up after 35 s at most, so it needs no deadline of its own.
func (f *Follower) pairHome() {
	f.mu.Lock()
	if underWay := f.pairing.homeUnderWay; underWay != nil {
		f.mu.Unlock()
		<-underWay
		return
	}
	made := f.pairer()
	if !f.approved() || f.plan == nil || made == nil || f.stopped() {
		f.mu.Unlock()
		return
	}
	underWay := make(chan struct{})
	defer close(underWay)
	f.pairing.homeUnderWay = underWay
	hub, signing := f.plan.Hub, f.at.HubSigning
	silent := time.Since(time.UnixMilli(f.handshakes[hub.PublicKey])) > 3*time.Minute
	f.mu.Unlock()
	key, err := made.initiate(hub.PublicKey, silent, &signing, "")
	f.mu.Lock()
	defer f.mu.Unlock()
	pairing := &f.pairing
	pairing.homeUnderWay = nil
	if f.stopped() {
		return
	}
	stopClock(&pairing.homeRetry)
	if err == nil {
		pairing.homeFailures, pairing.failed = 0, ""
		f.adopted(hub.PublicKey, hub.PresharedKey, key)
		f.note("follow", "paired with home: a new key for the home link")
		f.show()
		return
	}
	// Home's pairing ladder (docs/reactive.md, clock 7): no event announces
	// that a restarting coordinator is back.
	pairing.homeFailures++
	wait := homeRetryAfter(pairing.homeFailures)
	pairing.homeRetry = f.after(wait, func() {
		pairing.homeRetry = nil
		go f.drop("home pairing", f.pairHome)
	})
	pairing.failed = "Pairing with home failed: " + described(err)
	f.note("follow", fmt.Sprintf("pairing with home failed (attempt %d): %s; again in %d s", pairing.homeFailures, described(err), int(wait.Seconds())))
	f.show()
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
	pairing := &f.pairing
	if err == nil {
		f.adopted(peer, fellow.PresharedKey, key)
		pairing.settled(peer)
		return
	}
	if status.Code(err) == codes.PermissionDenied {
		pairing.settled(peer)
		f.unconfirmed(peer)
		if !pairing.refused[peer] {
			pairing.refused[peer] = true
			f.note("follow", "the edge refuses pairing with "+fellow.Name+": "+described(err)+"; not offering again until it lists it")
		}
		return
	}
	pairing.failures[peer]++
	failed := pairing.failures[peer]
	if retry := pairing.retries[peer]; retry != nil {
		retry.stop()
		delete(pairing.retries, peer)
	}
	// The retry chain's one backstop: a failed pairing is tried again when the
	// network changes or the peer is named or heard again, and only if none of
	// those comes, once after a minute.
	if !pairing.spent[peer] {
		pairing.retries[peer] = f.after(backstop, func() {
			f.note("follow", fmt.Sprintf("pairing with %s: no event in %d s, trying again (backstop)", fellow.Name, int(backstop.Seconds())))
			pairing.spent[peer] = true
			f.queue("fellow", func() { f.pairFellow(peer) })
		})
	}
	f.unconfirmed(peer)
	if fellow.Machine {
		f.note("follow", fmt.Sprintf("pairing with %s failed (attempt %d): %s; again on the next event", fellow.Name, failed, described(err)))
	}
}

// retryFailed tries the named peers whose pairing failed again now. Called
// under the lock.
func (f *Follower) retryFailed(named func(string) bool) {
	peers := map[string]bool{}
	for peer := range f.pairing.retries {
		peers[peer] = true
	}
	for peer := range f.pairing.spent {
		peers[peer] = true
	}
	for peer := range peers {
		if named(peer) {
			f.pairAgain(peer)
		}
	}
}

// pairAgain pairs with one neighbour now, its backstop armed anew. Called
// under the lock.
func (f *Follower) pairAgain(peer string) {
	delete(f.pairing.spent, peer)
	if retry := f.pairing.retries[peer]; retry != nil {
		retry.stop()
		delete(f.pairing.retries, peer)
	}
	f.queue("fellow", func() { f.pairFellow(peer) })
}

// pairFellow pairs again with one neighbour, as fellowPairingDue.
func (f *Follower) pairFellow(peer string) {
	f.mu.Lock()
	delete(f.pairing.retries, peer)
	made := f.pairer()
	fellow, found := f.neighbour(peer)
	if !f.approved() || made == nil || !found || f.pairing.refused[peer] || f.stopped() {
		delete(f.pairing.failures, peer)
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
	f.setPlan(f.plan.Unconfirmed(peer, time.Now()))
}

// startedAgain pairs at once with a neighbour that started again. Called under
// the lock.
func (f *Follower) startedAgain(peer string) {
	if fellow, found := f.neighbour(peer); found && f.own != "" && f.offers(fellow) {
		f.pairAgain(peer)
	}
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
		if len(f.pairing.answered) > 1024 {
			f.pairing.answered = map[string]bool{}
		}
		fresh := !f.pairing.answered[seen]
		f.pairing.answered[seen] = true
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
