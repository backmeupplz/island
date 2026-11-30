package follow

import (
	"crypto/ed25519"
	"crypto/mldsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"math"
	"strings"
	"testing"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// Ports the roster cases of mobile/test/network_test.dart with real lock
// keys instead of its fake verifier, and walks the other paths of
// roster_check.dart.

type rosterLock struct {
	key *pb.LockKey
	ed  ed25519.PrivateKey
	ml  *mldsa.PrivateKey
}

func rosterNewLock(t *testing.T, name string, recovery bool) rosterLock {
	edPublic, ed, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	ml, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	return rosterLock{
		key: &pb.LockKey{Ed25519: edPublic, MlDsa: ml.PublicKey().Bytes(), Name: name, Recovery: recovery},
		ed:  ed,
		ml:  ml,
	}
}

func (l rosterLock) pin() LockPin {
	return LockPin{
		Name:     l.key.Name,
		Ed25519:  base64.StdEncoding.EncodeToString(l.key.Ed25519),
		MlDsa:    base64.StdEncoding.EncodeToString(l.key.MlDsa),
		Recovery: l.key.Recovery,
	}
}

func (l rosterLock) sign(t *testing.T, message []byte) (fingerprint, ed, ml []byte) {
	ml, err := l.ml.Sign(nil, message, nil)
	if err != nil {
		t.Fatal(err)
	}
	return Fingerprint(l.key), ed25519.Sign(l.ed, message), ml
}

func rosterSigned(t *testing.T, roster *pb.Roster, by []rosterLock, carried []byte) *pb.SignedRoster {
	data, err := proto.Marshal(roster)
	if err != nil {
		t.Fatal(err)
	}
	message := RosterSignedBytes(data)
	signer, ed, ml := by[0].sign(t, message)
	signed := &pb.SignedRoster{Roster: data, Signer: signer, Ed25519Signature: ed, MlDsaSignature: ml, Network: carried}
	for _, lock := range by[1:] {
		signer, ed, ml := lock.sign(t, message)
		signed.Countersignatures = append(signed.Countersignatures, &pb.Countersignature{Signer: signer, Ed25519Signature: ed, MlDsaSignature: ml})
	}
	return signed
}

func rosterKeys(locks ...rosterLock) []*pb.LockKey {
	var keys []*pb.LockKey
	for _, lock := range locks {
		keys = append(keys, proto.Clone(lock.key).(*pb.LockKey))
	}
	return keys
}

type rosterFixture struct {
	phone, laptop, recovery, stranger rosterLock
	start                             *Deployment
	owner                             *pb.Admitted
}

func rosterSetUp(t *testing.T) rosterFixture {
	f := rosterFixture{
		phone:    rosterNewLock(t, "phone", false),
		laptop:   rosterNewLock(t, "laptop", false),
		recovery: rosterNewLock(t, "recovery", true),
		stranger: rosterNewLock(t, "stranger", false),
		owner:    &pb.Admitted{Name: "phone", PublicKey: "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k=", Address: "10.66.0.11"},
	}
	f.start = networkVector()
	f.start.LockKeys = []LockPin{f.phone.pin(), f.laptop.pin()}
	f.start.MinRosterVersion = 0
	f.start.RosterDigest = ""
	return f
}

func TestRosterFirstFromThePins(t *testing.T) {
	f := rosterSetUp(t)
	first := &pb.Roster{Version: 1, LockKeys: Genesis(f.start), Members: []*pb.Admitted{f.owner}}
	accept := func(name string, signed *pb.SignedRoster, at *Deployment, want bool) {
		t.Helper()
		if got := Verified(signed, nil, at) != nil; got != want {
			t.Errorf("%s: verified %v", name, got)
		}
	}
	accept("one pinned key", rosterSigned(t, first, []rosterLock{f.phone}, nil), f.start, true)
	accept("the other pinned key", rosterSigned(t, first, []rosterLock{f.laptop}, nil), f.start, true)
	accept("a key not pinned", rosterSigned(t, first, []rosterLock{f.stranger}, nil), f.start, false)
	accept("as many countersignatures as keys", rosterSigned(t, first, []rosterLock{f.phone, f.laptop, f.laptop}, nil), f.start, false)

	zero := proto.Clone(first).(*pb.Roster)
	zero.Version = 0
	accept("version 0", rosterSigned(t, zero, []rosterLock{f.phone}, nil), f.start, false)

	forged := rosterSigned(t, first, []rosterLock{f.phone}, nil)
	forged.MlDsaSignature[0] ^= 1
	accept("a broken ML-DSA half", forged, f.start, false)
	forged = rosterSigned(t, first, []rosterLock{f.phone}, nil)
	forged.Ed25519Signature[0] ^= 1
	accept("a broken Ed25519 half", forged, f.start, false)
	accept("not a roster", &pb.SignedRoster{Roster: []byte{0xff}}, f.start, false)

	floor := *f.start
	floor.MinRosterVersion = 2
	accept("below the floor", rosterSigned(t, first, []rosterLock{f.phone}, nil), &floor, false)
	floor.MinRosterVersion = -1 // a floor past 2^63, a negative int in Dart
	accept("a floor past 2^63", rosterSigned(t, first, []rosterLock{f.phone}, nil), &floor, true)

	signed := rosterSigned(t, first, []rosterLock{f.phone}, nil)
	pinned := *f.start
	pinned.RosterDigest = strings.ToUpper(hex.EncodeToString(RosterDigest(signed.Roster)))
	accept("the pinned digest", signed, &pinned, true)
	pinned.RosterDigest = hex.EncodeToString(make([]byte, 32))
	accept("another digest", signed, &pinned, false)

	more := proto.Clone(first).(*pb.Roster)
	more.LockKeys = append(more.LockKeys, proto.Clone(f.recovery.key).(*pb.LockKey))
	accept("new lock keys by one", rosterSigned(t, more, []rosterLock{f.phone}, nil), f.start, false)
	accept("new lock keys by two", rosterSigned(t, more, []rosterLock{f.phone, f.laptop}, nil), f.start, true)
	accept("new lock keys by one twice", rosterSigned(t, more, []rosterLock{f.phone, f.phone}, nil), f.start, false)

	recovering := *f.start
	recovering.LockKeys = append(recovering.LockKeys, f.recovery.pin())
	fewer := proto.Clone(first).(*pb.Roster)
	fewer.LockKeys = rosterKeys(f.phone)
	accept("new lock keys by the recovery key", rosterSigned(t, fewer, []rosterLock{f.recovery}, nil), &recovering, true)
}

func TestRosterWellFormed(t *testing.T) {
	f := rosterSetUp(t)
	member := func(name, key, address string) *pb.Admitted {
		return &pb.Admitted{Name: name, PublicKey: key, Address: address}
	}
	other := "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="
	guest := networkBase64(32, func(at int) int { return at*31 + 1 })
	short := proto.Clone(f.phone.key).(*pb.LockKey)
	short.MlDsa = short.MlDsa[:1951]
	for _, c := range []struct {
		name    string
		keys    []*pb.LockKey
		members []*pb.Admitted
		want    bool
	}{
		{"a member", rosterKeys(f.phone), []*pb.Admitted{f.owner}, true},
		{"no members", rosterKeys(f.phone), nil, true},
		{"only a recovery key", rosterKeys(f.recovery), nil, false},
		{"no lock keys", nil, nil, false},
		{"a short ML-DSA key", []*pb.LockKey{short}, nil, false},
		{"two members", rosterKeys(f.phone), []*pb.Admitted{f.owner, member("Guest", guest, "10.66.0.30")}, true},
		{"one label twice", rosterKeys(f.phone), []*pb.Admitted{f.owner, member("Phone!", guest, "10.66.0.30")}, false},
		{"one address twice", rosterKeys(f.phone), []*pb.Admitted{f.owner, member("guest", guest, "10.66.0.11")}, false},
		{"one key twice", rosterKeys(f.phone), []*pb.Admitted{f.owner, member("guest", f.owner.PublicKey, "10.66.0.30")}, false},
		{"a machine's key", rosterKeys(f.phone), []*pb.Admitted{member("guest", other, "10.66.0.30")}, false},
		{"outside the pool", rosterKeys(f.phone), []*pb.Admitted{member("guest", guest, "10.66.0.201")}, false},
		{"a name with no label", rosterKeys(f.phone), []*pb.Admitted{member("🏝", guest, "10.66.0.30")}, false},
	} {
		if got := WellFormed(&pb.Roster{LockKeys: c.keys, Members: c.members}, f.start); got != c.want {
			t.Errorf("%s: %v", c.name, got)
		}
	}
}

func TestRosterChainsOnTheHeldOne(t *testing.T) {
	f := rosterSetUp(t)
	f.start.LockKeys = append(f.start.LockKeys, f.recovery.pin())
	held := rosterSigned(t, &pb.Roster{Version: 1, LockKeys: Genesis(f.start), Members: []*pb.Admitted{f.owner}}, []rosterLock{f.phone}, nil)
	next := func(version uint64, previous []byte) *pb.Roster {
		return &pb.Roster{Version: version, LockKeys: Genesis(f.start), Previous: previous}
	}
	accept := func(name string, signed, current *pb.SignedRoster, want bool) {
		t.Helper()
		if got := Verified(signed, current, f.start) != nil; got != want {
			t.Errorf("%s: verified %v", name, got)
		}
	}
	linked := RosterDigest(held.Roster)
	accept("the next version", rosterSigned(t, next(2, linked), []rosterLock{f.laptop}, nil), held, true)
	accept("a skipped version", rosterSigned(t, next(3, linked), []rosterLock{f.laptop}, nil), held, false)
	accept("the same version", rosterSigned(t, next(1, linked), []rosterLock{f.laptop}, nil), held, false)
	accept("an unlinked one", rosterSigned(t, next(2, nil), []rosterLock{f.laptop}, nil), held, false)
	accept("an unlinked one by the recovery key", rosterSigned(t, next(2, nil), []rosterLock{f.recovery}, nil), held, true)

	// The pinned digest is for a device without a roster; the floor holds
	// for every roster.
	pinned := *f.start
	pinned.RosterDigest = hex.EncodeToString(make([]byte, 32))
	if Verified(rosterSigned(t, next(2, linked), []rosterLock{f.laptop}, nil), held, &pinned) == nil {
		t.Error("a held roster is held to the pinned digest")
	}
	pinned.MinRosterVersion = 5
	if Verified(rosterSigned(t, next(2, linked), []rosterLock{f.laptop}, nil), held, &pinned) != nil {
		t.Error("a held roster goes below the floor")
	}

	top := rosterSigned(t, &pb.Roster{Version: math.MaxUint64, LockKeys: Genesis(f.start)}, []rosterLock{f.phone}, nil)
	accept("past the last version", rosterSigned(t, next(0, RosterDigest(top.Roster)), []rosterLock{f.phone}, nil), top, false)
	high := rosterSigned(t, &pb.Roster{Version: math.MaxUint64 - 1, LockKeys: Genesis(f.start)}, []rosterLock{f.phone}, nil)
	accept("the last version", rosterSigned(t, next(math.MaxUint64, RosterDigest(high.Roster)), []rosterLock{f.phone}, nil), high, true)

	// Trust follows the held roster's keys, not the pins.
	handed := next(2, linked)
	handed.LockKeys = rosterKeys(f.stranger)
	moved := rosterSigned(t, handed, []rosterLock{f.phone, f.laptop}, nil)
	accept("handing the lock to a new key", moved, held, true)
	after := rosterSigned(t, &pb.Roster{Version: 3, LockKeys: rosterKeys(f.stranger), Previous: RosterDigest(moved.Roster)}, []rosterLock{f.stranger}, nil)
	accept("the new key after", after, moved, true)
	old := rosterSigned(t, &pb.Roster{Version: 3, LockKeys: rosterKeys(f.stranger), Previous: RosterDigest(moved.Roster)}, []rosterLock{f.phone}, nil)
	accept("a pinned key after", old, moved, false)

	// A rename changes a lock key's name only, so one key signs it.
	renamed := next(2, linked)
	renamed.LockKeys[0].Name = "my phone"
	accept("a renamed lock key", rosterSigned(t, renamed, []rosterLock{f.laptop}, nil), held, true)
	flagged := next(2, linked)
	flagged.LockKeys[0].Recovery = true
	accept("a lock key made recovery", rosterSigned(t, flagged, []rosterLock{f.laptop}, nil), held, false)
}

func TestRosterNetworkVersions(t *testing.T) {
	f := rosterSetUp(t)
	start := f.start
	nas := MachinePin{Name: "nas", Address: "10.66.0.5", PublicKey: "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k="}
	withNas := *start
	withNas.Machines = append(append([]MachinePin{}, start.Machines...), nas)
	next := networkFollowing(&withNas, start)
	held := rosterSigned(t, &pb.Roster{Version: 1, LockKeys: Genesis(start)}, []rosterLock{f.phone}, nil)
	changed := func(to *Deployment) *pb.Roster {
		return &pb.Roster{Version: 2, LockKeys: Genesis(start), Previous: RosterDigest(held.Roster), Network: NetworkDigest(EncodeNetwork(to))}
	}
	verified := func(signed *pb.SignedRoster) *pb.Roster { return Verified(signed, held, start) }

	if Verified(held, nil, start) == nil {
		t.Fatal("refuses the first roster")
	}
	if decoded, ok := DecodeNetwork(EncodeNetwork(next)); !ok || decoded.Previous != next.Previous {
		t.Fatal("the next version does not decode")
	}
	if verified(rosterSigned(t, changed(next), []rosterLock{f.phone}, EncodeNetwork(next))) != nil {
		t.Error("takes one device")
	}
	if verified(rosterSigned(t, changed(next), []rosterLock{f.phone, f.phone}, EncodeNetwork(next))) != nil {
		t.Error("takes one device twice")
	}
	approved := rosterSigned(t, changed(next), []rosterLock{f.phone, f.laptop}, EncodeNetwork(next))
	if got := verified(approved); got == nil || string(got.Network) != string(NetworkDigest(EncodeNetwork(next))) {
		t.Fatal("refuses two devices")
	}

	forged := *start
	forged.HubKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw="
	if verified(rosterSigned(t, changed(next), []rosterLock{f.phone, f.laptop}, nil)) != nil {
		t.Error("takes a version not carried")
	}
	if verified(rosterSigned(t, changed(next), []rosterLock{f.phone, f.laptop}, EncodeNetwork(networkFollowing(&forged, start)))) != nil {
		t.Error("takes a forged version")
	}
	unlinked := *next
	unlinked.Previous = ""
	if verified(rosterSigned(t, changed(&unlinked), []rosterLock{f.phone, f.laptop}, EncodeNetwork(&unlinked))) != nil {
		t.Error("takes a version that names none before it")
	}
	if verified(rosterSigned(t, changed(next), []rosterLock{f.stranger, f.laptop}, EncodeNetwork(next))) != nil {
		t.Error("takes a stranger's signature")
	}
	if verified(rosterSigned(t, &pb.Roster{Version: 2, LockKeys: Genesis(start), Previous: RosterDigest(held.Roster), Network: []byte{1}}, []rosterLock{f.phone, f.laptop}, EncodeNetwork(next))) != nil {
		t.Error("takes a digest the carried version does not have")
	}

	// Members are checked against the version the roster moves to.
	narrow := *next
	narrow.PoolLast = "10.66.0.10"
	member := changed(&narrow)
	member.Members = []*pb.Admitted{f.owner}
	if verified(rosterSigned(t, member, []rosterLock{f.phone, f.laptop}, EncodeNetwork(&narrow))) != nil {
		t.Error("takes a member outside the new pool")
	}

	relay := *start
	relay.EdgeName = "relay"
	later := networkFollowing(&relay, start)
	onTop := func(to *Deployment) *pb.SignedRoster {
		return rosterSigned(t, &pb.Roster{Version: 3, LockKeys: Genesis(start), Previous: RosterDigest(approved.Roster), Network: NetworkDigest(EncodeNetwork(to))}, []rosterLock{f.phone, f.laptop}, EncodeNetwork(to))
	}
	if Verified(onTop(later), approved, next) != nil {
		t.Error("takes a version that skips the one held")
	}
	onward := networkFollowing(&relay, next)
	if Verified(onTop(onward), approved, next) == nil {
		t.Error("refuses the version after the one held")
	}
	if Verified(rosterSigned(t, &pb.Roster{Version: 3, LockKeys: Genesis(start), Previous: RosterDigest(approved.Roster)}, []rosterLock{f.phone, f.laptop}, nil), approved, next) != nil {
		t.Error("takes a roster that drops the network back to none")
	}
	if Verified(rosterSigned(t, &pb.Roster{Version: 3, LockKeys: Genesis(start), Previous: RosterDigest(approved.Roster), Network: approved.GetNetwork()}, []rosterLock{f.phone}, EncodeNetwork(next)), nil, next) != nil {
		t.Error("a device with no roster takes a network change by one key")
	}
}

func TestRosterFreshDeviceWalksTheChain(t *testing.T) {
	f := rosterSetUp(t)
	bare := f.start
	first := rosterSigned(t, &pb.Roster{Version: 2, LockKeys: Genesis(bare), Members: []*pb.Admitted{f.owner}}, []rosterLock{f.phone}, nil)
	start := *bare
	start.MinRosterVersion = 2
	start.RosterDigest = hex.EncodeToString(RosterDigest(first.Roster))
	keys := append(Genesis(bare), proto.Clone(f.recovery.key).(*pb.LockKey))
	recovering := rosterSigned(t, &pb.Roster{Version: 3, LockKeys: keys, Members: []*pb.Admitted{f.owner}, Previous: RosterDigest(first.Roster)}, []rosterLock{f.phone, f.laptop}, nil)
	own := networkBase64(32, func(at int) int { return at*31 + 1 })
	admitting := rosterSigned(t, &pb.Roster{
		Version:  4,
		LockKeys: keys,
		Members:  []*pb.Admitted{f.owner, {Name: "guest", PublicKey: own, Address: "10.66.0.30"}},
		Previous: RosterDigest(recovering.Roster),
	}, []rosterLock{f.phone}, nil)

	if Verified(admitting, nil, &start) != nil {
		t.Fatal("takes the roster that admits it heard alone")
	}
	for at, step := range []struct {
		signed, current *pb.SignedRoster
	}{{first, nil}, {recovering, first}, {admitting, recovering}} {
		if Verified(step.signed, step.current, &start) == nil {
			t.Fatalf("refuses step %d of the chain", at)
		}
	}
	if Verified(recovering, nil, &start) != nil {
		t.Fatal("takes a roster other than the pinned one")
	}
}

func TestRosterKeysChangeAndLabels(t *testing.T) {
	f := rosterSetUp(t)
	named := proto.Clone(f.phone.key).(*pb.LockKey)
	named.Name = "renamed"
	flagged := proto.Clone(f.phone.key).(*pb.LockKey)
	flagged.Recovery = true
	for _, c := range []struct {
		name          string
		before, after []*pb.LockKey
		want          bool
	}{
		{"the same", rosterKeys(f.phone, f.laptop), rosterKeys(f.laptop, f.phone), false},
		{"renamed", rosterKeys(f.phone), []*pb.LockKey{named}, false},
		{"one twice", rosterKeys(f.phone), rosterKeys(f.phone, f.phone), false},
		{"made recovery", rosterKeys(f.phone), []*pb.LockKey{flagged}, true},
		{"added", rosterKeys(f.phone), rosterKeys(f.phone, f.laptop), true},
		{"swapped", rosterKeys(f.phone), rosterKeys(f.laptop), true},
	} {
		if got := LockKeysChange(c.before, c.after); got != c.want {
			t.Errorf("%s: %v", c.name, got)
		}
	}
	key := f.phone.key
	if want := sha256.Sum256(append(append([]byte{}, key.Ed25519...), key.MlDsa...)); string(Fingerprint(key)) != string(want[:]) {
		t.Error("fingerprint")
	}
	// As keys_test.dart.
	for name, want := range map[string]string{
		"My Laptop": "my-laptop", "--Phone 9a--": "phone-9a", "🏝": "", "Laptop": "laptop", "": "", "---": "",
		"tab\there": "", "café": "", strings.Repeat("a", 70): strings.Repeat("a", 63),
		strings.Repeat("a", 62) + " b": strings.Repeat("a", 62) + "-",
	} {
		got, ok := Label(name)
		if ok != (want != "") || got != want {
			t.Errorf("%q: %q %v", name, got, ok)
		}
	}
}
