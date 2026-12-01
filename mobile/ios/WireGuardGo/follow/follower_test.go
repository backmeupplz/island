package follow

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"math/big"
	"net"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// Runs the follower against an in-process edge (Island over pinned TLS) and
// hub agent (Hub in plaintext), reached through an overridden dialer, and
// drives its steps by calling them directly rather than waiting on its timers.

// followerHost records what the follower hands the extension.
type followerHost struct {
	mu       sync.Mutex
	kept     map[string]*string
	applies  []string
	edges    []string
	restarts []string
	logs     []string
}

func (h *followerHost) Keep(key string, value *string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if value != nil {
		copied := *value
		value = &copied
	}
	h.kept[key] = value
}

func (h *followerHost) Apply(config, edge string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.applies = append(h.applies, config)
	h.edges = append(h.edges, edge)
}

func (h *followerHost) Restart(reason string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.restarts = append(h.restarts, reason)
}

func (h *followerHost) Log(category, message string, failed bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.logs = append(h.logs, fmt.Sprintf("%s: %s (failed %v)", category, message, failed))
}

func (h *followerHost) Kept() map[string]string {
	h.mu.Lock()
	defer h.mu.Unlock()
	found := map[string]string{}
	for key, value := range h.kept {
		if value != nil {
			found[key] = *value
		}
	}
	return found
}

// keptValue is the last value kept under key; present is false when it was
// never kept, and value is nil when it was deleted.
func (h *followerHost) keptValue(key string) (value *string, present bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	value, present = h.kept[key]
	return value, present
}

func (h *followerHost) lastApply() (config, edge string, count int) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.applies) == 0 {
		return "", "", 0
	}
	return h.applies[len(h.applies)-1], h.edges[len(h.edges)-1], len(h.applies)
}

// followerEdge is the edge's coordinator: it checks every call's island-call
// tag against the device's edge base key.
type followerEdge struct {
	pb.UnimplementedIslandServer
	base   string
	roster *pb.SignedRoster
	sends  chan *pb.WatchMembersResponse

	mu       sync.Mutex
	calls    []string
	badTags  []string
	afters   []uint64
	rotated  []byte
	confirms []uint64
	open     int
	watched  int
}

const followerRotation = 7

func (e *followerEdge) checkTag(ctx context.Context, method string) error {
	tags := metadata.ValueFromIncomingContext(ctx, "island-call")
	e.mu.Lock()
	defer e.mu.Unlock()
	e.calls = append(e.calls, method)
	bad := func(why string) error {
		e.badTags = append(e.badTags, method+": "+why)
		return status.Error(codes.Unauthenticated, why)
	}
	if len(tags) != 1 {
		return bad(fmt.Sprintf("%d island-call tags", len(tags)))
	}
	stamp, _, _ := strings.Cut(tags[0], ".")
	unix, err := strconv.ParseInt(stamp, 10, 64)
	if err != nil {
		return bad("no timestamp")
	}
	if (time.Since(time.Unix(unix, 0))).Abs() > time.Minute {
		return bad("stale timestamp")
	}
	if tags[0] != CallValue(e.base, method, unix) {
		return bad("wrong tag")
	}
	return nil
}

func (e *followerEdge) unary(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
	if err := e.checkTag(ctx, info.FullMethod); err != nil {
		return nil, err
	}
	return handler(ctx, req)
}

func (e *followerEdge) stream(srv any, ss grpc.ServerStream, info *grpc.StreamServerInfo, handler grpc.StreamHandler) error {
	if err := e.checkTag(ss.Context(), info.FullMethod); err != nil {
		return err
	}
	return handler(srv, ss)
}

func (e *followerEdge) History(_ context.Context, request *pb.IslandHistoryRequest) (*pb.IslandHistoryResponse, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.afters = append(e.afters, request.GetAfter())
	if request.GetAfter() == 0 {
		return &pb.IslandHistoryResponse{Rosters: []*pb.SignedRoster{e.roster}}, nil
	}
	return &pb.IslandHistoryResponse{}, nil
}

