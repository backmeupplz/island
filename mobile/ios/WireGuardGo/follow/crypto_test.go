package follow

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"testing"
)

// The expected values come from mobile/test/keys_test.dart (matched there
// against the edge and the hub) and from running lib/island/model/keys.dart
// under the Dart VM; the lock signature from OpenSSL 4.1, as the backend
// signs.

func cryptoShared() []byte {
	shared := make([]byte, 32)
	for at := range shared {
		shared[at] = byte(at)
	}
	return shared
}

const (
	cryptoAlice = "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo="
	cryptoBob   = "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08="
	cryptoKey   = "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
)

func TestCryptoSealedMatchesTheEdge(t *testing.T) {
	shared := cryptoShared()
	plain := []byte("island sealed enrolment test, longer than one block of thirty-two bytes")
	sealed := Sealed(shared, "island/v1 enrol request", plain)
	if got := base64.StdEncoding.EncodeToString(sealed); got != "4zuRLDBCTVEVYxPSkDM9uxjxcGr5MHYLy6PbC+HfyuvXcrVP+c5a5wbixTm/+g7HMso1JrjCn7eSaR+np9zGAirZXP3bhmNhwnXUfo83wRpj9z/NJEK0mwe/yb1jvR+RNHVwhIYs3g==" {
		t.Fatalf("sealed %s", got)
	}
	if opened, ok := Opened(shared, "island/v1 enrol request", sealed); !ok || !bytes.Equal(opened, plain) {
		t.Fatal("does not open")
	}
	if _, ok := Opened(shared, "island/v1 enrol reply", sealed); ok {
		t.Fatal("opens under another label")
	}
	bumped := make([]byte, len(sealed))
	for at, b := range sealed {
		bumped[at] = b + 1
	}
	if _, ok := Opened(shared, "island/v1 enrol request", bumped); ok {
		t.Fatal("opens tampered bytes")
	}
	if _, ok := Opened(shared, "island/v1 enrol request", sealed[:31]); ok {
		t.Fatal("opens a short tag")
	}
}

func TestCryptoSealedLengthsMatchDart(t *testing.T) {
	for size, want := range map[int]string{
		0:   "bVCoTjgNEqxDCZ56m5dKf95xmOv3MFBIARuFw0WD1oc=",
		1:   "qZOsEmWyt3kkfe4ibt/zGPl0tbqlNWiOKg1EmX+Zo/Zu",
		31:  "qXy/VJwXQqxWmCEcDftLL7ew9IflvaJ99cccj+4ok9ungEaYAn3usjKSMaT/hhkbV0e7PC/AimabsG366ap7",
		32:  "qXy/VJwXQqxWmCEcDftLL7ew9IflvaJ99cccj+4ok5qtsq8HqiP7bjZJ0oylltyz7VwWs5AvZcMeeK4hFkaNfw==",
		33:  "qXy/VJwXQqxWmCEcDftLL7ew9IflvaJ99cccj+4ok5p5+VUJ0HIe7fpf+g/wv05m0t3LJAo/dOwnW+aklWtgSk0=",
		100: "qXy/VJwXQqxWmCEcDftLL7ew9IflvaJ99cccj+4ok5p5YHTu+Djkf3+FWAfYJcRN74faBZBnkYNXCFdksEKDJFK3mkkis6VFpTw2PVyHvGC95ZPkjhcTY/ozwSfyOqofwx/7Y0eKeb8J1uFPc3jUChMg7JSmLiIBEa2SHBpHyjwsMmvi",
	} {
		plain := make([]byte, size)
		for at := range plain {
			plain[at] = byte(at * 3)
		}
		sealed := Sealed(cryptoShared(), "island/v1 test", plain)
		if got := base64.StdEncoding.EncodeToString(sealed); got != want {
			t.Errorf("%d: sealed %s", size, got)
		}
		if opened, ok := Opened(cryptoShared(), "island/v1 test", sealed); !ok || !bytes.Equal(opened, plain) {
			t.Errorf("%d: does not open", size)
		}
	}
}

