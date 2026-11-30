package follow

import (
	"encoding/base64"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf16"

	"island/follow/pb"
)

// LockPin is a lock key the network descriptor pins (lib/island/model/deployment.dart).
type LockPin struct {
	Name     string
	Ed25519  string
	MlDsa    string
	Recovery bool
}

// HubSigning holds the hub's directory keys, base64.
type HubSigning struct {
	Ed25519 string
	MlDsa   string
}

// MachinePin is a fixed machine the descriptor declares.
type MachinePin struct {
	Address   string
	PublicKey string
	Name      string
}

// Deployment is the decoded network descriptor, field for field as in Dart.
type Deployment struct {
	Host             string
	Port             int
	Certificate      string
	HubKey           string
	HubAddress       string
	EdgeKey          string
	EdgeAddress      string
	EdgeName         string
	EdgePort         int
	Prefix           int
	CoordinatorPort  int
	EdgeKem          string
	HubSigning       HubSigning
	PoolFirst        string
	PoolLast         string
	Machines         []MachinePin
	LockKeys         []LockPin
	MinRosterVersion int64
	DeliverPort      int
	RosterDigest     string
	Previous         string
}

func (d *Deployment) Lockdown() bool { return len(d.LockKeys) > 0 }

func (d *Deployment) Subnet() string {
	octets := strings.Split(d.HubAddress, ".")
	if len(octets) > 3 {
		octets = octets[:3]
	}
	return strings.Join(octets, ".") + ".0/" + strconv.Itoa(d.Prefix)
}

func (d *Deployment) InSubnet(address string) bool {
	octets := strings.Split(address, ".")
	hub := strings.Split(d.HubAddress, ".")
	if len(octets) != 4 || d.Prefix != 24 || len(hub) < 3 {
		return false
	}
	for _, part := range octets {
		number, err := strconv.Atoi(part)
		if err != nil || number < 0 || number > 255 || strconv.Itoa(number) != part {
			return false
		}
	}
	return strings.Join(octets[:3], ".") == strings.Join(hub[:3], ".")
}

func lastOctet(address string) (int, bool) {
	parts := strings.Split(address, ".")
	return tryParseInt(parts[len(parts)-1])
}

func (d *Deployment) InPool(address string) bool {
	last, ok := lastOctet(address)
	first, okFirst := lastOctet(d.PoolFirst)
	final, okFinal := lastOctet(d.PoolLast)
	return ok && okFirst && okFinal && last >= first && last <= final
}

var lineBreak = regexp.MustCompile(`[\r\n]`)

func (d *Deployment) Admissible(member *pb.Admitted) bool {
	if !WireGuardKey(member.GetPublicKey()) || member.GetPublicKey() == d.HubKey || member.GetPublicKey() == d.EdgeKey {
		return false
	}
	for _, machine := range d.Machines {
		if machine.PublicKey == member.GetPublicKey() || machine.Address == member.GetAddress() {
			return false
		}
	}
	name := member.GetName()
	return d.InSubnet(member.GetAddress()) &&
		d.InPool(member.GetAddress()) &&
		member.GetAddress() != d.HubAddress &&
		member.GetAddress() != d.EdgeAddress &&
		strings.TrimSpace(name) != "" &&
		len(utf16.Encode([]rune(name))) <= 64 &&
		!lineBreak.MatchString(name)
}

var keySpace = regexp.MustCompile(`[\s,]`)

// WireGuardKey reports whether text is a canonical base64 32-byte key.
func WireGuardKey(text string) bool {
	if keySpace.MatchString(text) {
		return false
	}
	bytes, err := base64.StdEncoding.DecodeString(text)
	return err == nil && len(bytes) == 32 && base64.StdEncoding.EncodeToString(bytes) == text
}

// Admitting finds the roster's member with this public key.
func Admitting(roster *pb.Roster, publicKey string) *pb.Admitted {
	if roster == nil {
		return nil
	}
	for _, member := range roster.GetMembers() {
		if member.GetPublicKey() == publicKey {
			return member
		}
	}
	return nil
}
