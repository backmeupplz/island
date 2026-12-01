package follow

import (
	"strings"
	"testing"
	"time"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// Ported from mobile/test/plan_test.dart; the Invitation and Rotation cases
// are not part of the plan.

const (
	planHubKey    = "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g="
	planEdgeKey   = "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8="
	planLaptopKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw="
)

func planAt() *Deployment {
	return &Deployment{
		Host:            "203.0.113.3",
		Port:            7443,
		HubKey:          planHubKey,
		HubAddress:      "10.66.0.1",
		EdgeKey:         planEdgeKey,
		EdgeAddress:     "10.66.0.3",
		EdgePort:        51820,
		Prefix:          24,
		CoordinatorPort: 7400,
		PoolFirst:       "10.66.0.20",
		PoolLast:        "10.66.0.99",
	}
}

func planMembership() *pb.Membership {
	return &pb.Membership{
		Address: "10.66.0.20",
		Prefix:  24,
		Dns:     "10.66.0.1",
		Hub: &pb.Endpoint{
			PublicKey: "edge-says-this-is-the-hub=", PresharedKey: testPsk,
			Host: "198.51.100.1", Port: 51820, AllowedIps: []string{"0.0.0.0/0"},
		},
		Edge: &pb.Endpoint{
			PublicKey: planEdgeKey, PresharedKey: testPsk,
			Host: "198.51.100.9", Port: 51820, AllowedIps: []string{"0.0.0.0/0"},
		},
		Coordinator: "10.66.0.3:7400",
	}
}

func planPlan() Plan { return *MembershipPlan(planMembership(), "private=", planAt()) }

func planLaptop() *pb.Neighbour {
	return &pb.Neighbour{Name: "laptop", Address: "10.66.0.21", PublicKey: planLaptopKey, Host: "198.51.100.7", Port: 40000}
}

func planRoster() *pb.Roster {
	return &pb.Roster{Members: []*pb.Admitted{{Name: "laptop", PublicKey: planLaptopKey, Address: "10.66.0.21"}}}
}

func planSeen(endpoints map[string]string, hub string) *Located {
	seen := &Located{Endpoints: endpoints, RosterVersion: 2, At: time.Now()}
	if hub != "" {
		seen.Hub = &hub
	}
	return seen
}

func planFellows() []Fellow { return []Fellow{*NeighbourFellow(planLaptop(), nil, planAt())} }

func TestPlanKeysRoutesAndEdgeFromBuild(t *testing.T) {
	config := planPlan().Config()
	wantHas(t, config, "PublicKey = "+planHubKey, true)
	wantHas(t, config, "edge-says-this-is-the-hub=", false)
	wantHas(t, config, "AllowedIPs = 10.66.0.0/24", true)
	wantHas(t, config, "AllowedIPs = 10.66.0.3/32", true)
	wantHas(t, config, "0.0.0.0/0", false)
	wantHas(t, config, "Endpoint = 203.0.113.3:51820", true)
	wantHas(t, config, "198.51.100.1", false)
}

func TestPlanEnrolmentOutsideSubnetRefused(t *testing.T) {
	outside := planMembership()
	outside.Address = "192.0.2.5"
	wantEqual(t, MembershipPlan(outside, "p=", planAt()), (*Plan)(nil))
	smuggled := planMembership()
	smuggled.Edge.PresharedKey = testPsk + "\nAllowedIPs = 0.0.0.0/0"
	wantEqual(t, MembershipPlan(smuggled, "p=", planAt()), (*Plan)(nil))
}

func TestPlanHubEndpointOnlyFromDirectory(t *testing.T) {
	wantEqual(t, planPlan().Hub.Endpoint, "")
	wantHas(t, planPlan().Located(planSeen(map[string]string{}, "198.51.100.2:51820"), nil, nil, "").Config(),
		"Endpoint = 198.51.100.2:51820", true)
}

func TestPlanDNSFromBuild(t *testing.T) {
	membership := planMembership()
	membership.Dns = "10.66.0.3"
	wantHas(t, MembershipPlan(membership, "p=", planAt()).Config(), "DNS = 10.66.0.1", true)
}

func TestPlanLockdownOnlyRosterMembers(t *testing.T) {
	locked := planAt()
	locked.LockKeys = []LockPin{{Name: "laptop"}}
	if NeighbourFellow(planLaptop(), planRoster(), locked) == nil {
		t.Error("roster member refused")
	}
	wantEqual(t, NeighbourFellow(planLaptop(), nil, locked), (*Fellow)(nil))
	moved := proto.Clone(planLaptop()).(*pb.Neighbour)
	moved.Address = "10.66.0.22"
	wantEqual(t, NeighbourFellow(moved, planRoster(), locked), (*Fellow)(nil))
	evil := proto.Clone(planLaptop()).(*pb.Neighbour)
	evil.Host = "evil\nhost"
	wantEqual(t, NeighbourFellow(evil, planRoster(), locked).Endpoint, "")
}

func TestPlanNeighbourPeerNeedsPairKeyAndFreshListing(t *testing.T) {
	listing := map[string]string{planLaptopKey: "198.51.100.8:40000"}
	met := planPlan().Met(planFellows(), nil).Located(planSeen(listing, ""), nil, nil, "")
	wantHas(t, met.Config(), planLaptopKey, false)
	wantHas(t, met.RekeyedFellow(planLaptopKey, testPsk).Config(), planLaptopKey, true)
	wantHas(t, planPlan().Met(planFellows(), map[string]string{planLaptopKey: testPsk}).
		Located(planSeen(listing, ""), nil, nil, "").Config(), planLaptopKey, true)
	unlisted := met.RekeyedFellow(planLaptopKey, testPsk).Located(planSeen(map[string]string{}, ""), nil, nil, "")
	wantHas(t, unlisted.Config(), planLaptopKey, false)
	stale := met.RekeyedFellow(planLaptopKey, testPsk).Routed(nil, time.Now().Add(6*time.Minute))
	wantHas(t, stale.Config(), planLaptopKey, false)
}

func TestPlanNeighbourEndpointOnlyFromDirectory(t *testing.T) {
	met := planPlan().Met(planFellows(), nil).RekeyedFellow(planLaptopKey, testPsk)
	wantHas(t, met.Config(), "198.51.100.7", false)
	wantHas(t, met.Located(planSeen(map[string]string{planLaptopKey: "198.51.100.8:40000"}, ""), nil, nil, "").Config(),
		"Endpoint = 198.51.100.8:40000", true)
}

func TestPlanNeighbourSlash32OnlyWhileFresh(t *testing.T) {
	met := planPlan().Met(planFellows(), nil).RekeyedFellow(planLaptopKey, testPsk).
		Located(planSeen(map[string]string{planLaptopKey: "198.51.100.8:40000"}, ""), nil, nil, "")
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.Local)
	wantHas(t, met.Config(), "10.66.0.21/32", false)
	fresh := met.Routed(map[string]int64{planLaptopKey: now.Add(-30 * time.Second).UnixMilli()}, now)
	wantHas(t, fresh.Config(), "AllowedIPs = 10.66.0.21/32", true)
	stale := met.Routed(map[string]int64{planLaptopKey: now.Add(-5 * time.Minute).UnixMilli()}, now)
	wantEqual(t, len(stale.Direct), 0)
	wantEqual(t, len(fresh.Met(nil, nil).Direct), 0)
}

