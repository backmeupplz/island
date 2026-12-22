//go:build !darwin

package follow

import "errors"

// The follower runs on iOS only; its tests run anywhere.
func bindTo(int, int) error { return errors.ErrUnsupported }
