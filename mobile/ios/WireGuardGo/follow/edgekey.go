package follow

import (
	"context"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"island/follow/pb"
)

func (f *Follower) rekeyEdge(key string) {
	if f.plan != nil {
		f.setPlan(f.plan.RekeyedEdge(key))
	}
}

var transient = map[codes.Code]bool{codes.Unavailable: true, codes.DeadlineExceeded: true, codes.Unknown: true, codes.Canceled: true}

// rotate gives the edge link a new key (lib/follow/rotator.dart). A rejoin
// puts the link back on its base key, so it ends a rotation under way.
func (f *Follower) rotate() {
	f.mu.Lock()
	if !f.member || f.plan == nil || f.at == nil || f.rejoining > 0 {
		f.mu.Unlock()
		return
	}
	at, island, base, current, issued, rejoins := f.at, f.address, f.edgeBase, f.plan.Edge.PresharedKey, f.issued, f.rejoins
	ctx, cancel := context.WithCancel(f.ctx)
	defer cancel()
	f.stopRotate = cancel
	f.mu.Unlock()
	next, outcome, err := rotateEdge(ctx, f.ctx, at, island, base, func(key string) {
		f.mu.Lock()
		defer f.mu.Unlock()
		if f.rejoins == rejoins {
			f.keepText(keptPendingEdge, key)
		}
	})
	f.mu.Lock()
	defer f.mu.Unlock()
	f.stopRotate = nil
	if f.stopped() {
		return
	}
	// The edge may have taken the rejoin and the new key in either order, so
	// one more rejoin settles both sides on the base key.
	if f.issued != issued && err == nil && outcome != refused {
		go f.rejoin("the edge took a new key during a rejoin")
	}
	if f.rejoins != rejoins {
		return
	}
	switch {
	case err != nil:
		f.note("follow", "rotating the edge's key: "+described(err))
	case outcome == confirmed:
		f.rekeyEdge(next)
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
	case outcome == unanswered:
		f.note("follow", "the edge did not confirm the new key: using it, the old one kept as a fallback")
		f.rekeyEdge(next)
		f.rotation = Rotation{Fallback: current, Switched: time.Now()}
	default:
		f.note("follow", "the edge refused to confirm a new key")
		f.keep(keptPendingEdge, nil)
	}
}

type rotated int

const (
	refused rotated = iota
	confirmed
	unanswered
)

func rotateEdge(ctx, stopped context.Context, at *Deployment, island, base string, aside func(string)) (string, rotated, error) {
	conn, err := islandConn(at, island, base)
	if err != nil {
		return "", refused, err
	}
	defer conn.Close()
	client := pb.NewIslandClient(conn)
	key, public, err := MlKemKeyPair()
	if err != nil {
		return "", refused, err
	}
	asking, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	response, err := client.Rotate(asking, &pb.RotateRequest{KemPublicKey: public})
	if err != nil {
		return "", refused, err
	}
	secret, err := Decapsulate(key, response.GetKemCiphertext())
	if err != nil {
		return "", refused, err
	}
	next, err := RotatedFrom(secret, base)
	if err != nil {
		return "", refused, err
	}
	aside(next)
	if ctx.Err() != nil {
		return "", refused, ctx.Err()
	}
	// Once asked to confirm, the edge may be on the new key: a rejoin no longer
	// ends the call, only stopping does.
	confirming, cancel := context.WithTimeout(stopped, 15*time.Second)
	defer cancel()
	_, err = client.Confirm(confirming, &pb.ConfirmRequest{Rotation: response.GetRotation()})
	switch {
	case err == nil:
		return next, confirmed, nil
	case transient[status.Code(err)]:
		return next, unanswered, nil
	}
	return "", refused, nil
}

// rejoin puts the edge link back on its base key, the edge first
// (lib/follow/wake.dart); a failure waits for the next event.
func (f *Follower) rejoin(why string) {
	f.mu.Lock()
	if !f.member || f.at == nil || f.own == "" || f.stopped() {
		f.mu.Unlock()
		return
	}
	// The edge takes each second once per member, so two rejoins in one second
	// are issued on two.
	f.issued = max(time.Now().Unix(), f.issued+1)
	at, own, base, issued := f.at, f.own, f.edgeBase, f.issued
	f.rejoining++
	if f.stopRotate != nil {
		f.stopRotate()
	}
	f.mu.Unlock()
	err := rejoinEdge(f.ctx, at, own, base, issued)
	f.mu.Lock()
	defer f.mu.Unlock()
	f.rejoining--
	switch {
	case f.stopped():
	case err != nil:
		f.note("follow", why+": the edge was not rejoined: "+described(err)+"; again on the next event")
	case f.own == own && f.edgeBase == base:
		f.rejoins++
		f.rekeyEdge(base)
		f.keep(keptPendingEdge, nil)
		f.rotation = Rotation{}
		f.note("follow", why+": rejoined the edge on the base key")
		f.reopenMembers()
	}
}

func rejoinEdge(stopped context.Context, at *Deployment, own, base string, issued int64) error {
	conn, err := grpc.NewClient(target(at.Host, at.Port),
		grpc.WithTransportCredentials(pinnedTLS(at.Certificate)),
		grpc.WithContextDialer(publicDial))
	if err != nil {
		return err
	}
	defer conn.Close()
	ctx, cancel := context.WithTimeout(stopped, 10*time.Second)
	defer cancel()
	_, err = pb.NewEnrolmentClient(conn).Rejoin(ctx, &pb.RejoinRequest{PublicKey: own, IssuedUnix: issued, Proof: RejoinProof(base, own, issued)})
	return err
}
