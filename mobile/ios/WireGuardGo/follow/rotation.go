package follow

import (
	"slices"
	"time"
)

// Rotation is the edge key's fallback state (lib/follow/model/rotation.dart).
type Rotation struct {
	Fallback string
	Switched time.Time
	Cycle    []string
}

const (
	rotationEvery = 2 * time.Minute
	staleAfter    = 200 * time.Second
)

var retries = []int{5, 10, 20, 40, 60}

func retryAfter(failures int) time.Duration {
	at := min(max(failures, 1), len(retries))
	return time.Duration(retries[at-1]) * time.Second
}

func unixMilli(m int64) time.Time { return time.UnixMilli(m) }

func (r Rotation) Stale(handshake int64, now time.Time) bool {
	return now.Sub(unixMilli(handshake)) >= staleAfter &&
		(r.Switched.IsZero() || now.Sub(r.Switched) >= staleAfter)
}

func (r Rotation) Cycled(current, base string, now time.Time) (string, Rotation) {
	keys := r.Cycle
	if len(keys) == 0 {
		for _, key := range []string{current, r.Fallback, base} {
			if key != "" && !slices.Contains(keys, key) {
				keys = append(keys, key)
			}
		}
	}
	at := slices.Index(keys, current)
	return keys[(at+1)%len(keys)], Rotation{Fallback: r.Fallback, Switched: now, Cycle: keys}
}

func (r Rotation) Heard(handshake int64) bool {
	return r.Fallback != "" && !r.Switched.IsZero() && unixMilli(handshake).After(r.Switched)
}
