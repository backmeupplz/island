package follow

import (
	"maps"
	"slices"
	"strconv"
	"strings"
	"time"

	"island/follow/pb"
)

// Side is the hub's or the edge's peer.
type Side struct {
	PublicKey    string
	PresharedKey string
	AllowedIps   []string
	Endpoint     string // "" for none
}

// Fellow is a neighbour or a machine taking part.
type Fellow struct {
	Name         string
	Address      string
	PublicKey    string
	PresharedKey string
	Endpoint     string // "" for none
	Machine      bool
	Candidates   []string
	Trial        *Trial
	LeftAt       time.Time // zero for none
}

func (f Fellow) Reach() string {
	if f.Trial != nil {
		return f.Trial.Chosen()
	}
	return f.Endpoint
}

func (f Fellow) HeardSince(handshake int64) bool {
	return f.LeftAt.IsZero() || time.UnixMilli(handshake).After(f.LeftAt)
}

// Restarted starts the ladder again; left zero clears LeftAt as Dart does.
func (f Fellow) Restarted(own []string, now, left time.Time) Fellow {
	f.Trial = nil
	if ladder := LadderOf(own, f.Endpoint, f.Candidates); ladder != nil {
		f.Trial = &Trial{Ladder: *ladder, Since: now}
	}
	f.LeftAt = left
	return f
}

func (f Fellow) Tried(own []string, handshake int64, now time.Time) Fellow {
	f.Trial = Step(now, handshake, LadderOf(own, f.Endpoint, f.Candidates), f.Trial)
	return f
}

// Plan is what the tunnel is set to (lib/island/model/plan.dart). It is a
// value: methods return a new Plan and never change a slice or map they
// share with the old one, so callers can keep old plans.
type Plan struct {
	PrivateKey  string
	Address     string
	Prefix      int
	DNS         string
	Hub         Side
	Edge        Side
	Neighbours  []Fellow
	Direct      map[string]bool
	HubFresh    bool
	HubSeen     bool
	Heard       map[string]int64
	HomeHeard   map[string]int64
	Services    []Served
	HubName     string // "" for none
	Listed      map[string]bool
	ListedFresh bool
	LocatedAt   time.Time // zero for none
	Locals      []string
	HubLocals   []string
	HubLocal    string            // "" for none
	HubSince    time.Time         // zero for none
	HubListedAt time.Time         // when home signed HubLocals; zero for never
	UpAt        time.Time         // when the tunnel came up
	HubSilent   map[string]string // home's addresses that gave no answer, with the networks they were tried on
	HubBack     time.Time         // when home's public endpoint was taken again; zero for none
	OwnListed   []string          // nil until home first lists this device
	OwnSeen     string            // "" for none
	Start       string
	Starts      map[string]string
}

const (
	PlanFreshFor    = 180 * time.Second
	PlanListedFor   = 5 * time.Minute
	PlanHubLocalFor = 150 * time.Second
	PlanKeptFor     = 30 * 24 * time.Hour
)

func EndpointOf(host string, port int) string {
	if strings.Contains(host, ":") {
		return "[" + host + "]:" + strconv.Itoa(port)
	}
	return host + ":" + strconv.Itoa(port)
}

// EndpointFrom is EndpointOf for an address and a valid port, else "".
func EndpointFrom(host string, port int) string {
	if !tryParseAddress(host).IsValid() || port < 1 || port > 65535 {
		return ""
	}
	return EndpointOf(host, port)
}

func (p Plan) MovedHub(endpoint string) Plan {
	p.Hub.Endpoint = endpoint
	return p
}

func (p Plan) HubReach() string {
	if p.HubLocal != "" {
		return p.HubLocal
	}
	return p.Hub.Endpoint
}

// under names the networks this device reaches candidate on.
func (p Plan) under(candidate string) string {
	return strings.Join(slices.Sorted(maps.Keys(Networks(p.Locals, candidate))), ",")
}

