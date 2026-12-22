package follow

import (
	"bytes"
	"context"
	"encoding/base64"
	"time"

	"google.golang.org/protobuf/proto"

	"island/follow/pb"
)

func (f *Follower) edgeRosterHeard(signed *pb.SignedRoster) {
	f.mu.Lock()
	vouched := f.homeDigest != nil && bytes.Equal(RosterDigest(signed.GetRoster()), f.homeDigest)
	f.mu.Unlock()
	if vouched {
		f.rosterHeard(signed)
	} else {
		go f.drop("roster", f.syncWithHome)
	}
}

// rosterHeard verifies a roster against the trusted one and takes it.
func (f *Follower) rosterHeard(signed *pb.SignedRoster) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.at == nil || (f.trusted != nil && bytes.Equal(f.trusted.GetRoster(), signed.GetRoster())) {
		return
	}
	accepted := Verified(signed, f.trusted, f.at)
	if accepted == nil {
		return
	}
	moved := !bytes.Equal(accepted.GetNetwork(), f.roster.GetNetwork())
	stored := signed
	if !moved {
		stored = proto.Clone(signed).(*pb.SignedRoster)
		stored.Network = nil
	}
	f.keepRoster(stored)
	f.trusted, f.roster = signed, accepted
	f.judged()
	var carried []byte
	if moved {
		carried = signed.GetNetwork()
	}
	f.queue("network", func() { f.followNetwork(accepted, carried) })
}

// followNetwork takes the network descriptor a roster names.
func (f *Follower) followNetwork(roster *pb.Roster, carried []byte) {
	f.mu.Lock()
	named, at := roster.GetNetwork(), f.at
	if len(named) == 0 || at == nil || bytes.Equal(NetworkDigest(EncodeNetwork(at)), named) {
		f.mu.Unlock()
		return
	}
	var found []byte
	if carried != nil && bytes.Equal(NetworkDigest(carried), named) {
		found = carried
	}
	for _, kept := range f.history() {
		if found == nil && len(kept.GetNetwork()) > 0 && bytes.Equal(NetworkDigest(kept.GetNetwork()), named) {
			found = kept.GetNetwork()
		}
	}
	island := f.address
	f.mu.Unlock()
	if found == nil {
		var after uint64
		for found == nil {
			batch, err := hubHistory(f.ctx, at, island, after)
			if err != nil || len(batch) == 0 {
				break
			}
			for _, signed := range batch {
				if found == nil && bytes.Equal(NetworkDigest(signed.GetNetwork()), named) {
					found = signed.GetNetwork()
				}
			}
			after = rosterVersion(batch[len(batch)-1])
		}
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	next, ok := DecodeNetwork(found)
	if found == nil || !ok {
		f.note("follow", "the roster names a network descriptor this device does not hold yet")
		return
	}
	f.keepText(keptNetwork, base64.StdEncoding.EncodeToString(found))
	f.note("follow", "took the network descriptor the roster names")
	f.at = next
	if f.plan != nil {
		f.setPlan(f.plan.Repinned(next))
	} else if planned := f.fresh(); planned != nil {
		f.setPlan(*planned)
	}
	f.openMembers()
	f.judged()
}

func rosterVersion(signed *pb.SignedRoster) uint64 {
	roster := &pb.Roster{}
	_ = proto.Unmarshal(signed.GetRoster(), roster)
	return roster.GetVersion()
}

func hubCall[T any](stopped context.Context, at *Deployment, island string, call func(context.Context, pb.HubClient) (T, error)) (T, error) {
	var none T
	conn, err := plainConn(at.HubAddress, at.DeliverPort, island)
	if err != nil {
		return none, err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(stopped, 15*time.Second)
	defer cancel()
	return call(ctx, pb.NewHubClient(conn))
}

func hubHistory(stopped context.Context, at *Deployment, island string, after uint64) ([]*pb.SignedRoster, error) {
	return hubCall(stopped, at, island, func(ctx context.Context, hub pb.HubClient) ([]*pb.SignedRoster, error) {
		response, err := hub.History(ctx, &pb.HistoryRequest{After: after})
		return response.GetRosters(), err
	})
}

// syncWithHome reads newer rosters from home, or from the edge while home
// does not answer, and hands home the ones it lacks.
func (f *Follower) syncWithHome() {
	f.mu.Lock()
	at, island, base, member, approved := f.at, f.address, f.edgeBase, f.member, f.approved()
	f.mu.Unlock()
	if at == nil {
		return
	}
	if approved && f.syncWithHub(at, island) == nil {
		return
	}
	if !member {
		return
	}
	conn, err := islandConn(at, island, base)
	if err != nil {
		return
	}
	defer conn.Close()
	client := pb.NewIslandClient(conn)
	after := f.rosterHeld()
	for {
		ctx, cancel := context.WithTimeout(f.ctx, 15*time.Second)
		response, err := client.History(ctx, &pb.IslandHistoryRequest{After: after})
		cancel()
		if err != nil || len(response.GetRosters()) == 0 {
			return
		}
		for _, signed := range response.GetRosters() {
			f.rosterHeard(signed)
		}
		after = rosterVersion(response.GetRosters()[len(response.GetRosters())-1])
	}
}

func (f *Follower) rosterHeld() uint64 {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.roster.GetVersion()
}

func (f *Follower) syncWithHub(at *Deployment, island string) error {
	holds, err := hubCall(f.ctx, at, island, func(ctx context.Context, hub pb.HubClient) (*pb.CurrentResponse, error) {
		return hub.Current(ctx, &pb.CurrentRequest{})
	})
	if err != nil {
		return err
	}
	mine := f.rosterHeld()
	var theirs uint64
	if holds.GetRoster() != nil {
		theirs = rosterVersion(holds.GetRoster())
	}
	switch {
	case theirs > mine:
		after := mine
		for {
			batch, err := hubHistory(f.ctx, at, island, after)
			if err != nil {
				return err
			}
			if len(batch) == 0 {
				return nil
			}
			for _, signed := range batch {
				f.rosterHeard(signed)
			}
			after = rosterVersion(batch[len(batch)-1])
			if after >= theirs {
				return nil
			}
		}
	case theirs < mine:
		f.mu.Lock()
		history := f.history()
		f.mu.Unlock()
		for _, signed := range history {
			if rosterVersion(signed) > theirs {
				if _, err := hubCall(f.ctx, at, island, func(ctx context.Context, hub pb.HubClient) (*pb.DeliverResponse, error) {
					return hub.Deliver(ctx, &pb.DeliverRequest{Roster: signed})
				}); err != nil {
					return err
				}
			}
		}
	}
	return nil
}
