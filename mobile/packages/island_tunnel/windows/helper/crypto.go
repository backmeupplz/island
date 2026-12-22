package main

import (
	"crypto/ecdh"
	"crypto/ed25519"
	"crypto/mldsa"
	"crypto/mlkem"
	"crypto/rand"
	"encoding/base64"
	"strings"
	"sync"
	"time"
)

const (
	kemLifetime = 2 * time.Minute
	seedsLength = 64
)

func privateKey(text string) (*ecdh.PrivateKey, error) {
	bytes, err := base64.StdEncoding.DecodeString(strings.TrimSpace(text))
	if err != nil {
		return nil, err
	}
	return ecdh.X25519().NewPrivateKey(bytes)
}

func encoded(bytes []byte) string { return base64.StdEncoding.EncodeToString(bytes) }

func madeKeyPair() (fields, error) {
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	return reply("keyPair", fields{"private": encoded(key.Bytes()), "public": encoded(key.PublicKey().Bytes())}), nil
}

func publicOf(private string) (fields, error) {
	key, err := privateKey(private)
	if err != nil {
		return nil, problem{tunnelProblem, "not a WireGuard key"}
	}
	return reply("publicKey", fields{"public": encoded(key.PublicKey().Bytes())}), nil
}

func agreed(private, peer string) (fields, error) {
	refused := problem{tunnelProblem, "not a pair of WireGuard keys"}
	own, err := privateKey(private)
	if err != nil {
		return nil, refused
	}
	bytes, err := base64.StdEncoding.DecodeString(strings.TrimSpace(peer))
	if err != nil {
		return nil, refused
	}
	theirs, err := ecdh.X25519().NewPublicKey(bytes)
	if err != nil {
		return nil, refused
	}
	shared, err := own.ECDH(theirs)
	if err != nil {
		return nil, refused
	}
	return reply("shared", fields{"shared": shared}), nil
}

type kemHandle struct {
	user   string
	handle uint64
}

type heldKem struct {
	key  *mlkem.DecapsulationKey768
	born time.Time
}

type kems struct {
	sync.Mutex
	held    map[kemHandle]heldKem
	counter uint64
}

func (all *kems) make(user string) (fields, error) {
	key, err := mlkem.GenerateKey768()
	if err != nil {
		return nil, problem{kemProblem, "an ML-KEM-768 key could not be made"}
	}
	all.Lock()
	defer all.Unlock()
	if all.held == nil {
		all.held = map[kemHandle]heldKem{}
	}
	for at, kept := range all.held {
		if time.Since(kept.born) >= kemLifetime {
			delete(all.held, at)
		}
	}
	all.counter++
	all.held[kemHandle{user, all.counter}] = heldKem{key, time.Now()}
	return reply("kemKeyPair", fields{"handle": all.counter, "public": key.EncapsulationKey().Bytes()}), nil
}

func sealedTo(public []byte) (fields, error) {
	key, err := mlkem.NewEncapsulationKey768(public)
	if err != nil {
		return nil, problem{kemProblem, "not a 1184-byte ML-KEM-768 encapsulation key"}
	}
	secret, ciphertext := key.Encapsulate()
	return reply("sealed", fields{"ciphertext": ciphertext, "secret": secret}), nil
}

func (all *kems) open(user string, handle uint64, ciphertext []byte) (fields, error) {
	at := kemHandle{user, handle}
	all.Lock()
	kept, found := all.held[at]
	delete(all.held, at)
	all.Unlock()
	refused := problem{kemProblem, "no such key, or a malformed ciphertext"}
	if !found || time.Since(kept.born) >= kemLifetime {
		return nil, refused
	}
	secret, err := kept.key.Decapsulate(ciphertext)
	if err != nil {
		return nil, refused
	}
	return reply("secret", fields{"secret": secret}), nil
}

type lockKey struct {
	ed25519 ed25519.PrivateKey
	mlDsa   *mldsa.PrivateKey
}

func lockFromSeeds(seeds []byte) (lockKey, error) {
	refused := problem{lockProblem, "the seeds do not make a lock key"}
	if len(seeds) != seedsLength {
		return lockKey{}, refused
	}
	post, err := mldsa.NewPrivateKey(mldsa.MLDSA65(), seeds[ed25519.SeedSize:])
	if err != nil {
		return lockKey{}, refused
	}
	return lockKey{ed25519.NewKeyFromSeed(seeds[:ed25519.SeedSize]), post}, nil
}

func (key lockKey) public() pair {
	return pair{key.ed25519.Public().(ed25519.PublicKey), key.mlDsa.PublicKey().Bytes()}
}

func (key lockKey) sign(message []byte) (fields, error) {
	post, err := key.mlDsa.Sign(rand.Reader, message, &mldsa.Options{})
	if err != nil {
		return nil, problem{lockProblem, "the lock key could not sign"}
	}
	return reply("signature", fields{"ed25519": ed25519.Sign(key.ed25519, message), "mlDsa": post}), nil
}

func verified(public pair, message []byte, signature pair) bool {
	if len(public.Ed25519) != ed25519.PublicKeySize || !ed25519.Verify(public.Ed25519, message, signature.Ed25519) {
		return false
	}
	key, err := mldsa.NewPublicKey(mldsa.MLDSA65(), public.MlDsa)
	return err == nil && mldsa.Verify(key, message, signature.MlDsa, nil) == nil
}
