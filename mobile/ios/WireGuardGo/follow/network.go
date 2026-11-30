package follow

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"strconv"
	"strings"
	"unicode"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// The network descriptor of lib/island/model/network.dart.

const networkVersion = 1

// EncodeNetwork is Dart's Deployment.encoded. It is nil for a deployment
// whose keys or digests are not base64 or hex, where Dart throws; one that
// came from DecodeNetwork always encodes.
func EncodeNetwork(d *Deployment) []byte {
	certificate, okCertificate := pemDer(d.Certificate)
	edgeKem, errKem := dartBase64(d.EdgeKem)
	hubEd, errEd := dartBase64(d.HubSigning.Ed25519)
	hubMl, errMl := dartBase64(d.HubSigning.MlDsa)
	rosterDigest, okDigest := hexBytes(d.RosterDigest)
	previous, okPrevious := hexBytes(d.Previous)
	if !okCertificate || errKem != nil || errEd != nil || errMl != nil || !okDigest || !okPrevious {
		return nil
	}
	network := &pb.Network{
		Version:          networkVersion,
		Host:             d.Host,
		Port:             uint32(d.Port),
		Certificate:      certificate,
		HubKey:           d.HubKey,
		HubAddress:       d.HubAddress,
		EdgeKey:          d.EdgeKey,
		EdgeAddress:      d.EdgeAddress,
		EdgeName:         d.EdgeName,
		EdgePort:         uint32(d.EdgePort),
		Prefix:           uint32(d.Prefix),
		CoordinatorPort:  uint32(d.CoordinatorPort),
		EdgeKem:          edgeKem,
		HubEd25519:       hubEd,
		HubMlDsa:         hubMl,
		PoolFirst:        d.PoolFirst,
		PoolLast:         d.PoolLast,
		MinRosterVersion: uint64(d.MinRosterVersion),
		DeliverPort:      uint32(d.DeliverPort),
		RosterDigest:     rosterDigest,
		Previous:         previous,
	}
	for _, machine := range d.Machines {
		network.Machines = append(network.Machines, &pb.NetworkMachine{
			Name: machine.Name, Address: machine.Address, PublicKey: machine.PublicKey,
		})
	}
	for _, pin := range d.LockKeys {
		ed, errEd := dartBase64(pin.Ed25519)
		ml, errMl := dartBase64(pin.MlDsa)
		if errEd != nil || errMl != nil {
			return nil
		}
		network.LockKeys = append(network.LockKeys, &pb.LockKey{
			Ed25519: ed, MlDsa: ml, Name: pin.Name, Recovery: pin.Recovery,
		})
	}
	// Proto3 omits zero fields and Go writes known fields in number order,
	// which is what Dart's writer does with the unset (_set) fields.
	encoded, err := proto.MarshalOptions{Deterministic: true}.Marshal(network)
	if err != nil {
		return nil
	}
	return encoded
}

