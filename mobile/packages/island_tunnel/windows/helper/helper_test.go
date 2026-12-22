package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

const (
	alice = "S-1-5-21-1-2-3-1001"
	bob   = "S-1-5-21-1-2-3-1002"
)

type fakeTunnel struct {
	up        bool
	refuses   error
	applied   []*quick
	heard     map[wireKey]int64
	resolvers []netip.Addr
}

func (fake *fakeTunnel) present() bool { return fake.up }

func (fake *fakeTunnel) apply(_ netip.AddrPort, _, next *quick) error {
	if fake.refuses != nil {
		return fake.refuses
	}
	fake.up, fake.applied = true, append(fake.applied, next)
	return nil
}

func (fake *fakeTunnel) takeDown() error {
	fake.up = false
	return nil
}

func (fake *fakeTunnel) handshakes() (map[wireKey]int64, error) { return fake.heard, nil }

func (fake *fakeTunnel) resolve(servers []netip.Addr) error {
	fake.resolvers = servers
	return nil
}

func testKeyPair(t *testing.T) (string, string) {
	t.Helper()
	made, err := madeKeyPair()
	if err != nil {
		t.Fatal(err)
	}
	return made["private"].(string), made["public"].(string)
}

type helper struct {
	*daemon
	*testing.T
	fake *fakeTunnel
	home wireKey
	edge wireKey
	text string
}

func newHelper(t *testing.T, consent func(caller, string) error) *helper {
	t.Helper()
	fake := &fakeTunnel{}
	private, _ := testKeyPair(t)
	_, home := testKeyPair(t)
	_, edge := testKeyPair(t)
	homeKey, _ := parseKey(home)
	edgeKey, _ := parseKey(edge)
	return &helper{
		daemon: newDaemon(fake, &state{directory: t.TempDir()}, consent, func(string) {}, 5*time.Minute),
		T:      t,
		fake:   fake,
		home:   homeKey,
		edge:   edgeKey,
		text: "[Interface]\nPrivateKey = " + private + "\nAddress = 10.20.0.10/24\nDNS = 10.20.0.1\n" +
			"\n[Peer]\nPublicKey = " + home + "\nPresharedKey = " + private + "\nAllowedIPs = 10.20.0.0/24\nEndpoint = 192.0.2.1:51820\nPersistentKeepalive = 25\n" +
			"\n[Peer]\nPublicKey = " + edge + "\nAllowedIPs = 10.20.0.3/32\nEndpoint = 192.0.2.3:51820\n",
	}
}

func (each *helper) as(user string) net.Conn {
	near, far := net.Pipe()
	go each.talk(far, func() (caller, error) { return caller{user: user}, nil })
	each.Cleanup(func() { near.Close() })
	return near
}

func (each *helper) call(user string, asked fields) fields {
	each.Helper()
	connection := each.as(user)
	defer connection.Close()
	if err := writeFrame(connection, asked); err != nil {
		each.Fatal(err)
	}
	return each.next(connection)
}

func (each *helper) next(connection net.Conn) fields {
	each.Helper()
	body, err := readFrame(connection)
	if err != nil {
		each.Fatal(err)
	}
	var answer fields
	if err := json.Unmarshal(body, &answer); err != nil {
		each.Fatal(err)
	}
	return answer
}

func (each *helper) expect(answer fields, key string, wanted any) {
	each.Helper()
	if given := answer[key]; fmt.Sprint(given) != fmt.Sprint(wanted) {
		each.Fatalf("%s is %v and not %v in %v", key, given, wanted, answer)
	}
}

func (each *helper) refused(answer fields, code string) {
	each.Helper()
	each.expect(answer, "reply", "error")
	each.expect(answer, "code", code)
}

func bytesOf(t *testing.T, given any) []byte {
	t.Helper()
	found, err := base64.StdEncoding.DecodeString(given.(string))
	if err != nil {
		t.Fatal(err)
	}
	return found
}

