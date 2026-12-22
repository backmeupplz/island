package follow

import (
	"net/netip"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Ladder is the order a neighbour's endpoints are tried in
// (lib/island/model/ladder.dart).
type Ladder struct {
	Tries []string
	Rest  string
}

const ladderMost = 8

func (l Ladder) equal(other Ladder) bool {
	return l.Rest == other.Rest && slices.Equal(l.Tries, other.Tries)
}

// LadderOf is Ladder.of; public is "" for none.
func LadderOf(own []string, public string, candidates []string) *Ladder {
	mine := Addresses(own)
	// Dart compares InternetAddress.address, which is the text as given.
	var texts []string
	for _, site := range own {
		if text := firstWord(site); tryParseAddress(text).IsValid() {
			texts = append(texts, text)
		}
	}
	var theirs []string
	for _, candidate := range candidates {
		if text, ok := endpointHostText(candidate); !ok || !slices.Contains(texts, text) {
			theirs = append(theirs, candidate)
		}
	}
	var tries []string
	add := func(endpoint string) {
		if !slices.Contains(tries, endpoint) {
			tries = append(tries, endpoint)
		}
	}
	for _, candidate := range theirs {
		if Reaches(mine, candidate) {
			add(candidate)
		}
	}
	seen := Observed(public, candidates)
	if seen != "" {
		add(seen)
	}
	for _, candidate := range theirs {
		if !Reaches(mine, candidate) && Carries(mine, candidate) {
			add(candidate)
		}
	}
	if len(tries) == 0 {
		return nil
	}
	rest := seen
	if rest == "" {
		rest = tries[0]
	}
	return &Ladder{Tries: tries, Rest: rest}
}

// Observed drops an endpoint home saw on a LAN the neighbour did not report.
func Observed(endpoint string, candidates []string) string {
	if endpoint != "" && endpointLan(endpoint) &&
		!slices.ContainsFunc(candidates, func(candidate string) bool { return endpointSame(endpoint, candidate) }) {
		return ""
	}
	return endpoint
}

func Carries(mine []netip.Addr, endpoint string) bool {
	host := EndpointHost(endpoint)
	if !host.IsValid() || len(mine) == 0 {
		return true
	}
	return slices.ContainsFunc(mine, func(address netip.Addr) bool {
		return address.Is4() == host.Is4() && !addressLoopback(address)
	})
}

func Roamed(before, after string) bool {
	was, now := EndpointHost(before), EndpointHost(after)
	return was.IsValid() && now.IsValid() && !addressPrivate(was) && !addressPrivate(now) && was != now
}

func Addresses(own []string) []netip.Addr {
	var addresses []netip.Addr
	for _, site := range own {
		if address := tryParseAddress(firstWord(site)); address.IsValid() {
			addresses = append(addresses, address)
		}
	}
	return addresses
}

// Networks names each own network the endpoint is near: its subnet and the
// rest of the site's words.
func Networks(own []string, endpoint string) map[string]bool {
	networks := map[string]bool{}
	host := EndpointHost(endpoint)
	if !host.IsValid() {
		return networks
	}
	for _, site := range own {
		words := strings.Split(site, " ")
		if address := tryParseAddress(words[0]); address.IsValid() && addressNear(address, host) {
			networks[addressSubnet(address)+" "+strings.Join(words[1:], " ")] = true
		}
	}
	return networks
}

func Reaches(mine []netip.Addr, endpoint string) bool {
	host := EndpointHost(endpoint)
	return host.IsValid() && slices.ContainsFunc(mine, func(address netip.Addr) bool { return addressNear(address, host) })
}

// Accepted keeps the local candidates outside the island, at most eight, in
// first-seen order.
func Accepted(subnet string, candidates []string) []string {
	parts := strings.Split(subnet, "/")
	island := tryParseAddress(parts[0])
	prefix, ok := tryParseInt(parts[len(parts)-1])
	if !ok {
		prefix = 24
	}
	accepted := []string{}
	for _, candidate := range candidates {
		host := EndpointHost(candidate)
		port, ok := tryParseInt(candidate[strings.LastIndex(candidate, ":")+1:])
		if !ok {
			port = 0
		}
		if host.IsValid() && port > 0 && port <= 65535 && addressLocal(host) &&
			(!island.IsValid() || !addressHolds(island, prefix, host)) &&
			!slices.Contains(accepted, candidate) && len(accepted) < ladderMost {
			accepted = append(accepted, candidate)
		}
	}
	return accepted
}

// Trial is where a neighbour's ladder stands.
type Trial struct {
	Ladder Ladder
	Index  int
	Since  time.Time
	// Backstopped says the exhausted ladder was already walked once more.
	Backstopped bool
}

const (
	// One rung's bounded handshake attempt: it ends an attempt, it never
	// schedules one.
	TrialTryFor = 10 * time.Second
	// The ladder's one backstop: an exhausted ladder rests on its last rung
	// until an event starts it again, and only if none comes is it walked once
	// more after this.
	TrialRestFor  = 2 * time.Minute
	TrialFreshFor = 180 * time.Second
)

// Due is when the trial moves on by itself; zero for never.
func (t Trial) Due() time.Time {
	switch {
	case t.Index < len(t.Ladder.Tries):
		return t.Since.Add(TrialTryFor)
	case t.Backstopped:
		return time.Time{}
	}
	return t.Since.Add(TrialRestFor)
}

func (t Trial) Chosen() string {
	if t.Index < len(t.Ladder.Tries) {
		return t.Ladder.Tries[t.Index]
	}
	return t.Ladder.Rest
}

// Step keeps an answered trial, moves an unanswered one on, or starts one.
func Step(now time.Time, handshake int64, wanted *Ladder, previous *Trial) *Trial {
	answered := handshake > 0 && now.Sub(time.UnixMilli(handshake)) < TrialFreshFor
	switch {
	case wanted == nil:
		return nil
	case answered:
		return previous
	case previous != nil && previous.Ladder.equal(*wanted):
		return previous.onward(now)
	}
	return &Trial{Ladder: *wanted, Since: now}
}

func (t *Trial) onward(now time.Time) *Trial {
	waited := now.Sub(t.Since)
	if t.Index >= len(t.Ladder.Tries) {
		if waited >= TrialRestFor && !t.Backstopped {
			return &Trial{Ladder: t.Ladder, Since: now, Backstopped: true}
		}
		return t
	}
	if waited >= TrialTryFor {
		return &Trial{Ladder: t.Ladder, Index: t.Index + 1, Since: now, Backstopped: t.Backstopped}
	}
	return t
}

func firstWord(site string) string { return strings.Split(site, " ")[0] }

// tryParseAddress is InternetAddress.tryParse: dotted quads without leading
// zeros or IPv6. Dart keeps a scope ID only when the interface exists and
// ignores it in comparisons; here any zone is accepted and dropped.
func tryParseAddress(text string) netip.Addr {
	address, err := netip.ParseAddr(text)
	if err != nil {
		return netip.Addr{}
	}
	return address.WithZone("")
}

// tryParseInt is Dart's int.tryParse: surrounding whitespace, one sign and
// a 0x prefix allowed.
func tryParseInt(text string) (int, bool) {
	text = strings.TrimSpace(text)
	sign := 1
	if rest, ok := strings.CutPrefix(text, "-"); ok {
		text, sign = rest, -1
	} else {
		text = strings.TrimPrefix(text, "+")
	}
	base := 10
	if len(text) > 2 && (text[:2] == "0x" || text[:2] == "0X") {
		text, base = text[2:], 16
	}
	if text == "" || text[0] == '+' || text[0] == '-' {
		return 0, false
	}
	number, err := strconv.ParseInt(text, base, 64)
	if err != nil {
		return 0, false
	}
	return sign * int(number), true
}

func endpointHostText(endpoint string) (string, bool) {
	at := strings.LastIndex(endpoint, ":")
	if at <= 0 {
		return "", false
	}
	host := endpoint[:at]
	if strings.HasPrefix(host, "[") && strings.HasSuffix(host, "]") {
		host = host[1 : len(host)-1]
	}
	return host, tryParseAddress(host).IsValid()
}

// EndpointHost parses the host of "host:port" or "[v6]:port"; the zero Addr
// when there is none.
func EndpointHost(endpoint string) netip.Addr {
	host, ok := endpointHostText(endpoint)
	if !ok {
		return netip.Addr{}
	}
	return tryParseAddress(host)
}

func endpointLan(endpoint string) bool {
	host := EndpointHost(endpoint)
	return host.IsValid() && addressPrivate(host)
}

func endpointPort(endpoint string) (int, bool) {
	return tryParseInt(endpoint[strings.LastIndex(endpoint, ":")+1:])
}

func endpointSame(endpoint, other string) bool {
	host := EndpointHost(endpoint)
	port, ok := endpointPort(endpoint)
	otherPort, otherOk := endpointPort(other)
	return host.IsValid() && host == EndpointHost(other) && ok == otherOk && port == otherPort
}

func addressLocal(address netip.Addr) bool {
	if address.Is6() {
		first := address.AsSlice()[0]
		return first&0xfe == 0xfc || first&0xe0 == 0x20
	}
	return addressPrivate(address)
}

// addressPrivate works on raw bytes as Dart does: an IPv4-mapped IPv6
// address is IPv6, so only fc00::/7 makes it private.
func addressPrivate(address netip.Addr) bool {
	raw := address.AsSlice()
	if address.Is6() {
		return raw[0]&0xfe == 0xfc
	}
	return raw[0] == 10 || raw[0] == 172 && raw[1]&0xf0 == 16 ||
		raw[0] == 192 && raw[1] == 168 || raw[0] == 169 && raw[1] == 254
}

func addressLoopback(address netip.Addr) bool {
	if address.Is4() {
		return address.AsSlice()[0] == 127
	}
	return address == netip.IPv6Loopback()
}

func addressHolds(address netip.Addr, prefix int, other netip.Addr) bool {
	if address.Is4() != other.Is4() {
		return false
	}
	left, right := address.AsSlice(), other.AsSlice()
	for index := range left {
		bits := min(max(prefix-index*8, 0), 8)
		mask := byte(0xff << (8 - bits))
		if left[index]&mask != right[index]&mask {
			return false
		}
	}
	return true
}

func addressNear(address, theirs netip.Addr) bool {
	if address.Is4() {
		return addressHolds(address, 24, theirs)
	}
	return addressHolds(address, 64, theirs)
}

func addressSubnet(address netip.Addr) string {
	raw := address.AsSlice()
	if address.Is4() {
		raw = raw[:3]
	} else {
		raw = raw[:8]
	}
	parts := make([]string, len(raw))
	for index, b := range raw {
		parts[index] = strconv.FormatInt(int64(b), 16)
	}
	return strings.Join(parts, ".")
}
