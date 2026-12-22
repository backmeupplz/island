package follow

import (
	"testing"
	"time"
)

// Ported from mobile/test/moved_test.dart; the pairing ladder's case is in
// clocks_test.go.

const movedLaptopKey = "Wp2tYQ1x4cqH3l1Yh0JmTq0t9eYQ4m8n3V1x2aB7cDE="

var (
	movedHome  = []string{"192.168.1.40"}
	movedAway  = []string{"10.120.7.3"}
	movedStart = time.Date(2026, 11, 29, 12, 0, 0, 0, time.Local)
	movedHeard = movedStart.Add(3 * time.Second).UnixMilli()
)

func movedFellow(name, key, endpoint, local string) Fellow {
	address := "10.66.0.23"
	if name == "server" {
		address = "10.66.0.2"
	}
	return Fellow{Name: name, Address: address, PublicKey: key, PresharedKey: testPsk, Endpoint: endpoint, Candidates: []string{local}}
}

var (
	movedServer = movedFellow("server", testServerKey, "203.0.113.7:51842", "192.168.1.20:51842")
	movedLaptop = movedFellow("laptop", movedLaptopKey, "198.51.100.9:51843", "192.168.1.23:51843")
)

func movedPlanned(own []string, fellows ...Fellow) Plan {
	listed := map[string]bool{}
	for _, each := range fellows {
		listed[each.PublicKey] = true
	}
	plan := ladderPlan()
	plan.Neighbours = fellows
	plan.Listed = listed
	plan.ListedFresh = true
	plan.LocatedAt = movedStart
	plan.Locals = own
	return plan
}

func movedSettled(plan Plan, heard map[string]int64) Plan {
	return plan.Routed(nil, movedStart).Routed(heard, movedStart.Add(5*time.Second))
}

func movedNamed(plan Plan, key string) Fellow {
	for _, each := range plan.Neighbours {
		if each.PublicKey == key {
			return each
		}
	}
	panic("no " + key)
}

func movedListed(at time.Time, candidates map[string][]string, starts map[string]string) *Located {
	return &Located{
		Endpoints:     map[string]string{movedLaptopKey: "198.51.100.9:51843", testServerKey: "203.0.113.7:51842"},
		Candidates:    candidates,
		Starts:        starts,
		RosterVersion: 1,
		At:            at,
	}
}

func keySet(keys ...string) map[string]bool {
	out := map[string]bool{}
	for _, key := range keys {
		out[key] = true
	}
	return out
}

func TestMovedSubnetGoneGoesThroughHome(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedServer), map[string]int64{testServerKey: movedHeard})
	wantEqual(t, movedNamed(before, testServerKey).Reach(), "192.168.1.20:51842")
	wantEqual(t, before.Direct[testServerKey], true)
	now := movedStart.Add(30 * time.Second)
	moved := before.Moved(movedHome, movedAway, now)
	wantEqual(t, len(moved.Plan.Direct), 0)
	wantHas(t, moved.Plan.Config(), "AllowedIPs = 10.66.0.2/32", false)
	wantEqual(t, movedNamed(moved.Plan, testServerKey).Reach(), "203.0.113.7:51842")
	wantEqual(t, moved.Home, []string{"server"})
	wantEqual(t, moved.Said(), "network changed: server goes through home")
	stillOld := moved.Plan.Routed(map[string]int64{testServerKey: movedHeard}, now.Add(5*time.Second))
	wantEqual(t, len(stillOld.Direct), 0)
	wantEqual(t, movedNamed(stillOld, testServerKey).Reach(), "203.0.113.7:51842")
	answered := stillOld.Routed(map[string]int64{testServerKey: now.Add(8 * time.Second).UnixMilli()}, now.Add(10*time.Second))
	wantEqual(t, answered.Direct[testServerKey], true)
	wantEqual(t, movedNamed(answered, testServerKey).Reach(), "203.0.113.7:51842")
}