func TestFramesAreBounded(t *testing.T) {
	for _, header := range [][]byte{{0, 0x80, 0, 1}, {0, 0}, {0, 0, 0, 2, 'x'}} {
		if _, err := readFrame(bytes.NewReader(header)); err == nil {
			t.Errorf("% x reads as a frame", header)
		}
	}
	var sent bytes.Buffer
	if err := writeBytes(&sent, []byte("island")); err != nil || sent.String() != "\x00\x00\x00\x06island" {
		t.Errorf("a frame is %q", sent.String())
	}
}

func TestRequestsMatchTheApp(t *testing.T) {
	asked, err := decodeRequest([]byte(`{"call":"apply","config":"[Interface]","edge":"10.20.0.3"}`))
	if err != nil || asked.Config != "[Interface]" || asked.Edge != "10.20.0.3" {
		t.Error(asked, err)
	}
	asked, err = decodeRequest([]byte(`{"call":"kemDecapsulate","handle":7,"ciphertext":"AAE="}`))
	if err != nil || asked.Handle != 7 || !bytes.Equal(asked.Ciphertext, []byte{0, 1}) {
		t.Error(asked, err)
	}
	asked, err = decodeRequest([]byte(`{"call":"lockSign","message":"AAE=","reason":"Admit laptop"}`))
	if err != nil || !bytes.Equal(asked.signed, []byte{0, 1}) || asked.Reason != "Admit laptop" {
		t.Error(asked, err)
	}
	for _, text := range []string{`{"call":"format"}`, `{"call":"x25519","private":"k"}`, `[]`, `{"call":"setWanted"}`, `{"call":"setWanted","on":null}`, `{"call":"lockSign","message":"not base64","reason":"r"}`} {
		if _, err := decodeRequest([]byte(text)); err == nil {
			t.Errorf("%s is taken", text)
		}
	}
}

func TestConfigurationsAreReadAndTheDefaultRouteRefused(t *testing.T) {
	each := newHelper(t, nil)
	config, err := parseQuick(each.text)
	if err != nil {
		t.Fatal(err)
	}
	if len(config.peers) != 2 || config.peers[0].public != each.home || config.peers[0].keepalive != 25 || config.peers[1].preshared != (wireKey{}) || config.addresses[0].String() != "10.20.0.10/24" || config.dns[0].String() != "10.20.0.1" {
		t.Errorf("read as %+v", config)
	}
	for from, to := range map[string]string{
		"10.20.0.3/32":     "0.0.0.0/0",
		"10.20.0.0/24":     "10.20.0.0/24, ::/0",
		"10.20.0.10/24":    "10.20.0.10",
		"[Interface]":      "[Other]",
		"PrivateKey":       "Private",
		"= 25":             "= soon",
		each.home.String(): "k",
	} {
		if _, err := parseQuick(strings.Replace(each.text, from, to, 1)); err == nil {
			t.Errorf("%s for %s is taken", to, from)
		}
	}
	if _, err := parseQuick(each.text + "[Peer]\nAllowedIPs = 10.20.0.11/32\n"); err == nil {
		t.Error("a peer without a key is taken")
	}
}

func TestEdgesParseAsTheOtherPlatformsDo(t *testing.T) {
	for text, wanted := range map[string]string{"10.20.0.3": "10.20.0.3:7400", "10.20.0.3:7443": "10.20.0.3:7443"} {
		if edge, err := parseEdge(text); err != nil || edge.String() != wanted {
			t.Errorf("%s is %s, %v", text, edge, err)
		}
	}
	for _, text := range []string{"", "0.0.0.0", "10.20.0.3:0", "10.20.0.3:65536", "10.20.0.3:", "fd00::1", "[fd00::1]:7400", "edge"} {
		if edge, err := parseEdge(text); err == nil {
			t.Errorf("%s is %s", text, edge)
		}
	}
}

