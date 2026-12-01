package follow

import (
	"encoding/json"
	"testing"
	"time"
)

// Ported from mobile/test/status_test.dart: Status.fromMessage stays in Dart,
// so this checks the map it reads.
func TestStatusCarriesEveryPeer(t *testing.T) {
	now := time.Now()
	plan := Plan{
		PrivateKey: "private",
		Address:    "10.66.0.22",
		Prefix:     24,
		DNS:        "10.66.0.1",
		Hub:        Side{PublicKey: "hub-key", AllowedIps: []string{"10.66.0.0/24"}, Endpoint: "203.0.113.4:51820"},
		Edge:       Side{PublicKey: "edge-key", AllowedIps: []string{"10.66.0.3/32"}, Endpoint: "192.0.2.7:51821"},
		Neighbours: []Fellow{{Name: "phone", Address: "10.66.0.21", PublicKey: "phone-key", Endpoint: "198.51.100.9:51820"}},
	}.Routed(map[string]int64{"hub-key": now.UnixMilli(), "phone-key": 1}, now)
	failure, pairing := "apply failed", "no answer from home"
	status := plan.Message(&failure, &pairing, Restart{})
	wantEqual(t, status["address"], "10.66.0.22")
	wantEqual(t, status["hub"], "203.0.113.4:51820")
	wantEqual(t, status["edge"], "192.0.2.7:51821")
	wantEqual(t, status["home"], true)
	wantEqual(t, status["hubHeard"], now.UnixMilli())
	wantEqual(t, status["failure"], "apply failed")
	wantEqual(t, status["pairing"], "no answer from home")
	wantEqual(t, status["hubName"], nil)
	fellows := status["fellows"].([]any)
	if len(fellows) != 1 {
		t.Fatalf("fellows %#v", fellows)
	}
	fellow := fellows[0].(map[string]any)
	wantEqual(t, fellow["endpoint"], "198.51.100.9:51820")
	wantEqual(t, fellow["heard"], int64(1))
	wantEqual(t, fellow["online"], false)
	text, err := json.Marshal(plan.Message(nil, nil, Restart{}))
	if err != nil {
		t.Fatal(err)
	}
	var decoded map[string]any
	_ = json.Unmarshal(text, &decoded)
	wantEqual(t, []any{decoded["failure"], decoded["services"], decoded["homeHeard"]}, []any{nil, []any{}, map[string]any{}})
}