func TestMovedInternetLinksKeepSilenceRule(t *testing.T) {
	before := movedSettled(movedPlanned(movedAway, movedServer), map[string]int64{testServerKey: movedHeard})
	wantEqual(t, movedNamed(before, testServerKey).Reach(), "203.0.113.7:51842")
	moved := before.Moved(movedAway, []string{"10.44.0.8"}, movedStart)
	wantEqual(t, moved.Plan.Direct, before.Direct)
	wantEqual(t, moved.Plan.Neighbours, before.Neighbours)
	wantEqual(t, moved.Said(), "network changed: no direct link depended on it")
}

func TestMovedSubnetOnAnotherInterfaceMovesNothing(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedServer), map[string]int64{testServerKey: movedHeard})
	moved := before.Moved(movedHome, []string{"192.168.1.41"}, movedStart)
	wantEqual(t, moved.Plan.Direct, before.Direct)
	wantEqual(t, movedNamed(moved.Plan, testServerKey).Reach(), "192.168.1.20:51842")
	wantEqual(t, len(moved.Home), 0)
	wantEqual(t, len(moved.Back), 0)
}

func TestMovedBackOntoSubnetTriesLocalAtOnce(t *testing.T) {
	before := movedSettled(movedPlanned(movedAway, movedServer, movedLaptop), map[string]int64{testServerKey: movedHeard, movedLaptopKey: movedHeard})
	wantEqual(t, movedNamed(before, testServerKey).Reach(), "203.0.113.7:51842")
	now := movedStart.Add(30 * time.Second)
	moved := before.Moved(movedAway, movedHome, now)
	wantEqual(t, movedNamed(moved.Plan, testServerKey).Reach(), "192.168.1.20:51842")
	wantEqual(t, movedNamed(moved.Plan, movedLaptopKey).Reach(), "192.168.1.23:51843")
	wantEqual(t, moved.Plan.Direct, before.Direct)
	wantEqual(t, moved.Back, []string{"server", "laptop"})
	wantEqual(t, moved.Said(), "network changed: server and laptop try their local addresses again")
	routed := moved.Plan.Routed(map[string]int64{testServerKey: movedHeard, movedLaptopKey: movedHeard}, now.Add(5*time.Second))
	wantEqual(t, movedNamed(routed, testServerKey).Reach(), "192.168.1.20:51842")
	wantHas(t, routed.Config(), "Endpoint = 192.168.1.20:51842", true)
	wantEqual(t, routed.Direct, keySet(testServerKey, movedLaptopKey))
}

func TestMovedLeavingAndBackCountsHandshakeAgain(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedServer, movedLaptop), map[string]int64{testServerKey: movedHeard, movedLaptopKey: movedHeard})
	left := before.Moved(movedHome, movedAway, movedStart.Add(20*time.Second))
	wantEqual(t, left.Said(), "network changed: server and laptop go through home")
	back := left.Plan.Moved(movedAway, movedHome, movedStart.Add(40*time.Second))
	wantEqual(t, back.Back, []string{"server", "laptop"})
	routed := back.Plan.Routed(map[string]int64{testServerKey: movedHeard, movedLaptopKey: movedHeard}, movedStart.Add(45*time.Second))
	wantEqual(t, routed.Direct, keySet(testServerKey, movedLaptopKey))
	wantEqual(t, movedNamed(routed, movedLaptopKey).Reach(), "192.168.1.23:51843")
}

func TestMovedOffSubnetNotMovedTwice(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedServer), map[string]int64{testServerKey: movedHeard})
	once := before.Moved(movedHome, movedAway, movedStart.Add(20*time.Second))
	twice := once.Plan.Moved(movedAway, []string{"10.120.7.4"}, movedStart.Add(25*time.Second))
	wantEqual(t, len(twice.Home), 0)
	wantEqual(t, twice.Plan.Neighbours, once.Plan.Neighbours)
}

