package follow

import (
	"context"
	"encoding/base64"
	"errors"
	"net"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

// Ported from mobile/test/backstop_test.dart and wake_test.dart: the
// follower's clocks, on synctest's, with nothing to reach.

func clocksFollower(t *testing.T) (*Follower, *followerHost, func() int) {
	private, device := followerX25519(t)
	_, laptop := followerX25519(t)
	for laptop <= device {
		_, laptop = followerX25519(t)
	}
	at := networkVector()
	at.LockKeys, at.RosterDigest, at.MinRosterVersion = nil, "", 0
	membership, _ := proto.Marshal(&pb.Membership{
		Address: "10.20.0.22",
		Prefix:  24,
		Hub:     &pb.Endpoint{PublicKey: at.HubKey, PresharedKey: followerPsk()},
		Edge:    &pb.Endpoint{PublicKey: at.EdgeKey, PresharedKey: followerPsk()},
	})
	var mu sync.Mutex
	dials := 0
	nothing := func(context.Context, string) (net.Conn, error) {
		mu.Lock()
		defer mu.Unlock()
		dials++
		return nil, errors.New("nothing listens")
	}
	dialled := func() int {
		mu.Lock()
		defer mu.Unlock()
		return dials
	}
	reached, public := dialer, publicDial
	dialer = func(string) func(context.Context, string) (net.Conn, error) { return nothing }
	publicDial = nothing
	host := &followerHost{kept: map[string]*string{}}
	f := Start(host, map[string]string{
		keptNetwork:    base64.StdEncoding.EncodeToString(EncodeNetwork(at)),
		keptMembership: base64.StdEncoding.EncodeToString(membership),
		keptPrivateKey: private,
	})
	t.Cleanup(func() {
		f.Stop()
		synctest.Wait()
		dialer, publicDial = reached, public
	})
	f.met([]*pb.Neighbour{{Name: "laptop", Address: "10.20.0.23", PublicKey: laptop}})
	synctest.Wait()
	// Nothing reaches the island before the tunnel is up.
	wantEqual(t, dialled(), 0)
	f.Applied()
	synctest.Wait()
	return f, host, dialled
}

func clocksPass(wait time.Duration) {
	time.Sleep(wait)
	synctest.Wait()
}

func TestClocksHomeIsTriedOnItsLadder(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, host, dialled := clocksFollower(t)
		failures := func() int {
			f.mu.Lock()
			defer f.mu.Unlock()
			return f.pairing.homeFailures
		}
		for attempt, wait := range []time.Duration{5, 10, 20, 40} {
			wantEqual(t, failures(), attempt+1)
			clocksPass(wait*time.Second - time.Millisecond)
			wantEqual(t, failures(), attempt+1)
			clocksPass(time.Millisecond)
		}
		wantEqual(t, failures(), 5)
		wantEqual(t, homeRetryAfter(5), time.Minute)
		wantEqual(t, homeRetryAfter(500), time.Minute)
		// An event tries at once.
		f.NetworkChanged([]string{"192.168.1.40 en0#1"})
		f.NetworkChanged([]string{"10.0.0.5 en0#2"})
		synctest.Wait()
		wantEqual(t, failures() > 5, true)
		wantEqual(t, host.logged("the network changed: the edge was not rejoined"), 1)
		f.Stop()
		stopped, dials := failures(), dialled()
		f.pairAll()
		clocksPass(time.Hour)
		wantEqual(t, dialled(), dials)
		wantEqual(t, failures(), stopped)
	})
}

func TestClocksBrokenMembersStreamIsReopenedOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, _, _ := clocksFollower(t)
		state := func() (broken, spent, waiting bool) {
			f.mu.Lock()
			defer f.mu.Unlock()
			return f.members.broken, f.members.spent, f.members.retry != nil
		}
		check := func(what string, spent, waiting bool) {
			t.Helper()
			if gotBroken, gotSpent, gotWaiting := state(); !gotBroken || gotSpent != spent || gotWaiting != waiting {
				t.Fatalf("%s: broken %v, spent %v, waiting %v", what, gotBroken, gotSpent, gotWaiting)
			}
		}
		check("broken", false, true)
		clocksPass(backstop)
		check("tried once more", true, false)
		clocksPass(time.Hour)
		check("waits for an event", true, false)
		f.mu.Lock()
		f.reopenMembers()
		f.mu.Unlock()
		synctest.Wait()
		check("an event", false, true)
	})
}

func TestClocksFailedNeighbourIsTriedOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, host, _ := clocksFollower(t)
		const again = "pairing with laptop: no event in 60 s, trying again (backstop)"
		f.pairAll()
		synctest.Wait()
		clocksPass(backstop)
		wantEqual(t, host.logged(again), 1)
		// The two-minute policy still offers it, but arms no other backstop.
		clocksPass(time.Hour)
		wantEqual(t, host.logged(again), 1)
		f.met([]*pb.Neighbour{{Name: "laptop", Address: "10.20.0.23", PublicKey: f.plan.Neighbours[0].PublicKey}})
		synctest.Wait()
		clocksPass(backstop)
		wantEqual(t, host.logged(again), 2)
	})
}

func TestClocksFailedApplyIsTriedOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, host, _ := clocksFollower(t)
		applied := func() int { _, _, count := host.lastApply(); return count }
		before := applied()
		f.ApplyFailed("no")
		clocksPass(backstop)
		wantEqual(t, applied(), before+1)
		f.ApplyFailed("no")
		clocksPass(90 * time.Second)
		wantEqual(t, applied(), before+1)
		f.Wake()
		synctest.Wait()
		wantEqual(t, applied(), before+2)
		// One the tunnel took leaves nothing behind: the next failure has its
		// backstop again.
		f.Applied()
		clocksPass(time.Hour)
		wantEqual(t, applied(), before+2)
		f.ApplyFailed("no")
		clocksPass(backstop)
		wantEqual(t, applied(), before+3)
	})
}

func TestClocksEveryChainRejoins(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, host, _ := clocksFollower(t)
		wantEqual(t, host.logged("the tunnel started: the edge was not rejoined"), 1)
		f.Wake()
		synctest.Wait()
		wantEqual(t, host.logged("the device woke: the edge was not rejoined"), 1)
		f.NetworkChanged([]string{"192.168.1.40 en0#1"})
		synctest.Wait()
		wantEqual(t, host.logged("the network changed: the edge was not rejoined"), 0)
		f.NetworkChanged([]string{"10.0.0.5 en0#2"})
		synctest.Wait()
		wantEqual(t, host.logged("the network changed: the edge was not rejoined"), 1)
	})
}

func TestClocksReloadTakesALateDescriptor(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		f, _, _ := clocksFollower(t)
		kept := f.kept
		late := &followerHost{kept: map[string]*string{}}
		other := Start(late, map[string]string{keptMembership: kept[keptMembership], keptPrivateKey: kept[keptPrivateKey]})
		defer other.Stop()
		_, _, count := late.lastApply()
		wantEqual(t, count, 0)
		for _, key := range []string{keptNetwork, keptMembership, keptPrivateKey} {
			late.Keep(key, new(kept[key]))
		}
		other.Reload()
		_, _, count = late.lastApply()
		wantEqual(t, count, 1)
	})
}