func TestCryptoDerivationsMatchDart(t *testing.T) {
	shared := cryptoShared()
	rotated, err := RotatedFrom(shared, cryptoAlice)
	for _, c := range []struct{ name, got, want string }{
		{"enrolled", EnrolledEdge(shared), "yzunvloL+S0NHVbrLVwPiLpIekMkx3bIT1RdYXNmjf0="},
		{"paired", PairedFor(shared, cryptoAlice, cryptoBob), "QNUE71tOAZri5EWKCO7LJ6MwPjg/AY8IUFqRJo9l/nw="},
		{"paired back", PairedFor(shared, cryptoBob, cryptoAlice), "QNUE71tOAZri5EWKCO7LJ6MwPjg/AY8IUFqRJo9l/nw="},
		{"paired same", PairedFor(shared, cryptoAlice, cryptoAlice), "M5h00Sc6dL18OelQz2bSjk1Ns/5PUIkO2g4W4yPIpfk="},
		// UTF-16 order puts the surrogate pair of U+1F600 before U+FF21.
		{"paired utf-16", PairedFor(shared, "\U0001F600", "Ａ"), "l6R1OmazEl9YuroKZ/QKxwrqaxtfp0PsjM7B7sa+hBE="},
		{"rotated", rotated, "6dEG9p0YDfAewMKgmw3u0/UQFy0B/uglpXQtEfxDQPU="},
	} {
		if c.got != c.want {
			t.Errorf("%s: %s", c.name, c.got)
		}
	}
	if err != nil {
		t.Fatal(err)
	}
	if _, err := RotatedFrom(shared, "AB=="); err == nil {
		t.Fatal("rotates from a base that is not base64")
	}
}

func TestCryptoIdentityProofKeyMatchesTheHub(t *testing.T) {
	shared, _ := base64.StdEncoding.DecodeString("Sl2dW6TOLeFyjjv0gDUPJeB+IclH0Z4zdvCbPB4WF0I=")
	one, err := IdentityProofKey(shared, cryptoAlice, cryptoBob)
	if err != nil || one != "a7p2cLseeF2yG2B2aXXOC1RbPtHpmQJhS5xUYq1nyO4=" {
		t.Fatalf("%s %v", one, err)
	}
	if other, _ := IdentityProofKey(shared, cryptoBob, cryptoAlice); other != one {
		t.Fatal("depends on the order")
	}
	if _, err := IdentityProofKey(make([]byte, 32), cryptoAlice, cryptoBob); err == nil {
		t.Fatal("takes an all-zero secret")
	}
	if _, err := IdentityProofKey(nil, cryptoAlice, cryptoBob); err == nil {
		t.Fatal("takes an empty secret")
	}
}

func TestCryptoPairProofMatchesTheHub(t *testing.T) {
	for _, c := range []struct {
		name string
		got  []byte
		want string
	}{
		{"offer mac", PairMac(cryptoKey, OfferBytes("from", "to", []byte("kem"), 1795700000)), "e2b693216970bb378344ba9c8fe9ad43574a4a2685a78e2b07d74f9637a43b64"},
		{"answer mac", PairMac(cryptoKey, AnswerBytes("from", "to", []byte("kem"), []byte("ct"))), "57e3f5a17aa33ad966650e0a1fe07350dd7e83e90f9da5b699cd43f435be0132"},
		{"offer bytes", OfferBytes("from", "to", []byte{1, 2, 0}, -5), "69736c616e642f76312070616972206f666665720066726f6d00746f00010200002d35"},
		{"answer bytes", AnswerBytes("", "", nil, []byte{9}), "69736c616e642f7631207061697220616e737765720000000009"},
		{"url-safe key", PairMac("-_8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", []byte{1}), "d3bbfe285917ee9c9ebd2a55430c394acc31272fb9a4e190d4320b0e49a461d6"},
		{"short key", PairMac(cryptoAlice[:8], []byte{1}), ""},
		{"bad key", PairMac("!!!!", []byte{1}), ""},
	} {
		if got := hex.EncodeToString(c.got); got != c.want {
			t.Errorf("%s: %s", c.name, got)
		}
	}
}

func TestCryptoCallValueMatchesTheEdge(t *testing.T) {
	for _, c := range []struct {
		base, path string
		unix       int64
		want       string
	}{
		{cryptoKey, "/island.v1.Island/Members", 1795700000, "1795700000.ff2549aae834b1959966cb3c6ac513bd9f1fc0eb563c4c549d24e6c733280805"},
		{cryptoBob, "/x", 0, "0.6a5eda7e2e42b25fc907bd3aa6d6c866f45cb501cff0495ea79fd9dc53314e0e"},
		{cryptoBob, "/island.v1.Island/Members", -1, "-1.b0ecbbb8e43f2e1464e491186ab34ea2b6547e8dc46ad366675c07f2ab620a8b"},
		{"", "", 1, "1.04201840c5c2613335ebcda744a77afa057edf50ce84d7d34a26fb4e52d980bc"},
		{"AAA", "/x", 1, ""},
	} {
		if got := CallValue(c.base, c.path, c.unix); got != c.want {
			t.Errorf("%q %q: %s", c.base, c.path, got)
		}
	}
}

