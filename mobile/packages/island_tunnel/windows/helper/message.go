package main

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
)

const frameLimit = 8_388_608

const (
	tunnelProblem = "tunnel"
	kemProblem    = "kem"
	lockProblem   = "lock"
	noLock        = "nolock"
	cancelled     = "cancelled"
	badRequest    = "request"
)

var required = map[string][]string{
	"apply":               {"config"},
	"down":                {},
	"running":             {},
	"handshakes":          {},
	"keyPair":             {},
	"publicKey":           {"private"},
	"x25519":              {"private", "peer"},
	"kemKeyPair":          {},
	"kemEncapsulate":      {"public"},
	"kemDecapsulate":      {"handle", "ciphertext"},
	"lockPublic":          {},
	"lockCreate":          {},
	"lockSign":            {"message", "reason"},
	"lockVerify":          {"ed25519Public", "mlDsaPublic", "message", "ed25519Signature", "mlDsaSignature"},
	"lockPublicFromSeeds": {"seeds"},
	"lockSignWithSeeds":   {"seeds", "message"},
	"secretRead":          {"key"},
	"secretWrite":         {"key", "value"},
	"secretDelete":        {"key"},
	"wanted":              {},
	"setWanted":           {"on"},
	"state":               {},
	"log":                 {"category", "message"},
	"readLog":             {},
	"lastError":           {},
	"watch":               {},
}

type request struct {
	Call             string `json:"call"`
	Config           string `json:"config"`
	Edge             string `json:"edge"`
	Private          string `json:"private"`
	Peer             string `json:"peer"`
	Public           []byte `json:"public"`
	Handle           uint64 `json:"handle"`
	Ciphertext       []byte `json:"ciphertext"`
	Message          string `json:"message"`
	Reason           string `json:"reason"`
	Ed25519Public    []byte `json:"ed25519Public"`
	MlDsaPublic      []byte `json:"mlDsaPublic"`
	Ed25519Signature []byte `json:"ed25519Signature"`
	MlDsaSignature   []byte `json:"mlDsaSignature"`
	Seeds            []byte `json:"seeds"`
	Key              string `json:"key"`
	Value            string `json:"value"`
	On               bool   `json:"on"`
	Category         string `json:"category"`
	Error            bool   `json:"error"`

	signed []byte
}

type pair struct {
	Ed25519 []byte `json:"ed25519"`
	MlDsa   []byte `json:"mlDsa"`
}

type fields = map[string]any

type problem struct {
	code string
	text string
}

func (failure problem) Error() string { return failure.text }

func decodeRequest(body []byte) (request, error) {
	var given map[string]json.RawMessage
	if err := json.Unmarshal(body, &given); err != nil {
		return request{}, problem{badRequest, err.Error()}
	}
	var asked request
	if err := json.Unmarshal(body, &asked); err != nil {
		return request{}, problem{badRequest, err.Error()}
	}
	names, known := required[asked.Call]
	if !known {
		return request{}, problem{badRequest, "no such call: " + asked.Call}
	}
	for _, name := range names {
		if value, ok := given[name]; !ok || string(value) == "null" {
			return request{}, problem{badRequest, fmt.Sprintf("%s needs %q", asked.Call, name)}
		}
	}
	if asked.Call == "lockSign" || asked.Call == "lockVerify" || asked.Call == "lockSignWithSeeds" {
		signed, err := base64.StdEncoding.DecodeString(asked.Message)
		if err != nil {
			return request{}, problem{badRequest, err.Error()}
		}
		asked.signed = signed
	}
	return asked, nil
}

func reply(name string, given fields) fields {
	answer := fields{"reply": name}
	for key, value := range given {
		answer[key] = value
	}
	return answer
}

func failed(err error) fields {
	failure := problem{tunnelProblem, err.Error()}
	errors.As(err, &failure)
	return reply("error", fields{"code": failure.code, "message": failure.text})
}

func writeFrame(to io.Writer, message fields) error {
	body, err := json.Marshal(message)
	if err != nil {
		return err
	}
	return writeBytes(to, body)
}

func writeBytes(to io.Writer, body []byte) error {
	_, err := to.Write(append(binary.BigEndian.AppendUint32(nil, uint32(len(body))), body...))
	return err
}

func readFrame(from io.Reader) ([]byte, error) {
	var header [4]byte
	if _, err := io.ReadFull(from, header[:]); err != nil {
		return nil, err
	}
	size := binary.BigEndian.Uint32(header[:])
	if size > frameLimit {
		return nil, fmt.Errorf("a frame of %d bytes is too long", size)
	}
	body, err := io.ReadAll(io.LimitReader(from, int64(size)))
	if err == nil && len(body) < int(size) {
		err = io.ErrUnexpectedEOF
	}
	return body, err
}