func (p Plan) HubChosen(now time.Time) Plan {
	silent := map[string]string{}
	for candidate, was := range p.HubSilent {
		if slices.Contains(p.HubLocals, candidate) && was == p.under(candidate) {
			silent[candidate] = was
		}
	}
	kept := p
	kept.HubSilent = silent
	if p.HubLocal != "" && (!slices.Contains(p.HubLocals, p.HubLocal) || !Reaches(Addresses(p.Locals), p.HubLocal)) {
		kept.HubLocal, kept.HubSince = "", time.Time{}
	}
	if kept.HubLocal != "" || !(kept.hubListedFresh(now) || kept.hubKeptUsable(now) && kept.hubQuiet(now)) {
		return kept
	}
	if near := kept.hubReachable(); len(near) > 0 {
		kept.HubLocal, kept.HubSince = near[0], now
	}
	return kept
}

func (p Plan) hubListedFresh(now time.Time) bool {
	return p.HubListedAt.IsZero() || now.Sub(p.HubListedAt) < PlanListedFor
}

func (p Plan) hubKeptUsable(now time.Time) bool {
	return !p.HubListedAt.IsZero() && now.Sub(p.HubListedAt) <= PlanKeptFor
}

// hubQuietFrom is home's last handshake, or when the tunnel came up; zero
// before either.
func (p Plan) hubQuietFrom() time.Time {
	if last := p.Heard[p.Hub.PublicKey]; last > 0 {
		return time.UnixMilli(last)
	}
	return p.UpAt
}

func (p Plan) hubQuiet(now time.Time) bool {
	from := p.hubQuietFrom()
	return !from.IsZero() && now.Sub(from) >= PlanFreshFor
}

func (p Plan) hubReachable() []string {
	mine := Addresses(p.Locals)
	var near []string
	for _, candidate := range p.HubLocals {
		_, silent := p.HubSilent[candidate]
		if Reaches(mine, candidate) && !slices.Contains(mine, EndpointHost(candidate)) && !silent {
			near = append(near, candidate)
		}
	}
	return near
}

// hubDue is when home's kept candidates may be tried; zero for never.
func (p Plan) hubDue(now time.Time) time.Time {
	if from := p.hubQuietFrom(); p.HubLocal == "" && !p.hubListedFresh(now) && p.hubKeptUsable(now) && len(p.hubReachable()) > 0 && !from.IsZero() {
		return from.Add(PlanFreshFor)
	}
	return time.Time{}
}

func (p Plan) CameUp(now time.Time) Plan {
	p.UpAt = now
	return p
}

// KeptHub is home's last local candidates (lib/island/model/kept_hub.dart),
// kept as the app keeps them.
type KeptHub struct {
	ListedAt   time.Time `json:"listedAt"`
	Candidates []string  `json:"candidates"`
}

func (p Plan) Remembered(kept *KeptHub) Plan {
	if kept != nil && (p.HubListedAt.IsZero() || kept.ListedAt.After(p.HubListedAt)) {
		p.HubLocals, p.HubListedAt = kept.Candidates, kept.ListedAt
	}
	return p
}

// HubKept is what to keep of home's candidates; nil until home listed any.
func (p Plan) HubKept() *KeptHub {
	if p.HubListedAt.IsZero() {
		return nil
	}
	return &KeptHub{ListedAt: p.HubListedAt.UTC(), Candidates: p.HubLocals}
}

func (p Plan) hubLastKnown() string {
	if p.HubLocal == "" || p.HubSince.IsZero() || p.HubListedAt.IsZero() || p.HubSince.Before(p.HubListedAt.Add(PlanListedFor)) {
		return ""
	}
	return "home silent for " + strconv.Itoa(int(PlanFreshFor.Seconds())) + " s: trying home's last known address " +
		p.HubLocal + " (listed " + ago(p.HubSince.Sub(p.HubListedAt)) + ")"
}

func (p Plan) hubLeft(now time.Time) Plan {
	silent := maps.Clone(p.HubSilent)
	if silent == nil {
		silent = map[string]string{}
	}
	silent[p.HubLocal] = p.under(p.HubLocal)
	p.HubLocal, p.HubSince, p.HubSilent, p.HubBack = "", time.Time{}, silent, now
	return p
}

