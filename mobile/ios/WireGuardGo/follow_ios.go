package main

// #include <stdlib.h>
// typedef char *(*island_host_fn)(void *context, int kind, const char *first, const char *second);
// static char *callHost(void *fn, void *context, int kind, const char *first, const char *second)
// {
// 	return ((island_host_fn)fn)(context, kind, first, second);
// }
import "C"

import (
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"strconv"
	"strings"
	"sync"
	"unsafe"

	"island/follow"
)

// What the follower asks of the extension, as the kind passed to its host
// function (IslandFollow.h).
const (
	hostKeep = iota
	hostApply
	hostStatus
	hostLog
	hostLogError
	hostKept
)

type cHost struct {
	fn      unsafe.Pointer
	context unsafe.Pointer
}

// call hands the extension one request; only hostKept answers, with a
// malloc'd string this frees.
func (h cHost) call(kind int, first string, second *string) string {
	one := C.CString(first)
	defer C.free(unsafe.Pointer(one))
	var two *C.char
	if second != nil {
		two = C.CString(*second)
		defer C.free(unsafe.Pointer(two))
	}
	answer := C.callHost(h.fn, h.context, C.int(kind), one, two)
	if answer == nil {
		return ""
	}
	defer C.free(unsafe.Pointer(answer))
	return C.GoString(answer)
}

func (h cHost) Kept() map[string]string {
	found := map[string]string{}
	_ = json.Unmarshal([]byte(h.call(hostKept, "", nil)), &found)
	return found
}

func (h cHost) Keep(key string, value *string) { h.call(hostKeep, key, value) }

func (h cHost) Apply(config, edge string) { h.call(hostApply, config, &edge) }

func (h cHost) Status(text string) { h.call(hostStatus, text, nil) }

func (h cHost) Log(category, message string, failed bool) {
	kind := hostLog
	if failed {
		kind = hostLogError
	}
	h.call(kind, category, &message)
}

// handshakes reads each peer's last handshake and the port the tunnel listens
// on from WireGuard's UAPI text.
func handshakes(runtime string) (found map[string]int64, port int) {
	found = map[string]int64{}
	key := ""
	for _, line := range strings.Split(runtime, "\n") {
		name, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		switch name {
		case "listen_port":
			port, _ = strconv.Atoi(value)
		case "public_key":
			raw, err := hex.DecodeString(value)
			key = ""
			if err == nil {
				key = base64.StdEncoding.EncodeToString(raw)
				found[key] = 0
			}
		case "last_handshake_time_sec":
			if seconds, err := strconv.ParseInt(value, 10, 64); err == nil && key != "" {
				found[key] = seconds * 1000
			}
		}
	}
	return found, port
}

var (
	following   *follow.Follower
	followingMu sync.Mutex
)

func kept(text *C.char) map[string]string {
	found := map[string]string{}
	_ = json.Unmarshal([]byte(C.GoString(text)), &found)
	return found
}

//export islandFollowStart
func islandFollowStart(entries *C.char, hostFn, context unsafe.Pointer) {
	followingMu.Lock()
	defer followingMu.Unlock()
	if following != nil {
		following.Stop()
	}
	following = follow.Start(cHost{fn: hostFn, context: context}, kept(entries))
}

//export islandFollowStop
func islandFollowStop() {
	followingMu.Lock()
	defer followingMu.Unlock()
	if following != nil {
		following.Stop()
		following = nil
	}
}

func withFollower(run func(*follow.Follower)) {
	followingMu.Lock()
	current := following
	followingMu.Unlock()
	if current != nil {
		run(current)
	}
}

//export islandFollowReload
func islandFollowReload() {
	withFollower(func(f *follow.Follower) { f.Reload() })
}

// islandFollowApplied says the tunnel took the last configuration.
//
//export islandFollowApplied
func islandFollowApplied() {
	withFollower(func(f *follow.Follower) { f.Applied() })
}

// islandFollowApplyFailed says the last configuration did not reach the tunnel.
//
//export islandFollowApplyFailed
func islandFollowApplyFailed(why *C.char) {
	reason := C.GoString(why)
	withFollower(func(f *follow.Follower) { f.ApplyFailed(reason) })
}

// islandFollowHeard takes the tunnel's UAPI text, or NULL when it has none.
//
//export islandFollowHeard
func islandFollowHeard(runtime *C.char) {
	var read map[string]int64
	port := 0
	if runtime != nil {
		read, port = handshakes(C.GoString(runtime))
	}
	withFollower(func(f *follow.Follower) { f.Heard(read, port) })
}

//export islandFollowWake
func islandFollowWake() {
	withFollower(func(f *follow.Follower) { f.Wake() })
}

//export islandFollowNetwork
func islandFollowNetwork(sites *C.char) {
	var listed []string
	_ = json.Unmarshal([]byte(C.GoString(sites)), &listed)
	if listed == nil {
		listed = []string{}
	}
	withFollower(func(f *follow.Follower) { f.NetworkChanged(listed) })
}

// islandFollowStatus returns the home screen's status as JSON, or NULL; the
// caller frees it.
//
//export islandFollowStatus
func islandFollowStatus() *C.char {
	var text []byte
	withFollower(func(f *follow.Follower) { text = f.Status() })
	if text == nil {
		return nil
	}
	return C.CString(string(text))
}

// islandFollowKept lists the kept entries the follower reads, as a JSON array;
// the caller frees it.
//
//export islandFollowKept
func islandFollowKept() *C.char {
	text, _ := json.Marshal(follow.Kept)
	return C.CString(string(text))
}
