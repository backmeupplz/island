package follow

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"math"
	"strconv"
	"strings"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// The roster checks of lib/lock/model/roster_check.dart.

// Fingerprint is the SHA-256 of a lock key's Ed25519 key and its ML-DSA key.
func Fingerprint(key *pb.LockKey) []byte {
	sum := sha256.Sum256(append(append([]byte{}, key.GetEd25519()...), key.GetMlDsa()...))
	return sum[:]
}

// Genesis is the lock keys a deployment pins before its first roster. A pin
// that is not base64 becomes an empty key, where Dart throws.
func Genesis(at *Deployment) []*pb.LockKey {
	var keys []*pb.LockKey
	for _, pin := range at.LockKeys {
		ed, _ := dartBase64(pin.Ed25519)
		ml, _ := dartBase64(pin.MlDsa)
		keys = append(keys, &pb.LockKey{Name: pin.Name, Ed25519: ed, MlDsa: ml, Recovery: pin.Recovery})
	}
	return keys
}

// RosterSignedBytes is what lock keys sign: "island/v1 roster", a zero byte
// and the serialised roster.
func RosterSignedBytes(roster []byte) []byte {
	return append([]byte("island/v1 roster\x00"), roster...)
}

func RosterDigest(roster []byte) []byte {
	sum := sha256.Sum256(roster)
	return sum[:]
}

func trustedKeys(current *pb.SignedRoster, at *Deployment) []*pb.LockKey {
	if current == nil {
		return Genesis(at)
	}
	var held pb.Roster
	if proto.Unmarshal(current.GetRoster(), &held) != nil {
		return Genesis(at)
	}
	return held.LockKeys
}

// Verified is the roster signed carries when the trusted lock keys signed it
// over the one held (current, nil before the first) and it may be taken: a
// change to the lock keys or the network descriptor needs two trusted keys or
// a recovery key. A roster that moves the descriptor carries the new one in
// signed.Network.
func Verified(signed, current *pb.SignedRoster, at *Deployment) *pb.Roster {
	candidate, valid, next := rosterChecked(signed, current, at)
	if candidate == nil {
		return nil
	}
	recovered := false
	for _, key := range valid {
		recovered = recovered || key.GetRecovery()
	}
	enough := (!LockKeysChange(trustedKeys(current, at), candidate.LockKeys) && next == nil) ||
		len(valid) >= 2 || recovered
	if !enough {
		return nil
	}
	return candidate
}