// hubHeard leaves home's local address when home does not answer on it, and
// tries the ones it left again once home's public endpoint is silent too.
func (p Plan) hubHeard(millis int64, now time.Time) Plan {
	if p.HubLocal != "" {
		if !p.hubAnswered(millis, now) {
			return p.hubLeft(now)
		}
		return p
	}
	last := time.UnixMilli(millis)
	if last.Before(p.HubBack) {
		last = p.HubBack
	}
	switch {
	case !p.HubBack.IsZero() && len(p.HubSilent) > 0 && now.Sub(last) >= PlanFreshFor:
		p.HubSilent, p.HubBack = nil, time.Time{}
		return p.HubChosen(now)
	case !p.hubListedFresh(now):
		return p.HubChosen(now)
	}
	return p
}

// Unheard is the plan when the tunnel gives no reading of its handshakes.
func (p Plan) Unheard(now time.Time) Plan {
	if p.HubLocal != "" && !p.hubAnswered(p.Heard[p.Hub.PublicKey], now) {
		return p.hubLeft(now)
	}
	return p
}

// LadderDue is when the next rung is due, home's kept address included; zero
// for never.
func (p Plan) LadderDue(now time.Time) time.Time {
	soonest := p.hubDue(now)
	for _, fellow := range p.Neighbours {
		if !WireGuardKey(fellow.PresharedKey) || fellow.Trial == nil || fresh(p.Heard[fellow.PublicKey], now) {
			continue
		}
		if due := fellow.Trial.Due(); !due.IsZero() && (soonest.IsZero() || due.Before(soonest)) {
			soonest = due
		}
	}
	return soonest
}

// ago is how long ago in words, in whole days, hours or minutes.
func ago(age time.Duration) string {
	count, unit := int(age.Minutes()), "minute"
	if hours := int(age.Hours()); hours >= 24 {
		count, unit = hours/24, "day"
	} else if hours > 0 {
		count, unit = hours, "hour"
	}
	if count != 1 {
		unit += "s"
	}
	return strconv.Itoa(count) + " " + unit + " ago"
}

func (p Plan) ListenPort() int {
	parts := strings.Split(p.Address, ".")
	last, _ := tryParseInt(parts[len(parts)-1])
	return 51820 + last
}

// StartedAgain names the neighbours whose start token replaces one home
// already listed.
func (p Plan) StartedAgain(seen *Located) map[string]bool {
	again := map[string]bool{}
	for key, value := range seen.Starts {
		if was := p.Starts[key]; value != "" && was != "" && was != value {
			again[key] = true
		}
	}
	return again
}

// FirstStarted names the neighbours home lists with their first start token:
// they may have started again before they ever reported, so they get a fresh
// pair, but no direct link is dropped for it.
func (p Plan) FirstStarted(seen *Located) map[string]bool {
	first := map[string]bool{}
	for key, value := range seen.Starts {
		if was, ok := p.Starts[key]; value != "" && ok && was == "" {
			first[key] = true
		}
	}
	return first
}