func TestMovedNeighbourListedOnNewNetworks(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedLaptop), map[string]int64{movedLaptopKey: movedHeard})
	wantEqual(t, before.Direct[movedLaptopKey], true)
	now := movedStart.Add(30 * time.Second)
	same := before.Located(movedListed(now, map[string][]string{movedLaptopKey: {"192.168.1.23:51843"}}, nil), nil, nil, "")
	wantEqual(t, same.Direct[movedLaptopKey], true)
	shifted := before.Located(movedListed(now, map[string][]string{movedLaptopKey: {"10.120.7.9:51843"}}, nil), nil, nil, "")
	wantEqual(t, len(shifted.Direct), 0)
	wantHas(t, shifted.Config(), "AllowedIPs = 10.66.0.23/32", false)
	wantEqual(t, movedNamed(shifted, movedLaptopKey).Trial.Index, 0)
	wantEqual(t, movedNamed(shifted, movedLaptopKey).Reach(), "198.51.100.9:51843")
	wantEqual(t, len(shifted.Routed(map[string]int64{movedLaptopKey: movedHeard}, now.Add(5*time.Second)).Direct), 0)
	answered := now.Add(8 * time.Second)
	wantEqual(t, shifted.Routed(map[string]int64{movedLaptopKey: answered.UnixMilli()}, now.Add(10*time.Second)).Direct[movedLaptopKey], true)
	relayed := before.Located(&Located{
		Endpoints:     map[string]string{movedLaptopKey: "198.51.100.9:51843"},
		RosterVersion: 1,
		At:            now,
	}, nil, nil, "")
	wantEqual(t, relayed.Direct[movedLaptopKey], true)
}

func TestMovedNeighbourStartedAgain(t *testing.T) {
	both := map[string]int64{movedLaptopKey: movedHeard, testServerKey: movedHeard}
	before := movedSettled(movedPlanned(movedHome, movedLaptop, movedServer), both)
	wantEqual(t, len(before.Direct), 2)
	now := movedStart.Add(30 * time.Second)
	local := map[string][]string{movedLaptopKey: {"192.168.1.23:51843"}, testServerKey: {"192.168.1.20:51842"}}
	at := func(plan Plan, starts map[string]string) Plan {
		return plan.Located(movedListed(now, local, starts), nil, nil, "")
	}
	first := at(before, map[string]string{movedLaptopKey: "b25l", testServerKey: "dHdv"})
	wantEqual(t, len(first.Direct), 2)
	same := at(first, map[string]string{movedLaptopKey: "b25l", testServerKey: "dHdv"})
	wantEqual(t, len(same.Direct), 2)
	wantEqual(t, len(at(same, map[string]string{movedLaptopKey: ""}).Direct), 2)
	again := at(same, map[string]string{movedLaptopKey: "dGhyZWU=", testServerKey: "dHdv"})
	wantEqual(t, again.Direct, keySet(testServerKey))
	wantHas(t, again.Config(), "AllowedIPs = 10.66.0.23/32", false)
	wantEqual(t, movedNamed(again, movedLaptopKey).Trial.Index, 0)
	wantEqual(t, again.Routed(both, now.Add(5*time.Second)).Direct, keySet(testServerKey))
	answered := now.Add(8 * time.Second)
	wantEqual(t, again.Routed(map[string]int64{movedLaptopKey: answered.UnixMilli(), testServerKey: movedHeard}, now.Add(10*time.Second)).Direct,
		keySet(movedLaptopKey, testServerKey))
	wantEqual(t, len(at(before, map[string]string{movedLaptopKey: "dGhyZWU="}).Direct), 2)
}