func TestLinksHaveRolesAndAges(t *testing.T) {
	each := newHelper(t, nil)
	config, _ := parseQuick(each.text)
	edge := netip.MustParseAddr("10.20.0.3")
	if said := config.started(edge); said != "2 peers (home "+each.home.short()+", edge "+each.edge.short()+")" {
		t.Error(said)
	}
	if said := config.changes(config, edge); said != "nothing changed" {
		t.Error(said)
	}
	wider := *config
	wider.peers = append([]quickPeer{}, config.peers...)
	wider.peers[0].preshared = each.edge
	wider.peers[1].endpoint = ""
	wider.peers = append(wider.peers, quickPeer{public: wireKey{1}})
	if said := config.changes(&wider, edge); said != "1 added (neighbour AQAAAAAA); key rotated for home "+each.home.short()+"; endpoint of edge "+each.edge.short()+" now none" {
		t.Error(said)
	}
	if said := wider.changes(config.kept(1), edge); !strings.HasPrefix(said, "2 removed (") {
		t.Error(said)
	}
	if !alive(1000, 900) || alive(1000, 820) || alive(1000, 0) {
		t.Error("a link is alive for 180 seconds after a handshake")
	}
	for handshake, wanted := range map[int64]string{0: "never", 990: "10 s ago", 700: "5 min ago"} {
		if said := age(1000, handshake); said != wanted {
			t.Errorf("%d is %s", handshake, said)
		}
	}
}

func TestKeysMatchTheProtocol(t *testing.T) {
	agreement, err := agreed("dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo=", "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=")
	if err != nil || encoded(agreement["shared"].([]byte)) != "Sl2dW6TOLeFyjjv0gDUPJeB+IclH0Z4zdvCbPB4WF0I=" {
		t.Error(agreement, err)
	}
	for private, public := range map[string]string{
		"dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo=": "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=",
		"XasIfmJKikt54X+Lg4AO5m87sSkmGLb9HC+LJ/+I4Os=": "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=",
	} {
		if made, err := publicOf(private); err != nil || made["public"] != public {
			t.Error(made, err)
		}
	}
	if _, err := agreed("dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo=", encoded(make([]byte, 32))); err == nil {
		t.Error("a peer key of small order is taken")
	}
	seeds := make([]byte, seedsLength)
	for at := range seeds {
		seeds[at] = byte(at)
	}
	key, err := lockFromSeeds(seeds)
	if err != nil {
		t.Fatal(err)
	}
	digest := sha256.Sum256(key.public().MlDsa)
	if hex.EncodeToString(key.public().Ed25519) != "03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8" || hex.EncodeToString(digest[:]) != "408071bcaf4fe051b0b68f8e5b2a9dbbc15dabd9440757bf197a677bbca50b9b" {
		t.Errorf("the seeds make %x and %x", key.public().Ed25519, digest)
	}
}

func TestMLKEMHandlesOpenOnceAndForTheirUserAlone(t *testing.T) {
	each := newHelper(t, nil)
	made := each.call(alice, fields{"call": "kemKeyPair"})
	sealed := each.call(bob, fields{"call": "kemEncapsulate", "public": made["public"]})
	opening := fields{"call": "kemDecapsulate", "handle": made["handle"], "ciphertext": sealed["ciphertext"]}
	each.refused(each.call(bob, opening), kemProblem)
	each.expect(each.call(alice, opening), "secret", sealed["secret"])
	each.refused(each.call(alice, opening), kemProblem)
	each.refused(each.call(alice, fields{"call": "kemEncapsulate", "public": "AAE="}), kemProblem)
}

func TestMLKEMHandlesExpire(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		all := kems{}
		made, err := all.make(alice)
		if err != nil {
			t.Fatal(err)
		}
		sealed, err := sealedTo(made["public"].([]byte))
		if err != nil {
			t.Fatal(err)
		}
		time.Sleep(kemLifetime)
		if _, err := all.open(alice, made["handle"].(uint64), sealed["ciphertext"].([]byte)); err == nil {
			t.Error("a key opens after its two minutes")
		}
	})
}

