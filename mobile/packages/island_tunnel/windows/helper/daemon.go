package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/netip"
	"slices"
	"strings"
	"sync"
	"time"
)

const (
	lookEvery       = 5 * time.Second
	restoreBackstop = 60 * time.Second
	ageEvery        = 60 * time.Second
	watcherBacklog  = 1024
)

type caller struct {
	user    string
	session uint32
}

type tunnel interface {
	present() bool
	apply(edge netip.AddrPort, previous, next *quick) error
	takeDown() error
	handshakes() (map[wireKey]int64, error)
	resolve(servers []netip.Addr) error
}

type applied struct {
	text    string
	config  *quick
	edge    netip.AddrPort
	trimmed bool
	owner   string
}

type watcher struct {
	user   string
	events chan fields
}

type daemon struct {
	tunnel      tunnel
	state       *state
	consent     func(asking caller, reason string) error
	journal     func(text string)
	forgetAfter time.Duration
	kems        kems
	nudged      chan struct{}

	guard     sync.Mutex
	applied   *applied
	failure   any
	links     map[wireKey]bool
	handshook map[wireKey]int64
	resolving []netip.Addr
	aged      time.Time
	retry     time.Time
	shown     string

	pushing  sync.Mutex
	watchers map[*watcher]bool
	heard    time.Time
}

func newDaemon(through tunnel, kept *state, consent func(caller, string) error, journal func(string), forgetAfter time.Duration) *daemon {
	return &daemon{
		tunnel:      through,
		state:       kept,
		consent:     consent,
		journal:     journal,
		forgetAfter: forgetAfter,
		nudged:      make(chan struct{}, 1),
		watchers:    map[*watcher]bool{},
		heard:       time.Now(),
	}
}

func (served *daemon) speak() {
	served.pushing.Lock()
	served.heard = time.Now()
	served.pushing.Unlock()
}

func (served *daemon) nudge() {
	select {
	case served.nudged <- struct{}{}:
	default:
	}
}

func (served *daemon) push(user string, event string, given fields) {
	message := fields{"event": event}
	for key, value := range given {
		message[key] = value
	}
	served.pushing.Lock()
	defer served.pushing.Unlock()
	for each := range served.watchers {
		if user != "" && user != each.user {
			continue
		}
		select {
		case each.events <- message:
		default:
			delete(served.watchers, each)
			close(each.events)
		}
	}
}

func (served *daemon) note(user, category string, failed bool, message string) {
	each := entry{user: user, origin: "tunnel", category: category, failed: failed, message: message}
	if failed {
		served.journal(category + ": " + message)
	}
	line, err := served.state.record(each)
	if err != nil {
		served.journal("the log cannot be written: " + err.Error())
	}
	served.push(user, "log", fields{"line": line})
}

func (served *daemon) talk(connection io.ReadWriteCloser, identify func() (caller, error)) {
	defer connection.Close()
	var asking caller
	for {
		body, err := readFrame(connection)
		if err != nil {
			return
		}
		if asking.user == "" {
			if asking, err = identify(); err != nil {
				served.journal("a caller cannot be identified: " + err.Error())
				return
			}
		}
		served.speak()
		asked, err := decodeRequest(body)
		if err == nil && asked.Call == "watch" {
			served.watch(connection, asking)
			return
		}
		var answer fields
		if err == nil {
			answer, err = served.answer(asking, asked)
		}
		if err != nil {
			answer = failed(err)
		}
		if asked.Call == "apply" || asked.Call == "down" || asked.Call == "setWanted" {
			served.announce()
		}
		if writeFrame(connection, answer) != nil {
			return
		}
	}
}