// 0.2.1 (upstream db125d3): only a token that replaces one already listed
// means started again, a first token only asks for a fresh pair, and the last
// token stays while none is listed.
func TestMovedFirstStartTokenIsNoRestart(t *testing.T) {
	both := map[string]int64{movedLaptopKey: movedHeard, testServerKey: movedHeard}
	before := movedSettled(movedPlanned(movedHome, movedLaptop, movedServer), both)
	now := movedStart.Add(30 * time.Second)
	local := map[string][]string{movedLaptopKey: {"192.168.1.23:51843"}, testServerKey: {"192.168.1.20:51842"}}
	seen := func(starts map[string]string) *Located { return movedListed(now, local, starts) }
	unreported := before.Located(seen(map[string]string{movedLaptopKey: ""}), nil, nil, "")
	wantEqual(t, len(unreported.Direct), 2)
	late := seen(map[string]string{movedLaptopKey: "b25l"})
	wantEqual(t, len(unreported.StartedAgain(late)), 0)
	wantEqual(t, unreported.FirstStarted(late), keySet(movedLaptopKey))
	reported := unreported.Located(late, nil, nil, "")
	wantEqual(t, len(reported.Direct), 2)
	wantEqual(t, len(reported.FirstStarted(late)), 0)
	lapsed := reported.Located(seen(map[string]string{movedLaptopKey: ""}), nil, nil, "")
	wantEqual(t, lapsed.Starts[movedLaptopKey], "b25l")
	back := seen(map[string]string{movedLaptopKey: "b25l"})
	wantEqual(t, len(lapsed.StartedAgain(back)), 0)
	wantEqual(t, len(lapsed.FirstStarted(back)), 0)
	wantEqual(t, len(lapsed.Located(back, nil, nil, "").Direct), 2)
	again := seen(map[string]string{movedLaptopKey: "dGhyZWU="})
	wantEqual(t, lapsed.StartedAgain(again), keySet(movedLaptopKey))
	wantEqual(t, lapsed.Located(again, nil, nil, "").Direct, keySet(testServerKey))
}

// 0.2.1 (upstream b80f96c): a first report of candidates, or one that lapsed,
// is no move, and the last candidates stay while none are listed.
func TestMovedFirstCandidatesAreNoMove(t *testing.T) {
	quiet := movedLaptop
	quiet.Candidates = nil
	before := movedSettled(movedPlanned(movedHome, quiet), map[string]int64{movedLaptopKey: movedHeard})
	wantEqual(t, before.Direct[movedLaptopKey], true)
	now := movedStart.Add(30 * time.Second)
	first := before.Located(movedListed(now, map[string][]string{movedLaptopKey: {"192.168.1.23:51843"}}, nil), nil, nil, "")
	wantEqual(t, first.Direct[movedLaptopKey], true)
	lapsed := first.Located(movedListed(now, map[string][]string{}, nil), nil, nil, "")
	wantEqual(t, lapsed.Direct[movedLaptopKey], true)
	wantEqual(t, movedNamed(lapsed, movedLaptopKey).Candidates, []string{"192.168.1.23:51843"})
	moved := lapsed.Located(movedListed(now, map[string][]string{movedLaptopKey: {"10.120.7.9:51843"}}, nil), nil, nil, "")
	wantEqual(t, len(moved.Direct), 0)
}

func TestMovedSameSubnetOnAnotherNetwork(t *testing.T) {
	wifi := []string{"192.168.1.40 wlan0#1"}
	elsewhere := []string{"192.168.1.40 wlan0#2"}
	before := movedSettled(movedPlanned(wifi, movedServer), map[string]int64{testServerKey: movedHeard})
	wantEqual(t, before.Direct[testServerKey], true)
	now := movedStart.Add(30 * time.Second)
	renewed := before.Moved(wifi, wifi, now)
	wantEqual(t, renewed.Plan.Direct[testServerKey], true)
	moved := before.Moved(wifi, elsewhere, now)
	wantEqual(t, len(moved.Plan.Direct), 0)
	wantEqual(t, moved.Home, []string{"server"})
	wantEqual(t, movedNamed(moved.Plan, testServerKey).Reach(), "192.168.1.20:51842")
	returned := movedSettled(movedPlanned(elsewhere, movedServer), nil).Moved(elsewhere, wifi, now)
	wantEqual(t, len(returned.Back), 0)
	far := movedSettled(movedPlanned(movedAway, movedServer), nil)
	wantEqual(t, far.Moved(movedAway, wifi, now).Back, []string{"server"})
}