func (e *followerEdge) Rotate(_ context.Context, request *pb.RotateRequest) (*pb.RotateResponse, error) {
	ciphertext, secret, err := Encapsulate(request.GetKemPublicKey())
	if err != nil {
		return nil, status.Error(codes.InvalidArgument, err.Error())
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	e.rotated = secret
	return &pb.RotateResponse{KemCiphertext: ciphertext, Rotation: followerRotation}, nil
}

func (e *followerEdge) Confirm(_ context.Context, request *pb.ConfirmRequest) (*pb.ConfirmResponse, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.confirms = append(e.confirms, request.GetRotation())
	if request.GetRotation() != followerRotation {
		return nil, status.Error(codes.NotFound, "no such rotation")
	}
	return &pb.ConfirmResponse{}, nil
}

// WatchMembers holds the stream and sends what the test hands it.
func (e *followerEdge) WatchMembers(_ *pb.WatchMembersRequest, stream grpc.ServerStreamingServer[pb.WatchMembersResponse]) error {
	e.mu.Lock()
	e.open++
	e.watched++
	e.mu.Unlock()
	defer func() {
		e.mu.Lock()
		e.open--
		e.mu.Unlock()
	}()
	for {
		select {
		case response := <-e.sends:
			if err := stream.Send(response); err != nil {
				return err
			}
		case <-stream.Context().Done():
			return nil
		}
	}
}

// followerHub is the hub's agent: it answers pair offers signed with the hub
// keys, or with a broken signature while corrupt.
type followerHub struct {
	pb.UnimplementedHubServer
	private, public, device string
	signing                 rosterLock

	mu       sync.Mutex
	corrupt  bool
	secret   []byte
	pairs    int
	problems []string
}

func (h *followerHub) Pair(_ context.Context, request *pb.HubPairRequest) (*pb.HubPairResponse, error) {
	offer := request.GetOffer()
	h.mu.Lock()
	defer h.mu.Unlock()
	h.pairs++
	refuse := func(why string) (*pb.HubPairResponse, error) {
		h.problems = append(h.problems, why)
		return nil, status.Error(codes.PermissionDenied, why)
	}
	if offer.GetPeerKey() != h.public {
		return refuse("the offer is not for the hub")
	}
	shared, err := X25519(h.private, h.device)
	if err != nil {
		return refuse(err.Error())
	}
	identity, err := IdentityProofKey(shared, h.public, h.device)
	if err != nil {
		return refuse(err.Error())
	}
	if !bytes.Equal(PairMac(identity, OfferBytes(h.device, h.public, offer.GetKemPublicKey(), offer.GetIssuedUnix())), offer.GetProof()) {
		return refuse("the offer's proof is wrong")
	}
	ciphertext, secret, err := Encapsulate(offer.GetKemPublicKey())
	if err != nil {
		return refuse(err.Error())
	}
	message := AnswerBytes(h.device, h.public, offer.GetKemPublicKey(), ciphertext)
	ml, err := h.signing.ml.Sign(nil, message, nil)
	if err != nil {
		return refuse(err.Error())
	}
	ed := ed25519.Sign(h.signing.ed, message)
	if h.corrupt {
		ed[0] ^= 1
	}
	h.secret = secret
	return &pb.HubPairResponse{Answer: &pb.PairResponse{KemCiphertext: ciphertext, Ed25519Signature: ed, MlDsaSignature: ml}}, nil
}

func followerX25519(t *testing.T) (private, public string) {
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	return base64.StdEncoding.EncodeToString(key.Bytes()), base64.StdEncoding.EncodeToString(key.PublicKey().Bytes())
}

func followerPsk() string {
	key := make([]byte, 32)
	rand.Read(key)
	return base64.StdEncoding.EncodeToString(key)
}

func followerCertificate(t *testing.T) (tls.Certificate, []byte) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1),
		Subject:      pkix.Name{CommonName: "edge"},
		NotBefore:    time.Now().Add(-time.Hour),
		NotAfter:     time.Now().Add(time.Hour),
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, der
}

// followerServe serves on a fresh 127.0.0.1 port and returns its address.
func followerServe(t *testing.T, server *grpc.Server) string {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go server.Serve(listener)
	t.Cleanup(server.Stop)
	return listener.Addr().String()
}

// followerPeerPsk is the PresharedKey of the config's peer with publicKey.
func followerPeerPsk(t *testing.T, config, publicKey string) string {
	for _, block := range strings.Split(config, "\n\n") {
		if !strings.Contains(block, "\nPublicKey = "+publicKey+"\n") && !strings.HasSuffix(block, "\nPublicKey = "+publicKey) {
			continue
		}
		for _, line := range strings.Split(block, "\n") {
			if psk, ok := strings.CutPrefix(line, "PresharedKey = "); ok {
				return psk
			}
		}
		return ""
	}
	t.Fatalf("no peer %s in\n%s", publicKey, config)
	return ""
}