func TestCryptoDartBase64(t *testing.T) {
	for text, want := range map[string]string{
		"AAA=": "0000", "AA==": "00", "AA%3d%3D": "00", "AA=%3D": "00", "AA%3D": "!", "-_8=": "fbff", "+/8=": "fbff", "": "",
		"AAA": "!", "AA=": "!", "AB==": "!", "AAAA AAAA": "!", "AAAA\nAAAA": "!", "AAAAAA==AAAA": "!",
	} {
		decoded, err := dartBase64(text)
		got := hex.EncodeToString(decoded)
		if err != nil {
			got = "!"
		}
		if got != want {
			t.Errorf("%q: %s", text, got)
		}
	}
}

func TestCryptoX25519AndKem(t *testing.T) {
	// RFC 7748 §6.1.
	alicePrivate := "dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo="
	bobPrivate := "XasIfmJKikt54X+Lg4AO5m87sSkmGLb9HC+LJ/+I4Os="
	public, err := PublicKey(alicePrivate)
	if err != nil || public != "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=" {
		t.Fatalf("public %s %v", public, err)
	}
	bobPublic, _ := PublicKey(bobPrivate)
	shared, err := X25519(alicePrivate, bobPublic)
	if err != nil || hex.EncodeToString(shared) != "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742" {
		t.Fatalf("shared %x %v", shared, err)
	}
	if _, err := X25519(alicePrivate, base64.StdEncoding.EncodeToString(make([]byte, 32))); err == nil {
		t.Fatal("agrees with a low-order point")
	}
	key, kemPublic, err := MlKemKeyPair()
	if err != nil || len(kemPublic) != 1184 {
		t.Fatal(err)
	}
	ciphertext, secret, err := Encapsulate(kemPublic)
	if err != nil || len(ciphertext) != 1088 || len(secret) != 32 {
		t.Fatal(err)
	}
	if opened, err := Decapsulate(key, ciphertext); err != nil || !bytes.Equal(opened, secret) {
		t.Fatal("decapsulates another secret")
	}
	if _, _, err := Encapsulate(kemPublic[:100]); err == nil {
		t.Fatal("encapsulates to a short key")
	}
}

func TestCryptoLockVerifyAcceptsOpenSSL(t *testing.T) {
	decode := func(text string) []byte {
		decoded, _ := base64.StdEncoding.DecodeString(text)
		return decoded
	}
	edPublic, mlPublic := decode(opensslEdPublic), decode(opensslMlPublic)
	edSignature, mlSignature := decode(opensslEdSignature), decode(opensslMlSignature)
	message := []byte("island/v1 roster\x00golden")
	if !LockVerify(edPublic, mlPublic, message, edSignature, mlSignature) {
		t.Fatal("refuses OpenSSL's signatures")
	}
	flipped := func(data []byte) []byte {
		out := bytes.Clone(data)
		out[10] ^= 1
		return out
	}
	for name, ok := range map[string]bool{
		"message":      LockVerify(edPublic, mlPublic, flipped(message), edSignature, mlSignature),
		"ed signature": LockVerify(edPublic, mlPublic, message, flipped(edSignature), mlSignature),
		"ml signature": LockVerify(edPublic, mlPublic, message, edSignature, flipped(mlSignature)),
		"ml key":       LockVerify(edPublic, flipped(mlPublic), message, edSignature, mlSignature),
		"short ml":     LockVerify(edPublic, mlPublic, message, edSignature, mlSignature[:3308]),
		"short ed":     LockVerify(edPublic[:31], mlPublic, message, edSignature, mlSignature),
		"nil":          LockVerify(nil, nil, message, nil, nil),
	} {
		if ok {
			t.Errorf("accepts a changed %s", name)
		}
	}
}

// A message signed once by OpenSSL 4.1 (Ed25519 and ML-DSA-65, as
// backend/server/cbits/pq.c signs).

const opensslEdPublic = "DUsGZ+bD66ALgBMtN5b3DXO++v1R2oJszRzix/dYtdA="

const opensslMlPublic = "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"

const opensslEdSignature = "03oTtkxv/a9ltX4iHbUliAY1pWacCvEYwClq7AHdNcUy83Piboapuz7BDY51HDmTdOWsd4x0BKAGG0QAAGVfBQ=="

const opensslMlSignature = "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"