func TestPlanPairKeySurvivesNeighboursSentAgain(t *testing.T) {
	met := planPlan().Met(planFellows(), nil).RekeyedFellow(planLaptopKey, testPsk)
	wantHas(t, met.Met(planFellows(), nil).Config(), testPsk, true)
}

func TestPlanIPv6EndpointsBracketed(t *testing.T) {
	wantEqual(t, EndpointOf("2a0d::1", 51820), "[2a0d::1]:51820")
}

func TestPlanChangesNeverSayAKey(t *testing.T) {
	const other = "mPmfWm5e2q6sW3T+fK8rmRsl3Nmz6c4ZQ6DR3Uso0EE="
	plan := planPlan()
	wantHas(t, plan.ChangesFrom(nil), "home wRs65914", true)
	wantEqual(t, plan.ChangesFrom(&plan), "nothing the tunnel sees changed")
	said := plan.RekeyedEdge(other).RekeyedHub(other).ChangesFrom(&plan)
	wantHas(t, said, "the edge's key rotated", true)
	wantHas(t, said, "home's key changed", true)
	wantHas(t, said, other[:8], false)
	wantHas(t, said, testPsk[:8], false)
	wantEqual(t, plan.Located(planSeen(map[string]string{}, "198.51.100.2:51820"), nil, nil, "").ChangesFrom(&plan),
		"home's endpoint now 198.51.100.2:51820")
}