func followerEventually(t *testing.T, what string, done func() bool) {
	t.Helper()
	for deadline := time.Now().Add(10 * time.Second); !done(); time.Sleep(10 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatalf("waited 5 s for %s", what)
		}
	}
}

func followerStatus(t *testing.T, f *Follower) map[string]any {
	t.Helper()
	var message map[string]any
	if err := json.Unmarshal(f.Status(), &message); err != nil {
		t.Fatalf("status: %v", err)
	}
	return message
}

func TestFollowerAgainstEdgeAndHub(t *testing.T) {
	devicePrivate, device := followerX25519(t)
	hubPrivate, hubKey := followerX25519(t)
	_, edgeKey := followerX25519(t)
	_, laptopKey := followerX25519(t)
	_, edgeKem, err := MlKemKeyPair()
	if err != nil {
		t.Fatal(err)
	}
	lock := rosterNewLock(t, "phone", false)
	hubSigning := rosterNewLock(t, "hub", false)
	certificate, der := followerCertificate(t)
	edgeBase, hubBase := followerPsk(), followerPsk()

	at := &Deployment{
		Host:            "203.0.113.10",
		Port:            443,
		Certificate:     DerPem(der),
		HubKey:          hubKey,
		HubAddress:      "10.66.0.1",
		EdgeKey:         edgeKey,
		EdgeAddress:     "10.66.0.254",
		EdgeName:        "edge",
		EdgePort:        51820,
		Prefix:          24,
		CoordinatorPort: 8443,
		EdgeKem:         base64.StdEncoding.EncodeToString(edgeKem),
		HubSigning: HubSigning{
			Ed25519: base64.StdEncoding.EncodeToString(hubSigning.key.Ed25519),
			MlDsa:   base64.StdEncoding.EncodeToString(hubSigning.key.MlDsa),
		},
		PoolFirst:   "10.66.0.2",
		PoolLast:    "10.66.0.200",
		LockKeys:    []LockPin{lock.pin()},
		DeliverPort: 8444,
	}
	network := EncodeNetwork(at)
	if _, ok := DecodeNetwork(network); !ok {
		t.Fatal("the test's descriptor does not decode")
	}
	membership, err := proto.Marshal(&pb.Membership{
		Address: "10.66.0.5",
		Prefix:  24,
		Dns:     "10.66.0.1",
		Hub:     &pb.Endpoint{PublicKey: hubKey, PresharedKey: hubBase},
		Edge:    &pb.Endpoint{PublicKey: edgeKey, PresharedKey: edgeBase},
	})
	if err != nil {
		t.Fatal(err)
	}
	kept := map[string]string{
		keptNetwork:    base64.StdEncoding.EncodeToString(network),
		keptMembership: base64.StdEncoding.EncodeToString(membership),
		keptPrivateKey: devicePrivate,
	}
	roster := &pb.Roster{
		Version: 1,
		Members: []*pb.Admitted{
			{Name: "phone", PublicKey: device, Address: "10.66.0.5", ApprovedBy: Fingerprint(lock.key)},
			{Name: "laptop", PublicKey: laptopKey, Address: "10.66.0.7", ApprovedBy: Fingerprint(lock.key)},
		},
		LockKeys: rosterKeys(lock),
	}
	signedRoster := rosterSigned(t, roster, []rosterLock{lock}, nil)

	edge := &followerEdge{base: edgeBase, roster: signedRoster, sends: make(chan *pb.WatchMembersResponse, 1)}
	edgeServer := grpc.NewServer(
		grpc.Creds(credentials.NewServerTLSFromCert(&certificate)),
		grpc.UnaryInterceptor(edge.unary),
		grpc.StreamInterceptor(edge.stream),
	)
	pb.RegisterIslandServer(edgeServer, edge)
	hub := &followerHub{private: hubPrivate, public: hubKey, device: device, signing: hubSigning}
	hubServer := grpc.NewServer()
	pb.RegisterHubServer(hubServer, hub)
	routes := map[string]string{
		target(at.EdgeAddress, at.CoordinatorPort): followerServe(t, edgeServer),
		target(at.HubAddress, at.DeliverPort):      followerServe(t, hubServer),
	}
	// Not restored: a follower goroutine winding down after Stop may still
	// read it, and no other test in the package dials.
	dialer = func(string) func(context.Context, string) (net.Conn, error) {
		return func(ctx context.Context, address string) (net.Conn, error) {
			local, ok := routes[address]
			if !ok {
				return nil, fmt.Errorf("nothing listens at %s", address)
			}
			var plain net.Dialer
			return plain.DialContext(ctx, "tcp", local)
		}
	}

	host := &followerHost{kept: map[string]*string{}}
	f := Start(host, kept)
	t.Cleanup(f.Stop)

	t.Run("start applies at once", func(t *testing.T) {
		config, edgeAddress, count := host.lastApply()
		if count != 1 || edgeAddress != "10.66.0.254" {
			t.Fatalf("applied %d times, edge %q", count, edgeAddress)
		}
		for _, line := range []string{"[Interface]", "PrivateKey = " + devicePrivate, "Address = 10.66.0.5/24", "ListenPort = 51825", "DNS = 10.66.0.1", "AllowedIPs = 10.66.0.0/24", "AllowedIPs = 10.66.0.254/32", "Endpoint = 203.0.113.10:51820"} {
			wantHas(t, config, line, true)
		}
		wantEqual(t, followerPeerPsk(t, config, hubKey), hubBase)
		wantEqual(t, followerPeerPsk(t, config, edgeKey), edgeBase)
		if base, _ := host.keptValue(keptEdgeBase); base == nil || *base != edgeBase {
			t.Fatalf("edge base kept as %v", base)
		}
		if f.Status() == nil {
			t.Fatal("no status")
		}

		// Start's first pairing (2 s) and directory (1 s) runs fire while the
		// device is not approved yet; like a direct call, they reach nobody.
		f.pairHome()
		time.Sleep(2500 * time.Millisecond)
		hub.mu.Lock()
		pairs := hub.pairs
		hub.mu.Unlock()
		edge.mu.Lock()
		calls := append([]string(nil), edge.calls...)
		edge.mu.Unlock()
		if pairs != 0 {
			t.Fatalf("the hub got %d pair offers before approval", pairs)
		}
		for _, call := range calls {
			if call != "/island.v1.Island/WatchMembers" {
				t.Fatalf("the edge got %s before approval", call)
			}
		}
	})

	t.Run("an edge roster approves the device", func(t *testing.T) {
		f.syncWithHome()
		edge.mu.Lock()
		afters := append([]uint64(nil), edge.afters...)
		edge.mu.Unlock()
		wantEqual(t, afters, []uint64{0, 1})
		raw, _ := host.keptValue(keptRoster)
		if raw == nil {
			t.Fatal("no roster kept")
		}
		decoded, _ := base64.StdEncoding.DecodeString(*raw)
		held := &pb.SignedRoster{}
		if err := proto.Unmarshal(decoded, held); err != nil || !proto.Equal(held, signedRoster) {
			t.Fatalf("kept roster differs: %v", err)
		}
		history, _ := host.keptValue(keptHistory)
		var listed []string
		if history == nil || json.Unmarshal([]byte(*history), &listed) != nil || len(listed) != 1 || listed[0] != *raw {
			t.Fatalf("kept history %v", history)
		}
		f.mu.Lock()
		approved := f.approved()
		f.mu.Unlock()
		if !approved {
			t.Fatal("not approved by the roster")
		}
	})

	t.Run("rotate rekeys the edge link", func(t *testing.T) {
		f.rotate()
		edge.mu.Lock()
		secret, confirms := edge.rotated, append([]uint64(nil), edge.confirms...)
		edge.mu.Unlock()
		wantEqual(t, confirms, []uint64{followerRotation})
		want, err := RotatedFrom(secret, edgeBase)
		if err != nil {
			t.Fatal(err)
		}
		config, _, _ := host.lastApply()
		wantEqual(t, followerPeerPsk(t, config, edgeKey), want)
		wantEqual(t, followerPeerPsk(t, config, hubKey), hubBase)
		if pending, present := host.keptValue(keptPendingEdge); !present || pending != nil {
			t.Fatalf("pending edge key kept as %v", pending)
		}
		raw, _ := host.keptValue(keptMembership)
		decoded, _ := base64.StdEncoding.DecodeString(*raw)
		held := &pb.Membership{}
		if err := proto.Unmarshal(decoded, held); err != nil || held.GetEdge().GetPresharedKey() != want {
			t.Fatalf("membership kept with edge key %q: %v", held.GetEdge().GetPresharedKey(), err)
		}
	})

	t.Run("pairing with home", func(t *testing.T) {
		now := time.Now().UnixMilli()
		f.Heard(map[string]int64{hubKey: now, edgeKey: now})

		hub.mu.Lock()
		hub.corrupt = true
		hub.mu.Unlock()
		f.pairHome()
		config, _, _ := host.lastApply()
		wantEqual(t, followerPeerPsk(t, config, hubKey), hubBase)
		pairing, _ := followerStatus(t, f)["pairing"].(string)
		wantHas(t, pairing, "Pairing with home failed", true)
		wantHas(t, pairing, "no valid proof", true)

		hub.mu.Lock()
		hub.corrupt = false
		hub.mu.Unlock()
		f.pairHome()
		hub.mu.Lock()
		secret, pairs, problems := hub.secret, hub.pairs, hub.problems
		hub.mu.Unlock()
		if pairs != 2 || len(problems) > 0 {
			t.Fatalf("the hub got %d offers, problems %v", pairs, problems)
		}
		config, _, _ = host.lastApply()
		wantEqual(t, followerPeerPsk(t, config, hubKey), PairedFor(secret, device, hubKey))
		if pairing := followerStatus(t, f)["pairing"]; pairing != nil {
			t.Fatalf("pairing note %v after a good pairing", pairing)
		}
	})

	t.Run("the edge's stream lists a fellow and home's directory", func(t *testing.T) {
		directory, err := proto.Marshal(&pb.Directory{
			IssuedUnix:    time.Now().Unix(),
			Seen:          []*pb.Seen{{PublicKey: laptopKey, Host: "198.51.100.9", Port: 51827}},
			RosterVersion: 1,
			RosterDigest:  RosterDigest(signedRoster.GetRoster()),
			HubHost:       "198.51.100.1",
			HubPort:       51820,
		})
		if err != nil {
			t.Fatal(err)
		}
		message := append([]byte("island/v1 directory\x00"), directory...)
		ml, err := hubSigning.ml.Sign(nil, message, nil)
		if err != nil {
			t.Fatal(err)
		}
		edge.sends <- &pb.WatchMembersResponse{
			Neighbours: []*pb.Neighbour{{Name: "laptop", Address: "10.66.0.7", PublicKey: laptopKey, Host: "198.51.100.9", Port: 51827}},
			Directory:  &pb.SignedDirectory{Directory: directory, Ed25519Signature: ed25519.Sign(hubSigning.ed, message), MlDsaSignature: ml},
		}
		followerEventually(t, "the laptop to be listed", func() bool {
			fellows, _ := followerStatus(t, f)["fellows"].([]any)
			for _, each := range fellows {
				if fellow, _ := each.(map[string]any); fellow["publicKey"] == laptopKey && fellow["name"] == "laptop" && fellow["address"] == "10.66.0.7" {
					return true
				}
			}
			return false
		})
		followerEventually(t, "the hub endpoint to be kept", func() bool {
			endpoint, _ := host.keptValue(keptHubEndpoint)
			return endpoint != nil && *endpoint == "198.51.100.1:51820"
		})
		wantEqual(t, followerStatus(t, f)["hub"], "198.51.100.1:51820")
	})

	t.Run("a configuration the tunnel did not take is handed over again", func(t *testing.T) {
		config, _, before := host.lastApply()
		f.ApplyFailed("the adapter is busy")
		if failure, _ := followerStatus(t, f)["failure"].(string); !strings.Contains(failure, "the adapter is busy") {
			t.Fatalf("status failure %q", failure)
		}
		followerEventually(t, "the configuration again", func() bool {
			again, _, after := host.lastApply()
			return after == before+1 && again == config
		})
		if failure := followerStatus(t, f)["failure"]; failure != nil {
			t.Fatalf("status failure %v after applying again", failure)
		}
	})

	t.Run("stop ends cleanly", func(t *testing.T) {
		f.Stop()
		followerEventually(t, "the stream to close", func() bool {
			edge.mu.Lock()
			defer edge.mu.Unlock()
			return edge.open == 0
		})
		_, _, before := host.lastApply()
		now := time.Now().UnixMilli()
		f.Heard(map[string]int64{hubKey: now, edgeKey: now})
		f.Reload()
		f.Stop()
		if _, _, after := host.lastApply(); after != before {
			t.Fatalf("applied %d times after Stop", after-before)
		}
		edge.mu.Lock()
		defer edge.mu.Unlock()
		if len(edge.badTags) > 0 || len(edge.calls) < 5 || edge.watched == 0 {
			t.Fatalf("edge calls %v, bad tags %v", edge.calls, edge.badTags)
		}
	})
}