// DecodeNetwork takes only canonical bytes: they must be what the deployment
// they decode to encodes to, so unknown fields and odd encodings are refused.
func DecodeNetwork(data []byte) (*Deployment, bool) {
	var network pb.Network
	if proto.Unmarshal(data, &network) != nil || network.GetVersion() != networkVersion {
		return nil, false
	}
	d := &Deployment{
		Host:             network.Host,
		Port:             int(network.Port),
		Certificate:      DerPem(network.Certificate),
		HubKey:           network.HubKey,
		HubAddress:       network.HubAddress,
		EdgeKey:          network.EdgeKey,
		EdgeAddress:      network.EdgeAddress,
		EdgeName:         network.EdgeName,
		EdgePort:         int(network.EdgePort),
		Prefix:           int(network.Prefix),
		CoordinatorPort:  int(network.CoordinatorPort),
		EdgeKem:          base64.StdEncoding.EncodeToString(network.EdgeKem),
		HubSigning:       HubSigning{Ed25519: base64.StdEncoding.EncodeToString(network.HubEd25519), MlDsa: base64.StdEncoding.EncodeToString(network.HubMlDsa)},
		PoolFirst:        network.PoolFirst,
		PoolLast:         network.PoolLast,
		MinRosterVersion: int64(network.MinRosterVersion),
		DeliverPort:      int(network.DeliverPort),
		RosterDigest:     hex.EncodeToString(network.RosterDigest),
		Previous:         hex.EncodeToString(network.Previous),
	}
	for _, machine := range network.Machines {
		d.Machines = append(d.Machines, MachinePin{Address: machine.Address, PublicKey: machine.PublicKey, Name: machine.Name})
	}
	sized := len(network.EdgeKem) == 1184 && len(network.HubEd25519) == 32 && len(network.HubMlDsa) == 1952 &&
		(len(network.RosterDigest) == 0 || len(network.RosterDigest) == 32) &&
		(len(network.Previous) == 0 || len(network.Previous) == 32)
	for _, key := range network.LockKeys {
		sized = sized && len(key.Ed25519) == 32 && len(key.MlDsa) == 1952
		d.LockKeys = append(d.LockKeys, LockPin{
			Name:     key.Name,
			Ed25519:  base64.StdEncoding.EncodeToString(key.Ed25519),
			MlDsa:    base64.StdEncoding.EncodeToString(key.MlDsa),
			Recovery: key.Recovery,
		})
	}
	if !sized || !bytes.Equal(EncodeNetwork(d), data) {
		return nil, false
	}
	return d, true
}

// NetworkDigest is the SHA-256 of "island/v1 network", a zero byte and the
// descriptor.
func NetworkDigest(data []byte) []byte {
	sum := sha256.Sum256(append([]byte("island/v1 network\x00"), data...))
	return sum[:]
}

// DigestText is the digest as invitations carry it: base64url, unpadded.
func DigestText(data []byte) string {
	return base64.RawURLEncoding.EncodeToString(NetworkDigest(data))
}

func RequestToken(code string) []byte {
	sum := sha256.Sum256(append([]byte("island/v1 network request\x00"), code...))
	return sum[:]
}

// dartTrim is Dart's String.trim: Unicode white space and the BOM.
func dartTrim(text string) string {
	return strings.TrimFunc(text, func(r rune) bool { return unicode.IsSpace(r) || r == 0xfeff })
}

// pemDer is the body of a PEM certificate, false when it is not base64.
func pemDer(pem string) ([]byte, bool) {
	var body strings.Builder
	for _, line := range strings.Split(pem, "\n") {
		line = dartTrim(line)
		if !strings.HasPrefix(line, "-----") {
			body.WriteString(line)
		}
	}
	der, err := dartBase64(body.String())
	return der, err == nil
}

// PemDer is the DER of a PEM certificate; nil when it is not base64.
func PemDer(pem string) []byte {
	der, _ := pemDer(pem)
	return der
}

// DerPem wraps a DER certificate at 64 columns; empty for none.
func DerPem(der []byte) string {
	if len(der) == 0 {
		return ""
	}
	body := base64.StdEncoding.EncodeToString(der)
	var lines []string
	for at := 0; at < len(body); at += 64 {
		lines = append(lines, body[at:min(at+64, len(body))])
	}
	return "-----BEGIN CERTIFICATE-----\n" + strings.Join(lines, "\n") + "\n-----END CERTIFICATE-----\n"
}

// hexBytes reads pairs of hex digits as Dart's int.parse(radix: 16) does,
// dropping an odd last digit.
func hexBytes(text string) ([]byte, bool) {
	var out []byte
	for at := 0; at+1 < len(text); at += 2 {
		number, err := strconv.ParseInt(dartTrim(text[at:at+2]), 16, 64)
		if err != nil {
			return nil, false
		}
		out = append(out, byte(number))
	}
	return out, true
}
