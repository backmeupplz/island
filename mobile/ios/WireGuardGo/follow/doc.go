// Package follow keeps an iOS member on its island from inside the packet
// tunnel extension: the same pairing, key rotation, directory and roster
// following the Flutter app does on the other platforms (mobile/lib/follow),
// ported to Go because iOS suspends the app but keeps the extension running.
package follow
