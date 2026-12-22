package follow

import "time"

// Rotation is the edge key's fallback state (lib/follow/model/rotation.dart).
type Rotation struct {
	Fallback string
	Switched time.Time
}

const (
	// Key freshness (docs/reactive.md, clock 2): a policy, never a way to
	// notice anything.
	rotationEvery = 2 * time.Minute
	// Each chain's one backstop (docs/reactive.md, clock 5).
	backstop = time.Minute
)

// homeRetryAfter is home's pairing ladder (docs/reactive.md, clock 7).
func homeRetryAfter(failed int) time.Duration {
	if failed > 4 {
		return time.Minute
	}
	return 5 * time.Second << (failed - 1)
}

// Heard says the edge answered on the key switched to.
func (r Rotation) Heard(handshake int64) bool {
	return r.Fallback != "" && !r.Switched.IsZero() && time.UnixMilli(handshake).After(r.Switched)
}
