package follow

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"reflect"
	"strings"
	"testing"
)

// The shared vector of mobile/test/network_test.dart; its length and digest
// are what Dart and the coordinator encode it to.

func networkSequence(size int, step func(int) int) []byte {
	out := make([]byte, size)
	for at := range out {
		out[at] = byte(step(at) % 256)
	}
	return out
}

func networkBase64(size int, step func(int) int) string {
	return base64.StdEncoding.EncodeToString(networkSequence(size, step))
}

func networkVector() *Deployment {
	return &Deployment{
		Host:            "203.0.113.10",
		Port:            7443,
		Certificate:     DerPem(networkSequence(100, func(at int) int { return at * 7 })),
		HubKey:          "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=",
		HubAddress:      "10.66.0.1",
		EdgeKey:         "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=",
		EdgeAddress:     "10.66.0.3",
		EdgeName:        "edge",
		EdgePort:        51820,
		Prefix:          24,
		CoordinatorPort: 7400,
		EdgeKem:         networkBase64(1184, func(at int) int { return at }),
		HubSigning: HubSigning{
			Ed25519: networkBase64(32, func(at int) int { return at + 1 }),
			MlDsa:   networkBase64(1952, func(at int) int { return at * 3 }),
		},
		PoolFirst: "10.66.0.10",
		PoolLast:  "10.66.0.200",
		Machines: []MachinePin{
			{Name: "server", Address: "10.66.0.2", PublicKey: "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="},
		},
		LockKeys: []LockPin{
			{Name: "phone", Ed25519: networkBase64(32, func(at int) int { return at * 5 }), MlDsa: networkBase64(1952, func(at int) int { return at * 11 })},
			{Name: "recovery", Ed25519: networkBase64(32, func(at int) int { return at * 13 }), MlDsa: networkBase64(1952, func(at int) int { return at * 17 }), Recovery: true},
		},
		MinRosterVersion: 3,
		DeliverPort:      740, // Dart's default
		RosterDigest:     hex.EncodeToString(networkSequence(32, func(at int) int { return at })),
	}
}

// networkFollowing is Dart's following(): the version that replaces before.
func networkFollowing(d, before *Deployment) *Deployment {
	next := *d
	next.Previous = hex.EncodeToString(NetworkDigest(EncodeNetwork(before)))
	return &next
}

func TestNetworkVectorEncodesAsTheCoordinator(t *testing.T) {
	encoded := EncodeNetwork(networkVector())
	if len(encoded) != 7568 {
		t.Fatalf("length %d", len(encoded))
	}
	if got := DigestText(encoded); got != "hxutZjEsgUsnQwTZjcWltcruE3zIaDQDqFg6wBzw1qU" {
		t.Fatalf("digest %s", got)
	}
	if got := hex.EncodeToString(RequestToken("00112233445566778899aabbccddeeff0011223344556677")); got != "41cce86e7ddfda8770fcdc7553927b3172036b7b8a85fba9142873a8ae98e1b4" {
		t.Fatalf("request token %s", got)
	}
}

func TestNetworkDecodesOnlyCanonicalBytes(t *testing.T) {
	at := networkVector()
	encoded := EncodeNetwork(at)
	decoded, ok := DecodeNetwork(encoded)
	if !ok || !reflect.DeepEqual(decoded, at) {
		t.Fatalf("decoded %+v", decoded)
	}
	wrongKem := *at
	wrongKem.EdgeKem = "AAAA"
	shortPrevious := *at
	shortPrevious.Previous = "abcd"
	noVersion := EncodeNetwork(&Deployment{EdgeKem: at.EdgeKem, HubSigning: at.HubSigning})[2:]
	for name, data := range map[string][]byte{
		"unknown field": append(bytes.Clone(encoded), 0xb8, 0x01, 0x01),
		"version 2":     append([]byte{0x08, 0x02}, encoded[2:]...),
		"short kem":     EncodeNetwork(&wrongKem),
		"short digest":  EncodeNetwork(&shortPrevious),
		"no version":    noVersion,
		"not protobuf":  {0xff},
		"empty":         nil,
		// field 2 written twice: decodes, but re-encodes differently.
		"repeated host": append(append([]byte{}, encoded[:2]...), append([]byte{0x12, 0x01, 'x'}, encoded[2:]...)...),
	} {
		if _, ok := DecodeNetwork(data); ok {
			t.Errorf("decodes %s", name)
		}
	}
	bare := &Deployment{EdgeKem: at.EdgeKem, HubSigning: at.HubSigning}
	if decoded, ok := DecodeNetwork(EncodeNetwork(bare)); !ok || !reflect.DeepEqual(decoded, bare) {
		t.Fatalf("bare %+v", decoded)
	}
	// Dart's Int64.toInt keeps a floor past 2^63 as a negative int.
	high := *at
	high.MinRosterVersion = -1
	if decoded, ok := DecodeNetwork(EncodeNetwork(&high)); !ok || decoded.MinRosterVersion != -1 {
		t.Fatal("a floor past 2^63 does not round-trip")
	}
}

