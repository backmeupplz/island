package follow

import (
	"bytes"
	"crypto/ecdh"
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/mldsa"
	"crypto/mlkem"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"strconv"
	"strings"
	"unicode/utf16"
)

// The derivations and the sealed stream of lib/island/model/keys.dart.

var errDecode = errors.New("not base64")

// dartBase64 decodes as Dart's base64Decode: either alphabet, padding
// required (also as %3D), no stray line breaks, no stray trailing bits.
func dartBase64(text string) ([]byte, error) {
	if strings.ContainsAny(text, "\r\n") {
		return nil, errDecode
	}
	text = strings.NewReplacer("-", "+", "_", "/", "%3D", "=", "%3d", "=").Replace(text)
	decoded, err := base64.StdEncoding.Strict().DecodeString(text)
	if err != nil {
		return nil, errDecode
	}
	return decoded, nil
}

func hmacSHA256(key []byte, parts ...[]byte) []byte {
	mac := hmac.New(sha256.New, key)
	for _, part := range parts {
		mac.Write(part)
	}
	return mac.Sum(nil)
}

func expandBytes(secret, salt, info []byte) []byte {
	return hmacSHA256(hmacSHA256(salt, secret), info, []byte{1})
}

func derive(secret, salt []byte, info string) string {
	return base64.StdEncoding.EncodeToString(expandBytes(secret, salt, []byte(info)))
}

func EnrolledEdge(secret []byte) string {
	return derive(secret, nil, "island/v1 enrol edge")
}

// PairedFor orders the two keys by UTF-16 code units, as Dart's compareTo.
func PairedFor(secret []byte, one, other string) string {
	first, second := other, one
	if utf16Less(one, other) {
		first, second = one, other
	}
	return derive(secret, nil, "island/v1 pair "+first+" "+second)
}

func utf16Less(left, right string) bool {
	l, r := utf16.Encode([]rune(left)), utf16.Encode([]rune(right))
	for at := 0; at < len(l) && at < len(r); at++ {
		if l[at] != r[at] {
			return l[at] < r[at]
		}
	}
	return len(l) < len(r)
}

func RotatedFrom(secret []byte, base string) (string, error) {
	salt, err := dartBase64(base)
	if err != nil {
		return "", err
	}
	return derive(secret, salt, "island/v1 rotate edge"), nil
}

func IdentityProofKey(shared []byte, own, peer string) (string, error) {
	if allZero(shared) { // an empty secret too, as Dart's every()
		return "", errors.New("not a pair of WireGuard keys")
	}
	ours, err := dartBase64(own)
	if err != nil {
		return "", err
	}
	theirs, err := dartBase64(peer)
	if err != nil {
		return "", err
	}
	if bytes.Compare(theirs, ours) < 0 {
		ours, theirs = theirs, ours
	}
	info := append(append([]byte{}, ours...), theirs...)
	return base64.StdEncoding.EncodeToString(expandBytes(shared, []byte("island/v1 pair proof"), info)), nil
}

func allZero(data []byte) bool {
	for _, b := range data {
		if b != 0 {
			return false
		}
	}
	return true
}

func sealKeys(secret []byte, label string) (enc, mac []byte) {
	return expandBytes(secret, nil, []byte(label+" enc")), expandBytes(secret, nil, []byte(label+" mac"))
}

func sealStream(key []byte, size int) []byte {
	out := make([]byte, 0, size+32)
	for counter := uint32(0); len(out) < size; counter++ {
		out = append(out, hmacSHA256(key, []byte{byte(counter >> 24), byte(counter >> 16), byte(counter >> 8), byte(counter)})...)
	}
	return out[:size]
}

func sealXor(left, right []byte) []byte {
	out := make([]byte, len(left))
	for at := range left {
		out[at] = left[at] ^ right[at]
	}
	return out
}

func Sealed(secret []byte, label string, plain []byte) []byte {
	enc, mac := sealKeys(secret, label)
	cipher := sealXor(plain, sealStream(enc, len(plain)))
	return append(cipher, hmacSHA256(mac, cipher)...)
}