func (served *daemon) answer(asking caller, asked request) (fields, error) {
	done := reply("done", nil)
	switch asked.Call {
	case "apply":
		return served.apply(asking, asked.Config, asked.Edge)
	case "down":
		return done, served.down(asking)
	case "wanted":
		return reply("wanted", fields{"on": served.state.wanted(asking.user)}), nil
	case "setWanted":
		return done, served.choose(asking, asked.On)
	case "state":
		served.guard.Lock()
		defer served.guard.Unlock()
		return reply("state", fields{"state": served.current()}), nil
	case "log":
		_, err := served.state.record(entry{user: asking.user, origin: "app", category: asked.Category, failed: asked.Error, message: asked.Message})
		return done, err
	case "readLog":
		return reply("log", fields{"text": served.state.readLog(asking.user)}), nil
	case "lastError":
		served.guard.Lock()
		defer served.guard.Unlock()
		return reply("lastError", fields{"error": served.failure}), nil
	case "running":
		return reply("digest", fields{"digest": served.digest()}), nil
	case "handshakes":
		return served.handshakes(), nil
	case "keyPair":
		return madeKeyPair()
	case "publicKey":
		return publicOf(asked.Private)
	case "x25519":
		return agreed(asked.Private, asked.Peer)
	case "kemKeyPair":
		return served.kems.make(asking.user)
	case "kemEncapsulate":
		return sealedTo(asked.Public)
	case "kemDecapsulate":
		return served.kems.open(asking.user, asked.Handle, asked.Ciphertext)
	case "lockPublic":
		return served.state.lockPublic(asking.user)
	case "lockCreate":
		return served.state.lockCreate(asking.user)
	case "lockSign":
		return served.lockSign(asking, asked.signed, asked.Reason)
	case "lockVerify":
		valid := verified(pair{asked.Ed25519Public, asked.MlDsaPublic}, asked.signed, pair{asked.Ed25519Signature, asked.MlDsaSignature})
		return reply("valid", fields{"valid": valid}), nil
	case "lockPublicFromSeeds":
		key, err := lockFromSeeds(asked.Seeds)
		if err != nil {
			return nil, err
		}
		return reply("lock", fields{"lock": key.public()}), nil
	case "lockSignWithSeeds":
		key, err := lockFromSeeds(asked.Seeds)
		if err != nil {
			return nil, err
		}
		return key.sign(asked.signed)
	case "secretRead":
		return served.state.secretRead(asking.user, asked.Key)
	case "secretWrite":
		return done, served.state.secretWrite(asking.user, asked.Key, asked.Value)
	case "secretDelete":
		return done, served.state.secretDelete(asking.user, asked.Key)
	}
	return nil, problem{badRequest, "no such call: " + asked.Call}
}

func (served *daemon) lockSign(asking caller, message []byte, reason string) (fields, error) {
	if strings.TrimSpace(reason) == "" {
		return nil, problem{lockProblem, "lockSign needs a message and a reason"}
	}
	key, err := served.state.lockKey(asking.user)
	if err != nil {
		return nil, err
	}
	if err := served.consent(asking, reason); err != nil {
		return nil, problem{cancelled, err.Error()}
	}
	return key.sign(message)
}

func (served *daemon) apply(asking caller, text, edgeText string) (fields, error) {
	if edgeText == "" {
		return nil, problem{tunnelProblem, "the tunnel does not start without the edge's address"}
	}
	edge, err := parseEdge(edgeText)
	if err != nil {
		return nil, err
	}
	served.guard.Lock()
	defer served.guard.Unlock()
	if !served.state.wanted(asking.user) {
		served.note(asking.user, "follow", false, "not starting the tunnel: the owner turned island off")
		return reply("applied", fields{"started": false}), nil
	}
	var before *quick
	if served.applied != nil && served.tunnel.present() {
		before = served.applied.config
	}
	next, err := parseQuick(text)
	if err == nil {
		err = served.tunnel.apply(edge, before, next)
	}
	if err != nil {
		served.note(asking.user, "tunnel", true, "applying failed: "+err.Error())
		served.failure = err.Error()
		return nil, err
	}
	if before != nil {
		served.note(asking.user, "tunnel", false, "applied in place: "+before.changes(next, edge.Addr()))
	} else {
		served.note(asking.user, "tunnel", false, "started: "+next.started(edge.Addr())+"; DNS stays with the network until home answers")
	}
	served.retry, served.failure = time.Time{}, nil
	served.applied = &applied{text: text, config: next, edge: edge, owner: asking.user}
	return reply("applied", fields{"started": true}), nil
}

func (served *daemon) down(asking caller) error {
	served.guard.Lock()
	defer served.guard.Unlock()
	if served.applied != nil || served.tunnel.present() {
		served.note(asking.user, "tunnel", false, "stop: asked by the app")
	}
	served.applied = nil
	served.forget()
	return served.tunnel.takeDown()
}