// Located takes in home's directory; own is this device's key, "" for none.
func (p Plan) Located(seen *Located, machines []MachinePin, kept map[string]string, own string) Plan {
	moved := p
	if seen.Hub != nil {
		moved = p.MovedHub(*seen.Hub)
	}
	local := seen.Candidates
	var ownCandidates []string
	if own != "" && local != nil {
		ownCandidates = append([]string{}, local[own]...)
	}
	ownEndpoint := ""
	if own != "" {
		ownEndpoint = seen.Endpoints[own]
	}
	itself := ownCandidates != nil && p.OwnListed != nil && !sameSet(p.OwnListed, ownCandidates) ||
		Roamed(p.OwnSeen, ownEndpoint)
	known := map[string]Fellow{}
	for _, fellow := range p.Neighbours {
		known[fellow.PublicKey] = fellow
	}
	var after []Fellow
	for _, fellow := range p.Neighbours {
		if fellow.Machine {
			continue
		}
		// A member keeps the last candidates it was shown while none are listed.
		candidates := fellow.Candidates
		if listed := local[fellow.PublicKey]; len(listed) > 0 {
			candidates = append([]string{}, listed...)
		}
		fellow.Endpoint = Observed(seen.Endpoints[fellow.PublicKey], candidates)
		fellow.Candidates = candidates
		after = append(after, fellow)
	}
	var taking []Fellow
	if local == nil {
		for _, fellow := range p.Neighbours {
			if fellow.Machine {
				taking = append(taking, fellow)
			}
		}
	} else {
		for _, pin := range machines {
			if _, ok := seen.Endpoints[pin.PublicKey]; !ok {
				continue
			}
			fellow, ok := known[pin.PublicKey]
			if !ok {
				name := pin.Name
				if name == "" {
					name = "Machine"
				}
				fellow = Fellow{Name: name, Address: pin.Address, PublicKey: pin.PublicKey, PresharedKey: kept[pin.PublicKey], Machine: true}
			}
			candidates := append([]string{}, local[pin.PublicKey]...)
			fellow.Endpoint = Observed(seen.Endpoints[pin.PublicKey], candidates)
			fellow.Candidates = candidates
			taking = append(taking, fellow)
		}
	}
	after = append(after, taking...)
	again := p.StartedAgain(seen)
	shifted := map[string]bool{}
	for _, fellow := range after {
		before, ok := known[fellow.PublicKey]
		if ok && p.Direct[fellow.PublicKey] &&
			(itself || again[fellow.PublicKey] ||
				local != nil && len(before.Candidates) > 0 && !sameSet(before.Candidates, fellow.Candidates) ||
				Roamed(before.Endpoint, fellow.Endpoint)) {
			shifted[fellow.PublicKey] = true
		}
	}
	for index, fellow := range after {
		if shifted[fellow.PublicKey] {
			after[index] = fellow.Restarted(p.Locals, seen.At, seen.At)
		}
	}
	listed := map[string]bool{}
	for key := range seen.Endpoints {
		if local != nil || !slices.ContainsFunc(machines, func(pin MachinePin) bool { return pin.PublicKey == key }) {
			listed[key] = true
		}
	}
	if local == nil {
		for _, fellow := range taking {
			listed[fellow.PublicKey] = true
		}
	}
	next := moved
	next.Neighbours = after
	next.Direct = without(p.Direct, shifted)
	next.Listed = listed
	next.ListedFresh = true
	if ownCandidates != nil {
		next.OwnListed = ownCandidates
	}
	if ownEndpoint != "" {
		next.OwnSeen = ownEndpoint
	}
	if seen.Starts != nil {
		// A member keeps the last token it was shown while none is listed.
		next.Starts = map[string]string{}
		for key, value := range seen.Starts {
			if was, ok := p.Starts[key]; value == "" && ok {
				value = was
			}
			next.Starts[key] = value
		}
	}
	next.LocatedAt = seen.At
	if seen.HomeHeard != nil {
		next.HomeHeard = maps.Clone(seen.HomeHeard)
	}
	if seen.Services != nil {
		next.Services = slices.Clone(seen.Services)
	}
	if seen.HubName != nil {
		next.HubName = *seen.HubName
	}
	if seen.HubCandidates != nil {
		next.HubLocals = slices.Clone(seen.HubCandidates)
		next.HubListedAt = seen.HubListedAt
		if next.HubListedAt.IsZero() {
			next.HubListedAt = seen.At
		}
	}
	return next.HubChosen(seen.At)
}

// Unconfirmed sends a direct neighbour whose pairing failed through home.
func (p Plan) Unconfirmed(key string, now time.Time) Plan {
	if !p.Direct[key] {
		return p
	}
	neighbours := slices.Clone(p.Neighbours)
	for index, fellow := range neighbours {
		if fellow.PublicKey == key {
			neighbours[index] = fellow.Restarted(p.Locals, now, now)
		}
	}
	p.Neighbours = neighbours
	p.Direct = without(p.Direct, map[string]bool{key: true})
	return p
}