func TestTheLockKeySignsOnlyOnTheOwnersYes(t *testing.T) {
	var reasons []string
	each := newHelper(t, func(asking caller, reason string) error {
		reasons = append(reasons, asking.user+" "+reason)
		if reason != "Admit laptop" {
			return errors.New("the owner did not confirm")
		}
		return nil
	})
	message := encoded([]byte("island/v1 roster"))
	signing := fields{"call": "lockSign", "message": message, "reason": "Admit laptop"}
	each.expect(each.call(alice, fields{"call": "lockPublic"}), "lock", nil)
	each.refused(each.call(alice, signing), noLock)
	made := each.call(alice, fields{"call": "lockCreate"})["lock"].(fields)
	each.expect(each.call(alice, fields{"call": "lockCreate"}), "lock", made)
	each.expect(each.call(bob, fields{"call": "lockPublic"}), "lock", nil)
	if seeds, err := os.ReadFile(each.state.path("lock", alice)); err != nil || len(seeds) != seedsLength {
		t.Error(len(seeds), err)
	}
	signed := each.call(alice, signing)
	verify := fields{"call": "lockVerify", "ed25519Public": made["ed25519"], "mlDsaPublic": made["mlDsa"], "message": message, "ed25519Signature": signed["ed25519"], "mlDsaSignature": signed["mlDsa"]}
	each.expect(each.call(bob, verify), "valid", true)
	for changed, with := range map[string]any{"message": encoded([]byte("other")), "ed25519Signature": encoded(make([]byte, 64)), "mlDsaSignature": encoded(make([]byte, 3309)), "mlDsaPublic": "AAE=", "ed25519Public": "AAE="} {
		other := fields{}
		for name, value := range verify {
			other[name] = value
		}
		other[changed] = with
		each.expect(each.call(bob, other), "valid", false)
	}
	each.refused(each.call(alice, fields{"call": "lockSign", "message": message, "reason": "Remove phone"}), cancelled)
	each.refused(each.call(alice, fields{"call": "lockSign", "message": message, "reason": " "}), lockProblem)
	if strings.Join(reasons, ", ") != alice+" Admit laptop, "+alice+" Remove phone" {
		t.Error(reasons)
	}
	if err := os.WriteFile(each.state.path("lock", alice), []byte("short"), 0o600); err != nil {
		t.Fatal(err)
	}
	each.refused(each.call(alice, signing), lockProblem)
	each.refused(each.call(alice, fields{"call": "lockCreate"}), lockProblem)
}

func TestTheRecoveryPhrasesSeedsSignWithoutAsking(t *testing.T) {
	each := newHelper(t, func(caller, string) error { return errors.New("asked") })
	seeds := encoded(bytes.Repeat([]byte{7}, seedsLength))
	made := each.call(alice, fields{"call": "lockPublicFromSeeds", "seeds": seeds})["lock"].(fields)
	signed := each.call(alice, fields{"call": "lockSignWithSeeds", "seeds": seeds, "message": "AAE="})
	if !verified(pair{bytesOf(t, made["ed25519"]), bytesOf(t, made["mlDsa"])}, []byte{0, 1}, pair{bytesOf(t, signed["ed25519"]), bytesOf(t, signed["mlDsa"])}) {
		t.Error("the signature does not check")
	}
	each.refused(each.call(alice, fields{"call": "lockPublicFromSeeds", "seeds": encoded(make([]byte, 32))}), lockProblem)
}