func (served *daemon) stop() {
	served.guard.Lock()
	defer served.guard.Unlock()
	served.applied = nil
	served.forget()
	if err := served.tunnel.takeDown(); err != nil {
		served.journal("the tunnel cannot be taken down: " + err.Error())
	}
}

func (served *daemon) choose(asking caller, on bool) error {
	before := served.state.wanted(asking.user)
	if err := served.state.setWanted(asking.user, on); err != nil {
		return err
	}
	if before != on {
		turned := "turned off by the owner"
		if on {
			turned = "turned on by the owner"
		}
		served.note(asking.user, "follow", false, turned)
	}
	return nil
}

func (served *daemon) digest() any {
	served.guard.Lock()
	defer served.guard.Unlock()
	if served.applied == nil || served.applied.trimmed || !served.tunnel.present() {
		return nil
	}
	sum := sha256.Sum256([]byte(served.applied.text))
	return hex.EncodeToString(sum[:])
}

func (served *daemon) handshakes() fields {
	served.guard.Lock()
	defer served.guard.Unlock()
	seen := map[string]int64{}
	if heard, err := served.tunnel.handshakes(); err == nil {
		for key, at := range heard {
			seen[key.String()] = at * 1000
		}
	}
	return reply("handshakes", fields{"handshakes": seen})
}

func (served *daemon) current() string {
	switch {
	case served.tunnel.present():
		return "connected"
	case served.applied != nil && served.state.wanted(served.applied.owner):
		return "connecting"
	default:
		return "disconnected"
	}
}

func (served *daemon) announce() {
	served.guard.Lock()
	defer served.guard.Unlock()
	served.tell()
}

func (served *daemon) tell() {
	if now := served.current(); now != served.shown {
		served.shown = now
		served.push("", "state", fields{"state": now})
	}
}

func (served *daemon) watch(connection io.ReadWriteCloser, asking caller) {
	served.guard.Lock()
	opening := []fields{reply("watching", nil), {"event": "state", "state": served.current()}}
	if served.applied != nil && served.applied.owner == asking.user {
		for key, at := range served.handshook {
			opening = append(opening, fields{"event": "link", "key": key.String(), "handshake": at})
		}
	}
	watching := &watcher{user: asking.user, events: make(chan fields, watcherBacklog)}
	served.pushing.Lock()
	served.watchers[watching] = true
	served.pushing.Unlock()
	served.guard.Unlock()
	defer func() {
		served.pushing.Lock()
		delete(served.watchers, watching)
		served.heard = time.Now()
		served.pushing.Unlock()
	}()
	closed := make(chan struct{})
	go func() {
		io.Copy(io.Discard, connection)
		close(closed)
	}()
	for _, message := range opening {
		if writeFrame(connection, message) != nil {
			return
		}
	}
	for {
		select {
		case message, open := <-watching.events:
			if !open || writeFrame(connection, message) != nil {
				return
			}
		case <-closed:
			return
		}
	}
}

func (served *daemon) woke(why string) {
	served.journal(why + ": telling the app")
	served.push("", "wake", nil)
	served.changed()
}

func (served *daemon) changed() {
	served.guard.Lock()
	served.retry = time.Time{}
	served.guard.Unlock()
	served.nudge()
}

func (served *daemon) monitor(stopped <-chan struct{}) {
	sample := time.NewTicker(lookEvery)
	liveness := time.NewTicker(min(time.Minute, served.forgetAfter))
	defer sample.Stop()
	defer liveness.Stop()
	for {
		served.guard.Lock()
		served.tell()
		served.look()
		served.tell()
		served.guard.Unlock()
		select {
		case <-sample.C:
		case <-served.nudged:
		case <-liveness.C:
			served.forgetNeighbours()
		case <-stopped:
			return
		}
	}
}

func (served *daemon) look() {
	switch {
	case served.applied == nil:
		served.forget()
	case !served.tunnel.present():
		served.restore()
	default:
		served.retry = time.Time{}
		served.watchLinks()
	}
}

func (served *daemon) forget() {
	served.links, served.handshook = nil, nil
	if served.resolving == nil {
		return
	}
	if err := served.tunnel.resolve(nil); err != nil {
		served.journal("DNS cannot be handed back to the network: " + err.Error())
		return
	}
	served.resolving = nil
}