func (p Plan) Sited(own []string, at time.Time) Plan {
	p.Locals = own
	return p.HubChosen(at)
}

// Moved is a plan after the device's networks changed, with the names of the
// neighbours that now go through home and those tried locally again.
type Moved struct {
	Plan Plan
	Home []string
	Back []string
}

func (p Plan) Moved(before, own []string, now time.Time) Moved {
	left := func(endpoint string) bool {
		then := Networks(before, endpoint)
		if len(then) == 0 {
			return false
		}
		for network := range Networks(own, endpoint) {
			if then[network] {
				return false
			}
		}
		return true
	}
	joined := func(endpoint string) bool {
		was := Networks(before, endpoint)
		for network := range Networks(own, endpoint) {
			if !was[network] {
				return true
			}
		}
		return false
	}
	gone, back := map[string]bool{}, map[string]bool{}
	for _, fellow := range p.Neighbours {
		if WireGuardKey(fellow.PresharedKey) && left(fellow.Reach()) {
			gone[fellow.PublicKey] = true
		}
	}
	for _, fellow := range p.Neighbours {
		if WireGuardKey(fellow.PresharedKey) && !gone[fellow.PublicKey] &&
			len(Networks(own, fellow.Reach())) == 0 && slices.ContainsFunc(fellow.Candidates, joined) {
			back[fellow.PublicKey] = true
		}
	}
	next := p
	next.Locals = own
	if left(p.HubLocal) {
		next.HubLocal, next.HubSince = "", time.Time{}
	}
	next.Neighbours = make([]Fellow, len(p.Neighbours))
	for index, fellow := range p.Neighbours {
		switch {
		case gone[fellow.PublicKey]:
			fellow = fellow.Restarted(own, now, now)
		case back[fellow.PublicKey]:
			fellow = fellow.Restarted(own, now, time.Time{})
		}
		next.Neighbours[index] = fellow
	}
	next.Direct = without(p.Direct, gone)
	moved := Moved{Plan: next.HubChosen(now), Home: []string{}, Back: []string{}}
	for _, fellow := range p.Neighbours {
		if p.Direct[fellow.PublicKey] && gone[fellow.PublicKey] {
			moved.Home = append(moved.Home, fellow.Name)
		}
		if back[fellow.PublicKey] {
			moved.Back = append(moved.Back, fellow.Name)
		}
	}
	return moved
}

func names(names []string) string {
	if len(names) < 2 {
		return strings.Join(names, "")
	}
	return strings.Join(names[:len(names)-1], ", ") + " and " + names[len(names)-1]
}

func (m Moved) Said() string {
	var parts []string
	if len(m.Home) > 0 {
		verb := "go"
		if len(m.Home) == 1 {
			verb = "goes"
		}
		parts = append(parts, names(m.Home)+" "+verb+" through home")
	}
	if len(m.Back) == 1 {
		parts = append(parts, names(m.Back)+" tries its local address again")
	} else if len(m.Back) > 0 {
		parts = append(parts, names(m.Back)+" try their local addresses again")
	}
	if len(parts) == 0 {
		return "network changed: no direct link depended on it"
	}
	return "network changed: " + strings.Join(parts, "; ")
}

func (p Plan) Repinned(at *Deployment) Plan {
	p.Prefix = at.Prefix
	p.DNS = at.HubAddress
	p.Hub.PublicKey = at.HubKey
	p.Hub.AllowedIps = []string{at.Subnet()}
	p.Edge.PublicKey = at.EdgeKey
	p.Edge.AllowedIps = []string{at.EdgeAddress + "/32"}
	p.Edge.Endpoint = EndpointOf(at.Host, at.EdgePort)
	var neighbours []Fellow
	for _, fellow := range p.Neighbours {
		if !fellow.Machine || slices.ContainsFunc(at.Machines, func(pin MachinePin) bool { return pin.PublicKey == fellow.PublicKey }) {
			neighbours = append(neighbours, fellow)
		}
	}
	p.Neighbours = neighbours
	return p
}