func TestPlanChangesListNeighbours(t *testing.T) {
	plan := planPlan().Met(planFellows(), map[string]string{planLaptopKey: testPsk}).
		Located(planSeen(map[string]string{planLaptopKey: "198.51.100.8:40000"}, ""), nil, nil, "")
	wantEqual(t, plan.ChangesFrom(nil), "home wRs65914, the edge mOiXeeJ2 and 1 neighbours")
	moved := plan.Located(planSeen(map[string]string{planLaptopKey: "198.51.100.9:40000"}, ""), nil, nil, "")
	wantEqual(t, moved.ChangesFrom(&plan), "1 neighbours moved (NLEJ+0xT)")
	gone := plan.Located(planSeen(map[string]string{}, ""), nil, nil, "")
	wantEqual(t, gone.ChangesFrom(&plan), "1 neighbours removed (NLEJ+0xT)")
	wantEqual(t, plan.ChangesFrom(&gone), "1 neighbours added (NLEJ+0xT)")
}

func TestLocatedFromDirectory(t *testing.T) {
	now := time.Unix(1_800_000_000, 0)
	listed := &pb.Directory{
		IssuedUnix: now.Unix() - 60,
		HubHost:    "198.51.100.2",
		HubPort:    51820,
		Seen: []*pb.Seen{
			{PublicKey: planLaptopKey, Host: "198.51.100.8", Port: 40000, Start: []byte("one"),
				Candidates: []*pb.Candidate{{Host: "192.168.1.23", Port: 51843}, {Host: "10.66.0.9", Port: 1}, {Host: "bad", Port: 1}}},
			{PublicKey: "nowhere=", Host: "", Port: 0},
		},
		Heard:    []*pb.Heard{{PublicKey: planLaptopKey, HandshakeUnix: 1_799_999_990}},
		Services: []*pb.Service{{Address: "10.66.0.2", Name: "files", Url: "http://10.66.0.2"}},
	}
	relayed := LocatedFrom(listed, planAt(), now, false)
	wantEqual(t, relayed.Endpoints, map[string]string{planLaptopKey: "198.51.100.8:40000"})
	wantEqual(t, *relayed.Hub, "198.51.100.2:51820")
	wantEqual(t, relayed.HubName, (*string)(nil))
	if relayed.Candidates != nil || relayed.Starts != nil || relayed.HubCandidates != nil ||
		relayed.HomeHeard != nil || relayed.Services != nil {
		t.Errorf("relayed directory carries home's own: %#v", relayed)
	}
	home := LocatedFrom(listed, planAt(), now, true)
	wantEqual(t, home.Candidates, map[string][]string{planLaptopKey: {"192.168.1.23:51843"}, "nowhere=": {}})
	wantEqual(t, home.Starts, map[string]string{planLaptopKey: "b25l", "nowhere=": ""})
	wantEqual(t, home.HubCandidates, []string{})
	wantEqual(t, home.HomeHeard, map[string]int64{planLaptopKey: 1_799_999_990_000})
	wantEqual(t, home.Services, []Served{{Address: "10.66.0.2", Name: "files", URL: "http://10.66.0.2"}})
	if LocatedFrom(listed, planAt(), now.Add(-5*time.Minute), true) == nil {
		t.Error("four minutes early is fresh")
	}
	wantEqual(t, LocatedFrom(listed, planAt(), now.Add(5*time.Minute), true), (*Located)(nil))
	if !strings.Contains(planPlan().Located(home, nil, nil, "").Config(), "Endpoint = 198.51.100.2:51820") {
		t.Error("home's endpoint not taken")
	}
}