func (served *daemon) restore() {
	served.forget()
	each := served.applied
	if !served.state.wanted(each.owner) || time.Now().Before(served.retry) {
		return
	}
	served.note(each.owner, "tunnel", false, "the tunnel's interface is gone while island is on: starting it again")
	if err := served.tunnel.apply(each.edge, nil, each.config); err != nil {
		served.failure = err.Error()
		served.retry = time.Now().Add(restoreBackstop)
		served.note(each.owner, "tunnel", true, fmt.Sprintf("starting again failed, again on the next network event or in %.0f s: %s", restoreBackstop.Seconds(), err))
		return
	}
	served.note(each.owner, "tunnel", false, "started again: "+each.config.started(each.edge.Addr())+"; DNS stays with the network until home answers")
	served.retry, served.failure = time.Time{}, nil
}

func (served *daemon) watchLinks() {
	heard, err := served.tunnel.handshakes()
	if err != nil {
		return
	}
	each := served.applied
	now := time.Now().Unix()
	links, handshook := map[wireKey]bool{}, map[wireKey]int64{}
	var ages []string
	for _, peer := range each.config.peers {
		at := heard[peer.public]
		living := alive(now, at)
		name := each.config.named(each.edge.Addr(), peer)
		before, known := served.links[peer.public]
		told, shown := served.handshook[peer.public]
		flipped := before != living && (known || living)
		if flipped {
			word := "silent"
			if living {
				word = "alive"
			}
			served.note(each.owner, "tunnel", false, fmt.Sprintf("%s is %s: last handshake %s", name, word, age(now, at)))
		}
		if flipped || !shown || told != at {
			served.push(each.owner, "link", fields{"key": peer.public.String(), "handshake": at})
		}
		links[peer.public], handshook[peer.public] = living, at
		ages = append(ages, name+" "+age(now, at))
	}
	served.links, served.handshook = links, handshook
	onHome := served.resolving != nil && slices.Equal(served.resolving, each.config.dns)
	if time.Since(served.aged) >= ageEvery {
		served.aged = time.Now()
		names := "from the network"
		if onHome {
			names = "through home"
		}
		served.note(each.owner, "tunnel", false, "handshakes: "+strings.Join(ages, ", ")+"; DNS "+names)
	}
	home := each.config.home()
	if home == nil {
		served.forgetResolver(each.owner, "no home")
		return
	}
	since := age(now, heard[home.public])
	switch {
	case !links[home.public]:
		served.forgetResolver(each.owner, since)
	case !onHome:
		if err := served.tunnel.resolve(each.config.dns); err != nil {
			served.note(each.owner, "tunnel", true, "DNS could not switch to home: "+err.Error())
			return
		}
		served.resolving = each.config.dns
		served.note(each.owner, "tunnel", false, "DNS through home's resolver: home's last handshake "+since)
	}
}

func (served *daemon) forgetResolver(owner, since string) {
	if served.resolving == nil {
		return
	}
	if err := served.tunnel.resolve(nil); err != nil {
		served.note(owner, "tunnel", true, "DNS could not switch to the network: "+err.Error())
		return
	}
	served.resolving = nil
	served.note(owner, "tunnel", false, "DNS from the network: home's last handshake "+since+", island names do not resolve until home is back")
}

func (served *daemon) forgetNeighbours() {
	served.pushing.Lock()
	quiet := len(served.watchers) == 0 && time.Since(served.heard) > served.forgetAfter
	served.pushing.Unlock()
	served.guard.Lock()
	defer served.guard.Unlock()
	each := served.applied
	if !quiet || each == nil || each.trimmed || len(each.config.peers) <= 2 || !served.tunnel.present() {
		return
	}
	alone := each.config.kept(2)
	if err := served.tunnel.apply(each.edge, each.config, alone); err != nil {
		served.note(each.owner, "watchdog", true, "the neighbours could not be dropped: "+err.Error())
		return
	}
	served.note(each.owner, "watchdog", false, fmt.Sprintf("the app has not spoken for five minutes: keeping only home and the edge, dropping %d neighbours", len(each.config.peers)-2))
	served.applied = &applied{text: each.text, config: alone, edge: each.edge, trimmed: true, owner: each.owner}
}