func TestMovedHomeReachedOnItsNetworkAndLeft(t *testing.T) {
	wifi := []string{"192.168.1.40 wlan0#1"}
	const homeKey = "hub="
	base := movedPlanned(wifi).MovedHub("203.0.113.1:51820").Sited(wifi, movedStart)
	fromHome := func(at time.Time) *Located {
		return &Located{
			Endpoints:     map[string]string{},
			Candidates:    map[string][]string{},
			HubCandidates: []string{"172.17.0.1:51820", "192.168.1.2:51820"},
			RosterVersion: 1,
			At:            at,
		}
	}
	local := base.Located(fromHome(movedStart), nil, nil, "")
	wantEqual(t, local.HubReach(), "192.168.1.2:51820")
	wantHas(t, local.Config(), "Endpoint = 192.168.1.2:51820", true)
	answered := local.Routed(map[string]int64{homeKey: movedStart.Add(time.Second).UnixMilli()}, movedStart.Add(30*time.Second))
	wantEqual(t, answered.HubReach(), "192.168.1.2:51820")
	left := answered.Moved(wifi, movedAway, movedStart.Add(time.Minute))
	wantEqual(t, left.Plan.HubReach(), "203.0.113.1:51820")
	wantHas(t, left.Plan.Config(), "Endpoint = 203.0.113.1:51820", true)
	renewed := answered.Moved(wifi, []string{"192.168.1.40 wlan0#1", "fd00::40 wlan0#1"}, movedStart.Add(40*time.Second))
	wantEqual(t, renewed.Plan.HubReach(), "192.168.1.2:51820")
	wantEqual(t, renewed.Plan.HubSince, answered.HubSince)
	back := left.Plan.Moved(movedAway, wifi, movedStart.Add(2*time.Minute))
	wantEqual(t, back.Plan.HubReach(), "192.168.1.2:51820")
	silent := local.Routed(nil, movedStart.Add(11*time.Second))
	wantEqual(t, silent.HubReach(), "203.0.113.1:51820")
	wantEqual(t, silent.HubSilent, map[string]string{"192.168.1.2:51820": "c0.a8.1 wlan0#1"})
	wantEqual(t, silent.Located(fromHome(movedStart.Add(30*time.Second)), nil, nil, "").HubReach(), "203.0.113.1:51820")
	wantEqual(t, silent.Sited(wifi, movedStart.Add(40*time.Second)).HubReach(), "203.0.113.1:51820")
	stale := answered.Routed(map[string]int64{homeKey: movedStart.Add(time.Second).UnixMilli()}, movedStart.Add(3*time.Minute))
	wantEqual(t, stale.HubReach(), "203.0.113.1:51820")
	elsewhere := local.Moved(wifi, []string{"10.0.0.5 wlan0#2"}, movedStart.Add(5*time.Second))
	wantEqual(t, elsewhere.Plan.HubReach(), "203.0.113.1:51820")
}

func TestMovedNeighbourSeenAtNewAddress(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedLaptop), map[string]int64{movedLaptopKey: movedHeard})
	wantEqual(t, before.Direct[movedLaptopKey], true)
	now := movedStart.Add(30 * time.Second)
	seen := func(endpoint string) *Located {
		return &Located{Endpoints: map[string]string{movedLaptopKey: endpoint}, RosterVersion: 1, At: now}
	}
	wantEqual(t, before.Located(seen("198.51.100.9:40000"), nil, nil, "").Direct[movedLaptopKey], true)
	roamed := before.Located(seen("203.0.113.44:51843"), nil, nil, "")
	wantEqual(t, len(roamed.Direct), 0)
	wantEqual(t, movedNamed(roamed, movedLaptopKey).Reach(), "192.168.1.23:51843")
	wantEqual(t, len(roamed.Routed(map[string]int64{movedLaptopKey: movedHeard}, now.Add(5*time.Second)).Direct), 0)
}