func (p Plan) RekeyedEdge(key string) Plan {
	p.Edge.PresharedKey = key
	return p
}

func (p Plan) RekeyedHub(key string) Plan {
	p.Hub.PresharedKey = key
	return p
}

func (p Plan) RekeyedFellow(publicKey, key string) Plan {
	neighbours := slices.Clone(p.Neighbours)
	for index := range neighbours {
		if neighbours[index].PublicKey == publicKey {
			neighbours[index].PresharedKey = key
		}
	}
	p.Neighbours = neighbours
	return p
}

// Met takes the neighbour list, keeping what is known of each neighbour and
// the machines taking part.
func (p Plan) Met(met []Fellow, kept map[string]string) Plan {
	known := map[string]Fellow{}
	for _, fellow := range p.Neighbours {
		known[fellow.PublicKey] = fellow
	}
	var neighbours []Fellow
	keys := map[string]bool{}
	for _, fellow := range met {
		before, ok := known[fellow.PublicKey]
		if keptKey, has := kept[fellow.PublicKey]; ok && before.PresharedKey != "" {
			fellow.PresharedKey = before.PresharedKey
		} else if has {
			fellow.PresharedKey = keptKey
		}
		if ok && before.Endpoint != "" {
			fellow.Endpoint = before.Endpoint
		}
		if ok {
			fellow.Candidates = before.Candidates
		}
		fellow.Trial, fellow.LeftAt = before.Trial, before.LeftAt
		neighbours = append(neighbours, fellow)
		keys[fellow.PublicKey] = true
	}
	for _, fellow := range p.Neighbours {
		if fellow.Machine {
			neighbours = append(neighbours, fellow)
			keys[fellow.PublicKey] = true
		}
	}
	direct := map[string]bool{}
	for key := range p.Direct {
		if keys[key] {
			direct[key] = true
		}
	}
	p.Neighbours = neighbours
	p.Direct = direct
	return p
}

// Routed takes the tunnel's handshakes, in milliseconds since the epoch.
func (p Plan) Routed(handshakes map[string]int64, now time.Time) Plan {
	hub := handshakes[p.Hub.PublicKey]
	next := p
	next.Neighbours = make([]Fellow, len(p.Neighbours))
	for index, fellow := range p.Neighbours {
		if WireGuardKey(fellow.PresharedKey) {
			fellow = fellow.Tried(p.Locals, handshakes[fellow.PublicKey], now)
		}
		next.Neighbours[index] = fellow
	}
	next.Direct = map[string]bool{}
	for _, neighbour := range p.Paired() {
		handshake := handshakes[neighbour.PublicKey]
		if fresh(handshake, now) && neighbour.HeardSince(handshake) {
			next.Direct[neighbour.PublicKey] = true
		}
	}
	next.HubFresh = fresh(hub, now)
	next.HubSeen = hub > 0
	next.Heard = maps.Clone(handshakes)
	next.ListedFresh = !p.LocatedAt.IsZero() && now.Sub(p.LocatedAt) < PlanListedFor
	return next.hubHeard(hub, now)
}

// Paired are the neighbours with a pair key that home lists now.
func (p Plan) Paired() []Fellow {
	var paired []Fellow
	for _, fellow := range p.Neighbours {
		if WireGuardKey(fellow.PresharedKey) && p.ListedFresh && p.Listed[fellow.PublicKey] {
			paired = append(paired, fellow)
		}
	}
	return paired
}

func (p Plan) hubAnswered(millis int64, now time.Time) bool {
	if p.HubSince.IsZero() || p.HubLocal == "" {
		return true
	}
	if millis > p.HubSince.UnixMilli() {
		return now.Sub(time.UnixMilli(millis)) < PlanHubLocalFor
	}
	return now.Sub(p.HubSince) < TrialTryFor
}