func rosterChecked(signed, current *pb.SignedRoster, at *Deployment) (*pb.Roster, []*pb.LockKey, *Deployment) {
	var candidate pb.Roster
	if proto.Unmarshal(signed.GetRoster(), &candidate) != nil {
		return nil, nil, nil
	}
	var held *pb.Roster
	if current != nil {
		held = &pb.Roster{}
		if proto.Unmarshal(current.GetRoster(), held) != nil {
			return nil, nil, nil
		}
	}
	before := held.GetNetwork()
	moves := !bytes.Equal(candidate.Network, before)
	var next *Deployment
	if moves && len(candidate.Network) > 0 {
		next, _ = DecodeNetwork(signed.GetNetwork())
	}
	if moves && (next == nil || next.Previous == "" || !bytes.Equal(NetworkDigest(signed.GetNetwork()), candidate.Network)) {
		return nil, nil, nil
	}
	trusted := trustedKeys(current, at)
	// Versions are unsigned; the floor is Dart's signed int, so a negative
	// one admits every version.
	var inOrder bool
	if held == nil {
		inOrder = candidate.Version >= 1
	} else {
		inOrder = held.Version != math.MaxUint64 && candidate.Version == held.Version+1
	}
	floor := at.MinRosterVersion < 0 || candidate.Version >= uint64(at.MinRosterVersion)
	shape := at
	if next != nil {
		shape = next
	}
	if len(signed.GetCountersignatures()) >= len(trusted) || !inOrder || !floor || !WellFormed(&candidate, shape) {
		return nil, nil, nil
	}
	message := RosterSignedBytes(signed.GetRoster())
	check := func(fingerprint, ed, ml []byte) *pb.LockKey {
		for _, key := range trusted {
			if bytes.Equal(Fingerprint(key), fingerprint) {
				if LockVerify(key.GetEd25519(), key.GetMlDsa(), message, ed, ml) {
					return key
				}
				return nil
			}
		}
		return nil
	}
	first := check(signed.GetSigner(), signed.GetEd25519Signature(), signed.GetMlDsaSignature())
	if first == nil {
		return nil, nil, nil
	}
	valid := []*pb.LockKey{first}
	seen := map[string]bool{string(Fingerprint(first)): true}
	for _, extra := range signed.GetCountersignatures() {
		key := check(extra.GetSigner(), extra.GetEd25519Signature(), extra.GetMlDsaSignature())
		if key != nil && !seen[string(Fingerprint(key))] {
			seen[string(Fingerprint(key))] = true
			valid = append(valid, key)
		}
	}
	pinned := current != nil || at.RosterDigest == "" ||
		hex.EncodeToString(RosterDigest(signed.GetRoster())) == strings.ToLower(at.RosterDigest)
	if !pinned {
		return nil, nil, nil
	}
	recovered := false
	for _, key := range valid {
		recovered = recovered || key.GetRecovery()
	}
	chained := current == nil || bytes.Equal(candidate.Previous, RosterDigest(current.GetRoster())) || recovered
	linked := next == nil || len(before) == 0 || next.Previous == hex.EncodeToString(before) || recovered
	if !chained || !linked {
		return nil, nil, nil
	}
	return &candidate, valid, next
}

// LockKeysChange compares the keys as sets of fingerprint and recovery flag.
func LockKeysChange(before, after []*pb.LockKey) bool {
	described := func(keys []*pb.LockKey) map[string]bool {
		set := map[string]bool{}
		for _, key := range keys {
			set[hex.EncodeToString(Fingerprint(key))+"/"+strconv.FormatBool(key.GetRecovery())] = true
		}
		return set
	}
	was, now := described(before), described(after)
	if len(was) != len(now) {
		return true
	}
	for each := range now {
		if !was[each] {
			return true
		}
	}
	return false
}

// Label is the DNS label the hub answers to for a member's name; false for
// a name with no letters or digits, or anything outside printable ASCII.
func Label(name string) (string, bool) {
	for _, b := range []byte(name) {
		if b < 0x20 || b > 0x7e {
			return "", false
		}
	}
	mapped := []byte(strings.ToLower(name))
	for at, b := range mapped {
		if (b < 'a' || b > 'z') && (b < '0' || b > '9') {
			mapped[at] = '-'
		}
	}
	slug := strings.Join(strings.FieldsFunc(string(mapped), func(r rune) bool { return r == '-' }), "-")
	if len(slug) > 63 {
		slug = slug[:63]
	}
	return slug, slug != ""
}

func WellFormed(roster *pb.Roster, at *Deployment) bool {
	hasLock := false
	for _, key := range roster.GetLockKeys() {
		hasLock = hasLock || !key.GetRecovery()
		if len(key.GetEd25519()) != 32 || len(key.GetMlDsa()) != 1952 {
			return false
		}
	}
	if !hasLock {
		return false
	}
	labels, keys, addresses := map[string]bool{}, map[string]bool{}, map[string]bool{}
	for _, member := range roster.GetMembers() {
		label, ok := Label(member.GetName())
		if !at.Admissible(member) || !ok || labels[label] || keys[member.GetPublicKey()] || addresses[member.GetAddress()] {
			return false
		}
		labels[label], keys[member.GetPublicKey()], addresses[member.GetAddress()] = true, true, true
	}
	return true
}