func TestMovedHairpinPrivateAddressIsNoMove(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedLaptop), map[string]int64{movedLaptopKey: movedHeard})
	now := movedStart.Add(30 * time.Second)
	seen := func(endpoint string) *Located {
		return &Located{
			Endpoints:     map[string]string{movedLaptopKey: endpoint},
			Candidates:    map[string][]string{movedLaptopKey: {"192.168.1.23:51843"}},
			RosterVersion: 1,
			At:            now,
		}
	}
	hairpin := before.Located(seen("192.168.1.1:51843"), nil, nil, "")
	wantEqual(t, hairpin.Direct[movedLaptopKey], true)
	own := hairpin.Located(seen("192.168.1.23:51843"), nil, nil, "")
	wantEqual(t, own.Direct[movedLaptopKey], true)
	wantEqual(t, own.Located(seen("192.168.1.1:51843"), nil, nil, "").Direct[movedLaptopKey], true)
	wantEqual(t, Roamed("192.168.1.1:1", "192.168.1.23:1"), false)
	wantEqual(t, Roamed("192.168.1.1:1", "198.51.100.9:1"), false)
	wantEqual(t, Roamed("203.0.113.4:1", "198.51.100.9:1"), true)
}

func TestMovedDeviceListedOnAnotherNetwork(t *testing.T) {
	const self = "self="
	before := movedSettled(movedPlanned(movedHome, movedLaptop, movedServer), map[string]int64{movedLaptopKey: movedHeard, testServerKey: movedHeard})
	wantEqual(t, len(before.Direct), 2)
	now := movedStart.Add(30 * time.Second)
	seen := func(mine []string) *Located {
		return &Located{
			Endpoints: map[string]string{movedLaptopKey: "198.51.100.9:51843", self: "203.0.113.70:51842"},
			Candidates: map[string][]string{
				movedLaptopKey: {"192.168.1.23:51843"},
				testServerKey:  {"192.168.1.20:51842"},
				self:           mine,
			},
			RosterVersion: 1,
			At:            now,
		}
	}
	first := before.Located(seen([]string{"192.168.1.40:51842"}), nil, nil, self)
	wantEqual(t, len(first.Direct), 2)
	again := first.Located(seen([]string{"192.168.1.40:51842"}), nil, nil, self)
	wantEqual(t, len(again.Direct), 2)
	away := again.Located(seen([]string{"10.120.7.3:51842"}), nil, nil, self)
	wantEqual(t, len(away.Direct), 0)
	wantEqual(t, len(away.Routed(map[string]int64{movedLaptopKey: movedHeard}, now.Add(5*time.Second)).Direct), 0)
}

func TestMovedFailedPairingWhileDirect(t *testing.T) {
	before := movedSettled(movedPlanned(movedHome, movedServer), map[string]int64{testServerKey: movedHeard})
	wantEqual(t, before.Direct[testServerKey], true)
	now := movedStart.Add(30 * time.Second)
	after := before.Unconfirmed(testServerKey, now)
	wantEqual(t, len(after.Direct), 0)
	wantHas(t, after.Config(), "AllowedIPs = 10.66.0.2/32", false)
	wantEqual(t, len(after.Routed(map[string]int64{testServerKey: movedHeard}, now.Add(5*time.Second)).Direct), 0)
	wantEqual(t, after.Unconfirmed(testServerKey, now), after)
}

const (
	homeKey    = "hub="
	homeLan    = "192.168.1.2:51820"
	homePublic = "203.0.113.1:51820"
)

var homeWifi = []string{"192.168.1.40 wlan0#1"}

func homeAfter(seconds int) time.Time { return movedStart.Add(time.Duration(seconds) * time.Second) }