func fresh(millis int64, now time.Time) bool {
	return millis > 0 && now.Sub(time.UnixMilli(millis)) < PlanFreshFor
}

// Config is the wg-quick text for the tunnel.
func (p Plan) Config() string {
	lines := []string{
		"[Interface]",
		"PrivateKey = " + p.PrivateKey,
		"Address = " + p.Address + "/" + strconv.Itoa(p.Prefix),
		"ListenPort = " + strconv.Itoa(p.ListenPort()),
	}
	if p.DNS != "" {
		lines = append(lines, "DNS = "+p.DNS)
	}
	lines = append(lines, peer(p.Hub.PublicKey, p.Hub.PresharedKey, p.Hub.AllowedIps, p.HubReach())...)
	lines = append(lines, peer(p.Edge.PublicKey, p.Edge.PresharedKey, p.Edge.AllowedIps, p.Edge.Endpoint)...)
	for _, neighbour := range p.Paired() {
		var allowed []string
		if p.Direct[neighbour.PublicKey] {
			allowed = []string{neighbour.Address + "/32"}
		}
		lines = append(lines, peer(neighbour.PublicKey, neighbour.PresharedKey, allowed, neighbour.Reach())...)
	}
	return strings.Join(lines, "\n")
}

func peer(key, psk string, allowed []string, endpoint string) []string {
	lines := []string{"", "[Peer]", "PublicKey = " + key}
	if WireGuardKey(psk) {
		lines = append(lines, "PresharedKey = "+psk)
	}
	if len(allowed) > 0 {
		lines = append(lines, "AllowedIPs = "+strings.Join(allowed, ", "))
	}
	if endpoint != "" {
		lines = append(lines, "Endpoint = "+endpoint, "PersistentKeepalive = 25")
	}
	return lines
}

func shortKey(key string) string {
	if len(key) > 8 {
		return key[:8]
	}
	return key
}

// ChangesFrom says what an apply changes, never a key; before nil is the
// first apply.
func (p Plan) ChangesFrom(before *Plan) string {
	paired := p.Paired()
	if before == nil {
		return "home " + shortKey(p.Hub.PublicKey) + ", the edge " + shortKey(p.Edge.PublicKey) +
			" and " + strconv.Itoa(len(paired)) + " neighbours"
	}
	wasKeys, was := byKey(before.Paired())
	nowKeys, now := byKey(paired)
	listed := func(keys []string) string {
		shorts := make([]string, len(keys))
		for index, key := range keys {
			shorts[index] = shortKey(key)
		}
		return strings.Join(shorts, ", ")
	}
	var added, removed, rekeyed, moved []string
	for _, key := range nowKeys {
		if _, ok := was[key]; !ok {
			added = append(added, key)
		}
	}
	for _, key := range wasKeys {
		if _, ok := now[key]; !ok {
			removed = append(removed, key)
		}
	}
	for _, key := range nowKeys {
		if old, ok := was[key]; ok && old.PresharedKey != now[key].PresharedKey {
			rekeyed = append(rekeyed, key)
		}
		if old, ok := was[key]; ok && old.Reach() != now[key].Reach() {
			moved = append(moved, key)
		}
	}
	direct := intersect(p.Direct, now)
	wasDirect := intersect(before.Direct, was)
	var said []string
	if before.PrivateKey != p.PrivateKey {
		said = append(said, "own key changed")
	}
	if before.Address != p.Address {
		said = append(said, "address now "+p.Address)
	}
	if before.Hub.PresharedKey != p.Hub.PresharedKey {
		said = append(said, "home's key changed")
	}
	if before.Edge.PresharedKey != p.Edge.PresharedKey {
		said = append(said, "the edge's key rotated")
	}
	if before.HubReach() != p.HubReach() {
		if known := p.hubLastKnown(); known != "" {
			said = append(said, known)
		} else {
			said = append(said, "home's endpoint now "+orUnknown(p.HubReach()))
		}
	}
	if before.Edge.Endpoint != p.Edge.Endpoint {
		said = append(said, "the edge's endpoint now "+orUnknown(p.Edge.Endpoint))
	}
	if len(added) > 0 {
		said = append(said, strconv.Itoa(len(added))+" neighbours added ("+listed(added)+")")
	}
	if len(removed) > 0 {
		said = append(said, strconv.Itoa(len(removed))+" neighbours removed ("+listed(removed)+")")
	}
	if len(rekeyed) > 0 {
		said = append(said, "keys changed with "+strconv.Itoa(len(rekeyed))+" neighbours ("+listed(rekeyed)+")")
	}
	if len(moved) > 0 {
		said = append(said, strconv.Itoa(len(moved))+" neighbours moved ("+listed(moved)+")")
	}
	if !maps.Equal(direct, wasDirect) {
		said = append(said, "direct with "+strconv.Itoa(len(direct))+" neighbours, was "+strconv.Itoa(len(wasDirect)))
	}
	if len(said) == 0 {
		return "nothing the tunnel sees changed"
	}
	return strings.Join(said, "; ")
}