func TestSecretsStayWithTheirUser(t *testing.T) {
	each := newHelper(t, nil)
	reading := fields{"call": "secretRead", "key": "island/../key"}
	each.expect(each.call(alice, fields{"call": "secretWrite", "key": "island/../key", "value": "kept 🌴"}), "reply", "done")
	each.expect(each.call(alice, reading), "value", "kept 🌴")
	each.expect(each.call(bob, reading), "value", nil)
	if kept, err := filepath.Glob(filepath.Join(each.state.directory, "secrets-"+alice, "*")); err != nil || len(kept) != 1 || filepath.Base(kept[0]) != hex.EncodeToString([]byte("island/../key")) {
		t.Error(kept, err)
	}
	each.expect(each.call(alice, fields{"call": "secretDelete", "key": "island/../key"}), "reply", "done")
	each.expect(each.call(alice, fields{"call": "secretDelete", "key": "island/../key"}), "reply", "done")
	each.expect(each.call(alice, reading), "value", nil)
	each.refused(each.call(alice, fields{"call": "secretRead", "key": ""}), tunnelProblem)
	each.refused(each.call(alice, fields{"call": "secretWrite", "key": strings.Repeat("k", 101), "value": "v"}), tunnelProblem)
}

func TestTheLogKeepsTwoPartsOfAMegabyte(t *testing.T) {
	kept := &state{directory: t.TempDir()}
	for count := range 30_000 {
		if _, err := kept.record(entry{user: alice, origin: "tunnel", category: "tunnel", message: fmt.Sprintf("line %d %s", count, strings.Repeat("x", 60))}); err != nil {
			t.Fatal(err)
		}
	}
	kept.record(entry{user: alice, origin: "app", category: "follow", failed: true, message: "the last\nline"})
	text := kept.readLog(alice)
	if len(text) > 2*logLimit+200 || len(text) <= logLimit || !strings.HasSuffix(text, " app follow error: the last line\n") || strings.Contains(text, "line 0 ") {
		t.Errorf("the log holds %d bytes", len(text))
	}
	if kept.readLog(bob) != "" {
		t.Error("one user reads another's log")
	}
}

func TestTheTunnelFollowsTheOwnersChoice(t *testing.T) {
	each := newHelper(t, nil)
	applying := fields{"call": "apply", "config": each.text, "edge": "10.20.0.3"}
	each.refused(each.call(alice, fields{"call": "apply", "config": each.text}), tunnelProblem)
	each.expect(each.call(alice, fields{"call": "state"}), "state", "disconnected")
	each.expect(each.call(alice, applying), "started", true)
	each.expect(each.call(alice, fields{"call": "state"}), "state", "connected")
	digest := sha256.Sum256([]byte(each.text))
	each.expect(each.call(bob, fields{"call": "running"}), "digest", hex.EncodeToString(digest[:]))

	each.fake.refuses = errors.New("no")
	each.refused(each.call(alice, applying), tunnelProblem)
	each.expect(each.call(alice, fields{"call": "lastError"}), "error", "no")
	each.fake.refuses = nil
	each.refused(each.call(alice, fields{"call": "apply", "config": strings.Replace(each.text, "10.20.0.3/32", "0.0.0.0/0", 1), "edge": "10.20.0.3"}), tunnelProblem)
	if said := each.call(alice, fields{"call": "lastError"})["error"].(string); !strings.Contains(said, "default route") {
		t.Error(said)
	}

	each.expect(each.call(alice, fields{"call": "down"}), "reply", "done")
	each.expect(each.call(alice, fields{"call": "setWanted", "on": false}), "reply", "done")
	each.expect(each.call(alice, fields{"call": "wanted"}), "on", false)
	each.expect(each.call(bob, fields{"call": "wanted"}), "on", true)
	if err := os.Mkdir(each.state.path("wanted", bob), 0o700); err != nil {
		t.Fatal(err)
	}
	each.expect(each.call(bob, applying), "started", false)
	each.expect(each.call(alice, applying), "started", false)
	if each.fake.up {
		t.Error("the tunnel starts while island is off")
	}
	each.expect(each.call(alice, fields{"call": "log", "category": "follow", "message": "from the test"}), "reply", "done")
	text := each.call(alice, fields{"call": "readLog"})["text"].(string)
	for _, wanted := range []string{"tunnel tunnel: started: 2 peers (home ", "tunnel tunnel error: applying failed: no", "tunnel tunnel: stop: asked by the app", "tunnel follow: turned off by the owner", "not starting the tunnel: the owner turned island off", "app follow: from the test"} {
		if !strings.Contains(text, wanted) {
			t.Errorf("the log does not say %q", wanted)
		}
	}
	config, _ := parseQuick(each.text)
	if strings.Contains(text, config.private.String()) {
		t.Error("the log says a private key")
	}
}