// "home's local address that does not answer".
func TestMovedHomeLocalAddressDoesNotAnswer(t *testing.T) {
	fromHome := func(at time.Time) *Located {
		return &Located{HubCandidates: []string{homeLan}, RosterVersion: 1, At: at}
	}
	local := movedPlanned(homeWifi).MovedHub(homePublic).Sited(homeWifi, movedStart).Located(fromHome(movedStart), nil, nil, "")
	silent := local.Routed(nil, homeAfter(11))
	t.Run("is a rung of ten seconds", func(t *testing.T) {
		wantEqual(t, local.HubReach(), homeLan)
		wantEqual(t, local.Routed(nil, homeAfter(9)).HubReach(), homeLan)
		wantEqual(t, silent.HubReach(), homePublic)
		wantHas(t, silent.Config(), "Endpoint = "+homePublic, true)
		wantHas(t, silent.Config(), homeLan, false)
	})
	t.Run("stays left while the network under it stays", func(t *testing.T) {
		for _, own := range [][]string{
			{"192.168.1.40 wlan0#1", "10.20.0.22 utun4#1"},
			{"192.168.1.40 wlan0#1", "fd00::41 wlan0#1"},
			{"192.168.1.40 wlan0#1", "172.17.0.1 docker0#3"},
		} {
			churned := silent.Moved(homeWifi, own, homeAfter(20)).Plan
			wantEqual(t, churned.HubReach(), homePublic)
			back := churned.Moved(own, homeWifi, homeAfter(25)).Plan.Sited(homeWifi, homeAfter(30))
			wantEqual(t, back.Located(fromHome(homeAfter(35)), nil, nil, "").Routed(nil, homeAfter(40)).HubReach(), homePublic)
		}
	})
	t.Run("is tried again once the network under it changes", func(t *testing.T) {
		again := silent.Moved(homeWifi, []string{"192.168.1.40 wlan0#2"}, homeAfter(60)).Plan
		wantEqual(t, again.HubReach(), homeLan)
		wantEqual(t, again.HubSince, homeAfter(60))
		wantEqual(t, again.Routed(nil, homeAfter(71)).HubReach(), homePublic)
		away := []string{"10.120.7.3 wlan0#2"}
		left := silent.Moved(homeWifi, away, homeAfter(60)).Plan
		wantEqual(t, left.HubReach(), homePublic)
		wantEqual(t, left.Moved(away, homeWifi, homeAfter(90)).Plan.HubReach(), homeLan)
	})
	t.Run("is left when the tunnel gives no reading", func(t *testing.T) {
		wantEqual(t, local.Unheard(homeAfter(9)).HubReach(), homeLan)
		unread := local.Unheard(homeAfter(11))
		wantEqual(t, unread.HubReach(), homePublic)
		wantHas(t, unread.Config(), "Endpoint = "+homePublic, true)
		answered := local.Routed(map[string]int64{homeKey: homeAfter(1).UnixMilli()}, homeAfter(30))
		wantEqual(t, answered.Unheard(homeAfter(60)).HubReach(), homeLan)
		wantEqual(t, answered.Unheard(homeAfter(152)).HubReach(), homePublic)
	})
	t.Run("is tried again when the public endpoint is silent too", func(t *testing.T) {
		wantEqual(t, silent.Routed(nil, homeAfter(11+179)).HubReach(), homePublic)
		retried := silent.Routed(nil, homeAfter(11+180))
		wantEqual(t, retried.HubReach(), homeLan)
		wantEqual(t, retried.HubSince, homeAfter(11+180))
		wantEqual(t, retried.Routed(nil, homeAfter(11+191)).HubReach(), homePublic)
		working := silent.Routed(map[string]int64{homeKey: homeAfter(20).UnixMilli()}, homeAfter(11+180))
		wantEqual(t, working.HubReach(), homePublic)
	})
	t.Run("a restart that reads nothing applies the public endpoint", func(t *testing.T) {
		restarted := silent.Moved(homeWifi, []string{"192.168.1.40 wlan0#1", "10.20.0.22 utun5#1"}, homeAfter(900)).Plan
		wantEqual(t, restarted.Unheard(homeAfter(905)).Unheard(homeAfter(920)).HubReach(), homePublic)
	})
}

