// Package follow keeps an iOS member on its island from inside the packet
// tunnel extension, because iOS suspends the app but keeps the extension
// running. It is mobile/lib/follow, the follower of the other apps, in Go: the
// same pairing, key rotation, directory and roster on the same events and
// clocks (docs/reactive.md). A change to what a follower does lands in both.
package follow
