package follow

import (
	"reflect"
	"strings"
	"testing"
	"time"
)

// Ported from mobile/test/ladder_test.dart. The cases on FellowStatus.facts
// and Status.saved are UI and stay in Dart; their plan halves are here.

const (
	testPsk       = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="
	testServerKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw="
)

var testServer = MachinePin{Name: "server", Address: "10.66.0.2", PublicKey: testServerKey}

func ladderPlan() Plan {
	return Plan{
		PrivateKey: "private=",
		Address:    "10.66.0.22",
		Prefix:     24,
		DNS:        "10.66.0.1",
		Hub:        Side{PublicKey: "hub=", PresharedKey: testPsk, AllowedIps: []string{"10.66.0.0/24"}},
		Edge:       Side{PublicKey: "edge=", PresharedKey: testPsk, AllowedIps: []string{"10.66.0.3/32"}},
	}
}

func ladderSeen(candidates map[string][]string) *Located {
	return &Located{
		Endpoints:     map[string]string{testServerKey: "203.0.113.1:40000"},
		Candidates:    candidates,
		RosterVersion: 1,
		At:            time.Now(),
	}
}

func wantHas(t *testing.T, text, part string, want bool) {
	t.Helper()
	if strings.Contains(text, part) != want {
		t.Errorf("contains %q = %v, want %v in:\n%s", part, !want, want, text)
	}
}

func wantEqual(t *testing.T, got, want any) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %#v, want %#v", got, want)
	}
}

func TestLadderTriesSharedLanFirst(t *testing.T) {
	wantEqual(t, LadderOf(
		[]string{"192.168.1.40", "172.17.0.1"},
		"203.0.113.1:40000",
		[]string{"172.17.0.1:51841", "10.9.9.9:51841", "192.168.1.20:51841"},
	), &Ladder{
		Tries: []string{"192.168.1.20:51841", "203.0.113.1:40000", "10.9.9.9:51841"},
		Rest:  "203.0.113.1:40000",
	})
	wantEqual(t, LadderOf(nil, "", nil), (*Ladder)(nil))
}

func TestLadderSkipsEndpointSeenOnHomeNetwork(t *testing.T) {
	wantEqual(t, LadderOf(
		[]string{"192.168.1.40"},
		"192.168.1.1:51842",
		[]string{"192.168.1.47:51842", "203.0.113.9:51842"},
	), &Ladder{
		Tries: []string{"192.168.1.47:51842", "203.0.113.9:51842"},
		Rest:  "192.168.1.47:51842",
	})
	wantEqual(t, LadderOf([]string{"192.168.1.40"}, "192.168.1.1:51842", nil), (*Ladder)(nil))
	wantEqual(t, Observed("192.168.1.47:51842", []string{"192.168.1.47:51842"}), "192.168.1.47:51842")
	wantEqual(t, Observed("192.168.1.1:51842", []string{"192.168.1.47:51842"}), "")
	wantEqual(t, Observed("198.51.100.7:51842", nil), "198.51.100.7:51842")
	met := ladderPlan().Sited([]string{"10.0.0.5"}, time.Now()).Located(&Located{
		Endpoints:     map[string]string{testServerKey: "192.168.1.1:51842"},
		Candidates:    map[string][]string{testServerKey: {"192.168.1.47:51842"}},
		RosterVersion: 1,
		At:            time.Now(),
	}, []MachinePin{testServer}, map[string]string{testServerKey: testPsk}, "")
	if len(met.Neighbours) != 1 || met.Neighbours[0].Endpoint != "" {
		t.Fatalf("neighbours %#v", met.Neighbours)
	}
	if !met.Listed[testServerKey] {
		t.Error("server not listed")
	}
	routed := met.Routed(nil, time.Now())
	wantHas(t, routed.Config(), "192.168.1.1", false)
	wantHas(t, routed.Config(), "Endpoint = 192.168.1.47:51842", true)
}

func TestLadderLocalAddressOffNetworksIsUnreachable(t *testing.T) {
	now := time.Now()
	paired := ladderPlan().Sited([]string{"10.0.0.5"}, time.Now()).Located(
		ladderSeen(map[string][]string{testServerKey: {"192.168.1.20:41000"}}),
		[]MachinePin{testServer}, map[string]string{testServerKey: testPsk}, "",
	).Routed(nil, now)
	row := func(at Plan) map[string]any {
		fellows := at.Message("", "")["fellows"].([]any)
		if len(fellows) != 1 {
			t.Fatalf("fellows %#v", fellows)
		}
		return fellows[0].(map[string]any)
	}
	wantEqual(t, row(paired)["endpoint"], "203.0.113.1:40000")
	wantEqual(t, row(paired)["reachable"], true)
	local := paired.Routed(nil, now.Add(TrialTryFor))
	wantEqual(t, row(local)["endpoint"], "192.168.1.20:41000")
	wantEqual(t, row(local)["reachable"], false)
	wantEqual(t, row(local.Sited([]string{"192.168.1.40"}, time.Now()))["reachable"], true)
}