// "home's last known local address".
func TestMovedHomeLastKnownLocalAddress(t *testing.T) {
	kept := func(own []string, ago time.Duration) Plan {
		return movedPlanned(own).MovedHub(homePublic).CameUp(movedStart).
			Remembered(&KeptHub{ListedAt: movedStart.Add(-ago), Candidates: []string{homeLan}}).Sited(own, movedStart)
	}
	const day = 24 * time.Hour
	base := kept(homeWifi, 3*day)
	t.Run("is tried only after 180 s of silence", func(t *testing.T) {
		answered := map[string]int64{homeKey: homeAfter(5).UnixMilli()}
		wantEqual(t, base.HubReach(), homePublic)
		working := base.Routed(answered, homeAfter(6))
		wantEqual(t, working.HubReach(), homePublic)
		if due := working.LadderDue(homeAfter(6)); !due.Equal(homeAfter(185)) {
			t.Fatalf("due %v", due)
		}
		wantEqual(t, working.Routed(answered, homeAfter(184)).HubReach(), homePublic)
		tried := working.Routed(answered, homeAfter(185))
		wantEqual(t, tried.HubReach(), homeLan)
		wantHas(t, tried.Config(), "Endpoint = "+homeLan, true)
		wantHas(t, tried.ChangesFrom(&working), "home silent for 180 s: trying home's last known address "+homeLan+" (listed 3 days ago)", true)
	})
	t.Run("waits 180 s from the tunnel coming up when home never answered", func(t *testing.T) {
		wantEqual(t, base.Routed(nil, homeAfter(179)).HubReach(), homePublic)
		wantEqual(t, base.Routed(nil, homeAfter(180)).HubReach(), homeLan)
		again := base.Routed(nil, homeAfter(100)).CameUp(homeAfter(100))
		wantEqual(t, again.Routed(nil, homeAfter(279)).HubReach(), homePublic)
		wantEqual(t, again.Routed(nil, homeAfter(280)).HubReach(), homeLan)
	})
	t.Run("a fresh one is still tried first", func(t *testing.T) {
		wantEqual(t, kept(homeWifi, time.Minute).HubReach(), homeLan)
	})
	t.Run("is a rung of ten seconds and stays silent on its network", func(t *testing.T) {
		tried := base.Routed(nil, homeAfter(180))
		wantEqual(t, tried.Routed(nil, homeAfter(189)).HubReach(), homeLan)
		silent := tried.Routed(nil, homeAfter(191))
		wantEqual(t, silent.HubReach(), homePublic)
		wantEqual(t, silent.Routed(nil, homeAfter(300)).HubReach(), homePublic)
		wantEqual(t, silent.LadderDue(homeAfter(300)), time.Time{})
		churned := silent.Moved(homeWifi, []string{"192.168.1.40 wlan0#1", "10.20.0.22 utun4#1"}, homeAfter(320)).Plan
		wantEqual(t, churned.HubReach(), homePublic)
	})
	t.Run("is no rung off its network", func(t *testing.T) {
		elsewhere := kept([]string{"10.120.7.3 wlan0#1"}, 3*day)
		wantEqual(t, elsewhere.Routed(nil, homeAfter(600)).HubReach(), homePublic)
		wantEqual(t, elsewhere.LadderDue(homeAfter(600)), time.Time{})
	})
	t.Run("is never tried after 30 days", func(t *testing.T) {
		stale := kept(homeWifi, 30*day+time.Second)
		wantEqual(t, stale.Routed(nil, homeAfter(600)).HubReach(), homePublic)
		wantEqual(t, stale.LadderDue(homeAfter(600)), time.Time{})
		wantEqual(t, kept(homeWifi, 29*day).Routed(nil, homeAfter(600)).HubReach(), homeLan)
	})
}