// Opened reports false where Dart returns null; a valid empty plain is ok.
func Opened(secret []byte, label string, sealed []byte) ([]byte, bool) {
	if len(sealed) < 32 {
		return nil, false
	}
	enc, mac := sealKeys(secret, label)
	cipher, tag := sealed[:len(sealed)-32], sealed[len(sealed)-32:]
	if !hmac.Equal(hmacSHA256(mac, cipher), tag) {
		return nil, false
	}
	return sealXor(cipher, sealStream(enc, len(cipher))), true
}

func pairBytes(label string, parts ...[]byte) []byte {
	out := []byte(label)
	for _, part := range parts {
		out = append(append(out, 0), part...)
	}
	return out
}

func OfferBytes(from, to string, kemPublic []byte, issued int64) []byte {
	return pairBytes("island/v1 pair offer", []byte(from), []byte(to), kemPublic, []byte(strconv.FormatInt(issued, 10)))
}

func AnswerBytes(from, to string, kemPublic, ciphertext []byte) []byte {
	return pairBytes("island/v1 pair answer", []byte(from), []byte(to), kemPublic, ciphertext)
}

// PairMac is empty for a key that is not base64 of 32 bytes.
func PairMac(key string, message []byte) []byte {
	decoded, err := dartBase64(key)
	if err != nil || len(decoded) != 32 {
		return nil
	}
	return hmacSHA256(decoded, message)
}

// CallValue is "" for a base that is not base64, where Dart throws.
func CallValue(base, path string, unix int64) string {
	decoded, err := dartBase64(base)
	if err != nil {
		return ""
	}
	callKey := expandBytes(decoded, nil, []byte("island/v1 calls"))
	stamp := strconv.FormatInt(unix, 10)
	return stamp + "." + hex.EncodeToString(hmacSHA256(callKey, pairBytes("island/v1 call", []byte(path), []byte(stamp))))
}

func x25519Private(private string) (*ecdh.PrivateKey, error) {
	decoded, err := dartBase64(private)
	if err != nil {
		return nil, err
	}
	return ecdh.X25519().NewPrivateKey(decoded)
}

// PublicKey is the WireGuard public key of a base64 private key.
func PublicKey(private string) (string, error) {
	key, err := x25519Private(private)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(key.PublicKey().Bytes()), nil
}

// X25519 is the shared secret of a private and a peer's public key; an
// all-zero result is an error.
func X25519(private, peer string) ([]byte, error) {
	key, err := x25519Private(private)
	if err != nil {
		return nil, err
	}
	decoded, err := dartBase64(peer)
	if err != nil {
		return nil, err
	}
	public, err := ecdh.X25519().NewPublicKey(decoded)
	if err != nil {
		return nil, err
	}
	return key.ECDH(public)
}

// MlKemKeyPair makes an ML-KEM-768 key and its 1184-byte public encoding.
func MlKemKeyPair() (*mlkem.DecapsulationKey768, []byte, error) {
	key, err := mlkem.GenerateKey768()
	if err != nil {
		return nil, nil, err
	}
	return key, key.EncapsulationKey().Bytes(), nil
}

func Decapsulate(key *mlkem.DecapsulationKey768, ciphertext []byte) ([]byte, error) {
	return key.Decapsulate(ciphertext)
}

func Encapsulate(public []byte) (ciphertext, secret []byte, err error) {
	key, err := mlkem.NewEncapsulationKey768(public)
	if err != nil {
		return nil, nil, err
	}
	secret, ciphertext = key.Encapsulate()
	return ciphertext, secret, nil
}

// LockVerify requires both halves of a lock key's signature, as the Swift,
// Kotlin and OpenSSL verifiers: Ed25519 and pure ML-DSA-65, empty context.
func LockVerify(edPublic, mlDsaPublic, message, edSignature, mlDsaSignature []byte) bool {
	if len(edPublic) != ed25519.PublicKeySize || len(mlDsaPublic) != 1952 ||
		len(edSignature) != ed25519.SignatureSize || len(mlDsaSignature) != 3309 {
		return false
	}
	key, err := mldsa.NewPublicKey(mldsa.MLDSA65(), mlDsaPublic)
	return err == nil &&
		ed25519.Verify(ed25519.PublicKey(edPublic), message, edSignature) &&
		mldsa.Verify(key, message, mlDsaSignature, nil) == nil
}