func TestLadderSkipsFamilyDeviceLacks(t *testing.T) {
	wantEqual(t, LadderOf(
		[]string{"10.0.0.5"},
		"203.0.113.1:51820",
		[]string{"192.168.1.20:51820", "[2001:db8::20]:51820"},
	), &Ladder{
		Tries: []string{"203.0.113.1:51820", "192.168.1.20:51820"},
		Rest:  "203.0.113.1:51820",
	})
	wantEqual(t, LadderOf(
		[]string{"10.0.0.5", "2001:db8:7::5"},
		"203.0.113.1:51820",
		[]string{"[2001:db8::20]:51820"},
	).Tries, []string{"203.0.113.1:51820", "[2001:db8::20]:51820"})
	wantEqual(t, Carries(Addresses([]string{"10.0.0.5"}), "[2001:db8::20]:1"), false)
	wantEqual(t, Carries(nil, "[2001:db8::20]:1"), true)
}

func TestLadderAcceptsLocalCandidatesOutsideIsland(t *testing.T) {
	wantEqual(t, Accepted("10.66.0.0/24", []string{
		"192.168.1.20:51820",
		"10.66.0.2:51820",
		"203.0.113.4:51820",
		"[fd00::20]:51820",
		"[fe80::1]:51820",
		"192.168.1.20:0",
	}), []string{"192.168.1.20:51820", "[fd00::20]:51820"})
}

func TestTrialMovesOnRestsAndHolds(t *testing.T) {
	start := time.Date(2026, 11, 28, 12, 0, 0, 0, time.Local)
	ladder := &Ladder{Tries: []string{"a:1", "b:1"}, Rest: "b:1"}
	first := Step(start, 0, ladder, nil)
	wantEqual(t, first.Chosen(), "a:1")
	second := Step(start.Add(TrialTryFor), 0, ladder, first)
	wantEqual(t, second.Chosen(), "b:1")
	resting := Step(start.Add(TrialTryFor*2), 0, ladder, second)
	wantEqual(t, resting.Index, 2)
	wantEqual(t, resting.Chosen(), "b:1")
	wantEqual(t, Step(start.Add(TrialTryFor*2+TrialRestFor), 0, ladder, resting).Chosen(), "a:1")
	answered := start.Add(TrialTryFor * 3).UnixMilli()
	wantEqual(t, Step(start.Add(TrialTryFor*4), answered, ladder, first), first)
}

func TestTrialExhaustedIsWalkedOnceMore(t *testing.T) {
	start := time.Date(2026, 11, 28, 12, 0, 0, 0, time.Local)
	ladder := &Ladder{Tries: []string{"a:1"}, Rest: "a:1"}
	resting := Step(start.Add(TrialTryFor), 0, ladder, Step(start, 0, ladder, nil))
	wantEqual(t, resting.Index, 1)
	backstop := start.Add(TrialTryFor + TrialRestFor)
	wantEqual(t, resting.Due(), backstop)
	again := Step(backstop, 0, ladder, resting)
	wantEqual(t, []any{again.Index, again.Backstopped}, []any{0, true})
	exhausted := Step(backstop.Add(TrialTryFor), 0, ladder, again)
	wantEqual(t, exhausted.Index, 1)
	wantEqual(t, exhausted.Due(), time.Time{})
	wantEqual(t, Step(backstop.Add(6*time.Hour), 0, ladder, exhausted), exhausted)
	event := Step(backstop.Add(TrialTryFor*2), 0, &Ladder{Tries: []string{"b:1"}, Rest: "b:1"}, exhausted)
	wantEqual(t, []any{event.Chosen(), event.Backstopped}, []any{"b:1", false})
}

func TestLadderMachineTakingPartIsReachedOnItsLan(t *testing.T) {
	met := ladderPlan().Sited([]string{"192.168.1.40"}, time.Now()).Located(
		ladderSeen(map[string][]string{testServerKey: {"192.168.1.20:41000"}}),
		[]MachinePin{testServer}, map[string]string{testServerKey: testPsk}, "",
	)
	if len(met.Neighbours) != 1 || !met.Neighbours[0].Machine {
		t.Fatalf("neighbours %#v", met.Neighbours)
	}
	routed := met.Routed(nil, time.Now())
	wantHas(t, routed.Config(), "Endpoint = 192.168.1.20:41000", true)
	wantHas(t, routed.Config(), "ListenPort = 51842", true)
	relayed := routed.Located(ladderSeen(nil), []MachinePin{testServer}, nil, "")
	wantEqual(t, relayed.Neighbours[0].Candidates, []string{"192.168.1.20:41000"})
	wantHas(t, relayed.Config(), testServerKey, true)
}

func TestLadderEndpointParsing(t *testing.T) {
	wantEqual(t, EndpointHost("[2001:db8::1]:51820").String(), "2001:db8::1")
	wantEqual(t, EndpointHost("2001:db8::1:51820").String(), "2001:db8::1")
	wantEqual(t, EndpointHost("10.0.0.1").IsValid(), false)
	wantEqual(t, EndpointHost(":51820").IsValid(), false)
	wantEqual(t, EndpointHost("010.0.0.1:1").IsValid(), false)
	// Dart reads ::ffff:a.b.c.d as IPv6, so neither private nor near 10/8.
	wantEqual(t, endpointLan("[::ffff:10.0.0.1]:1"), false)
	wantEqual(t, addressSubnet(EndpointHost("192.168.1.40:1")), "c0.a8.1")
	wantEqual(t, addressSubnet(EndpointHost("[2001:db8:7::5]:1")), "20.1.d.b8.0.7.0.0")
	port, ok := tryParseInt(" +0x50 ")
	wantEqual(t, []any{port, ok}, []any{80, true})
	_, ok = tryParseInt("+-1")
	wantEqual(t, ok, false)
}