func TestTheMonitorFollowsLinksAndRestoresTheTunnel(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		each := newHelper(t, nil)
		stopped := make(chan struct{})
		defer close(stopped)
		go each.monitor(stopped)
		stranger := "\n[Peer]\nPublicKey = " + encoded(bytes.Repeat([]byte{9}, 32)) + "\nAllowedIPs = 10.20.0.11/32\n"
		each.expect(each.call(alice, fields{"call": "apply", "config": each.text + stranger, "edge": "10.20.0.3"}), "started", true)

		watching, others := each.as(alice), each.as(bob)
		for _, connection := range []net.Conn{watching, others} {
			if err := writeFrame(connection, fields{"call": "watch"}); err != nil {
				t.Fatal(err)
			}
			each.expect(each.next(connection), "reply", "watching")
			each.expect(each.next(connection), "state", "connected")
		}
		until := func(connection net.Conn, wanted func(fields) bool) {
			t.Helper()
			for !wanted(each.next(connection)) {
			}
		}
		logged := func(text string) func(fields) bool {
			return func(given fields) bool {
				return given["event"] == "log" && strings.Contains(given["line"].(string), text)
			}
		}

		each.guard.Lock()
		at := time.Now().Unix()
		each.fake.heard = map[wireKey]int64{each.home: at}
		each.guard.Unlock()
		until(watching, func(given fields) bool {
			return given["event"] == "link" && given["key"] == each.home.String() && int64(given["handshake"].(float64)) == at
		})
		until(watching, logged("DNS through home's resolver"))
		each.guard.Lock()
		if len(each.fake.resolvers) != 1 {
			t.Error("names do not go to home while its link is alive")
		}
		each.guard.Unlock()
		until(watching, logged("home "+each.home.short()+" is silent: last handshake 3 min ago"))
		until(watching, logged("DNS from the network"))
		each.guard.Lock()
		if each.fake.resolvers != nil {
			t.Error("names go to a silent home")
		}
		each.fake.up, each.fake.refuses = false, errors.New("no")
		each.guard.Unlock()
		until(watching, logged("starting it again"))
		until(watching, logged("starting again failed"))
		each.guard.Lock()
		each.fake.refuses = nil
		each.guard.Unlock()
		failedAt := time.Now()
		each.woke("the network changed")
		until(watching, func(given fields) bool { return given["event"] == "wake" })
		until(watching, logged("started again: 3 peers"))
		if waited := time.Since(failedAt); waited > time.Second {
			t.Errorf("a network change starts the tunnel again after %s", waited)
		}

		for _, expected := range []fields{{"event": "state", "state": "connecting"}, {"event": "wake"}, {"event": "state", "state": "connected"}} {
			given := each.next(others)
			if fmt.Sprint(given) != fmt.Sprint(expected) {
				t.Errorf("another user is told %v and not %v", given, expected)
			}
		}

		watching.Close()
		others.Close()
		time.Sleep(4 * time.Minute)
		each.guard.Lock()
		if each.applied.trimmed {
			t.Error("the neighbours are dropped before the five minutes are over")
		}
		each.guard.Unlock()
		time.Sleep(3 * time.Minute)
		each.guard.Lock()
		if !each.applied.trimmed || len(each.fake.applied[len(each.fake.applied)-1].peers) != 2 {
			t.Error("the neighbours stay with the app gone")
		}
		each.guard.Unlock()
		each.expect(each.call(alice, fields{"call": "running"}), "digest", nil)
	})
}