func orUnknown(endpoint string) string {
	if endpoint == "" {
		return "unknown"
	}
	return endpoint
}

// byKey is Dart's map literal over fellows: keys in first-seen order, the
// last fellow for each key.
func byKey(fellows []Fellow) ([]string, map[string]Fellow) {
	var keys []string
	byKey := map[string]Fellow{}
	for _, fellow := range fellows {
		if _, ok := byKey[fellow.PublicKey]; !ok {
			keys = append(keys, fellow.PublicKey)
		}
		byKey[fellow.PublicKey] = fellow
	}
	return keys, byKey
}

func intersect(set map[string]bool, keys map[string]Fellow) map[string]bool {
	both := map[string]bool{}
	for key := range set {
		if _, ok := keys[key]; ok && set[key] {
			both[key] = true
		}
	}
	return both
}

func without(set, gone map[string]bool) map[string]bool {
	kept := map[string]bool{}
	for key, in := range set {
		if in && !gone[key] {
			kept[key] = true
		}
	}
	return kept
}

func sameSet(left, right []string) bool {
	in := func(list []string) map[string]bool {
		set := map[string]bool{}
		for _, item := range list {
			set[item] = true
		}
		return set
	}
	return maps.Equal(in(left), in(right))
}

// MembershipPlan is the plan an enrolment gives, nil when it is unusable.
func MembershipPlan(m *pb.Membership, privateKey string, at *Deployment) *Plan {
	if !at.InSubnet(m.GetAddress()) || !WireGuardKey(m.GetEdge().GetPresharedKey()) || !WireGuardKey(m.GetHub().GetPresharedKey()) {
		return nil
	}
	return &Plan{
		PrivateKey: privateKey,
		Address:    m.GetAddress(),
		Prefix:     at.Prefix,
		DNS:        at.HubAddress,
		Hub:        Side{PublicKey: at.HubKey, PresharedKey: m.GetHub().GetPresharedKey(), AllowedIps: []string{at.Subnet()}},
		Edge: Side{
			PublicKey:    at.EdgeKey,
			PresharedKey: m.GetEdge().GetPresharedKey(),
			AllowedIps:   []string{at.EdgeAddress + "/32"},
			Endpoint:     EndpointOf(at.Host, at.EdgePort),
		},
	}
}

// NeighbourFellow is the fellow a listed neighbour becomes, nil when it may
// not be one.
func NeighbourFellow(n *pb.Neighbour, roster *pb.Roster, at *Deployment) *Fellow {
	admitted := Admitting(roster, n.GetPublicKey())
	listed := admitted
	if !at.Lockdown() {
		listed = &pb.Admitted{Name: n.GetName(), PublicKey: n.GetPublicKey(), Address: n.GetAddress()}
	}
	if listed == nil || !at.Admissible(listed) || admitted != nil && admitted.GetAddress() != n.GetAddress() {
		return nil
	}
	return &Fellow{Name: listed.GetName(), Address: listed.GetAddress(), PublicKey: listed.GetPublicKey()}
}