func TestNetworkAnyChangeMovesTheDigest(t *testing.T) {
	at := networkVector()
	changes := []func(*Deployment){
		func(d *Deployment) { d.Host = "203.0.113.11" },
		func(d *Deployment) { d.Port = 7444 },
		func(d *Deployment) { d.Certificate = "" },
		func(d *Deployment) { d.HubKey = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=" },
		func(d *Deployment) { d.HubAddress = "10.66.0.4" },
		func(d *Deployment) { d.EdgeKey = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=" },
		func(d *Deployment) { d.EdgeAddress = "10.66.0.5" },
		func(d *Deployment) { d.EdgeName = "rented" },
		func(d *Deployment) { d.EdgePort = 51821 },
		func(d *Deployment) { d.Prefix = 16 },
		func(d *Deployment) { d.CoordinatorPort = 7402 },
		func(d *Deployment) { d.EdgeKem = networkBase64(1184, func(at int) int { return at + 1 }) },
		func(d *Deployment) { d.HubSigning.Ed25519 = networkBase64(32, func(at int) int { return at }) },
		func(d *Deployment) { d.HubSigning.MlDsa = networkBase64(1952, func(at int) int { return at }) },
		func(d *Deployment) { d.PoolFirst = "10.66.0.11" },
		func(d *Deployment) { d.PoolLast = "10.66.0.201" },
		func(d *Deployment) { d.Machines = nil },
		func(d *Deployment) { d.LockKeys = d.LockKeys[:1] },
		func(d *Deployment) { d.MinRosterVersion = 4 },
		func(d *Deployment) { d.DeliverPort = 741 },
		func(d *Deployment) { d.RosterDigest = "" },
	}
	digests := map[string]bool{DigestText(EncodeNetwork(at)): true}
	for _, change := range changes {
		changed := *at
		change(&changed)
		digests[DigestText(EncodeNetwork(&changed))] = true
	}
	if len(digests) != len(changes)+1 {
		t.Fatalf("%d distinct digests", len(digests))
	}
}

func TestNetworkPemAndHex(t *testing.T) {
	der := networkSequence(100, func(at int) int { return at * 7 })
	pem := DerPem(der)
	if lines := strings.Split(pem, "\n"); len(lines) != 6 || len(lines[1]) != 64 || lines[0] != "-----BEGIN CERTIFICATE-----" {
		t.Fatalf("pem %q", pem)
	}
	if back, ok := pemDer("  " + strings.ReplaceAll(pem, "\n", "\r\n")); !ok || !bytes.Equal(back, der) {
		t.Fatal("der does not read its pem back")
	}
	if DerPem(nil) != "" {
		t.Fatal("pem for no certificate")
	}
	if der, ok := pemDer(""); !ok || len(der) != 0 {
		t.Fatal("der for no certificate")
	}
	if _, ok := pemDer("-----BEGIN-----\nAB==\n"); ok {
		t.Fatal("der reads bad base64")
	}
	// As Dart's int.parse(radix: 16) over pairs: case and a sign are read,
	// an odd last digit dropped, anything else refused.
	for text, want := range map[string]string{"ABcd": "abcd", "abc": "ab", "+f-1": "0fff", "": "", "zz": "!", "0x": "!"} {
		got, ok := hexBytes(text)
		shown := hex.EncodeToString(got)
		if !ok {
			shown = "!"
		}
		if shown != want {
			t.Errorf("%q: %s", text, shown)
		}
	}
}
