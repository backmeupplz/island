package main

import (
	"encoding/base64"
	"fmt"
	"net/netip"
	"slices"
	"strconv"
	"strings"
	"time"
)

const (
	edgeServicePort = 7400
	edgeShellPort   = 22
	aliveFor        = 180 * time.Second
)

type wireKey [32]byte

func (key wireKey) String() string { return base64.StdEncoding.EncodeToString(key[:]) }

func (key wireKey) short() string { return key.String()[:8] }

type quick struct {
	private   wireKey
	addresses []netip.Prefix
	dns       []netip.Addr
	port      uint16
	peers     []quickPeer
}

type quickPeer struct {
	public    wireKey
	preshared wireKey
	allowed   []netip.Prefix
	endpoint  string
	keepalive uint16
}

func parseKey(text string) (wireKey, error) {
	bytes, err := base64.StdEncoding.DecodeString(text)
	if err != nil || len(bytes) != 32 {
		return wireKey{}, fmt.Errorf("not a WireGuard key")
	}
	return wireKey(bytes), nil
}

func parsePrefixes(text string) ([]netip.Prefix, error) {
	var found []netip.Prefix
	for part := range strings.SplitSeq(text, ",") {
		if part = strings.TrimSpace(part); part == "" {
			continue
		}
		prefix, err := netip.ParsePrefix(part)
		if err != nil {
			return nil, fmt.Errorf("not an address with a prefix: %s", part)
		}
		found = append(found, prefix)
	}
	return found, nil
}

func parseQuick(text string) (*quick, error) {
	config := &quick{}
	section := ""
	interfaces, private, publics := 0, false, 0
	for line := range strings.SplitSeq(text, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if strings.HasPrefix(line, "[") {
			section = strings.TrimSpace(strings.Trim(line, "[]"))
			if section == "Interface" {
				interfaces++
			}
			if section == "Peer" {
				if publics != len(config.peers) {
					return nil, fmt.Errorf("a peer has no PublicKey")
				}
				config.peers = append(config.peers, quickPeer{})
			}
			continue
		}
		name, value, assigned := strings.Cut(line, "=")
		if !assigned {
			continue
		}
		name, value = strings.TrimSpace(name), strings.TrimSpace(value)
		var err error
		switch section {
		case "Interface":
			switch name {
			case "PrivateKey":
				config.private, err = parseKey(value)
				private = true
			case "Address":
				var some []netip.Prefix
				some, err = parsePrefixes(value)
				config.addresses = append(config.addresses, some...)
			case "DNS":
				for part := range strings.SplitSeq(value, ",") {
					var server netip.Addr
					if server, err = netip.ParseAddr(strings.TrimSpace(part)); err != nil {
						break
					}
					config.dns = append(config.dns, server)
				}
			case "ListenPort":
				config.port, err = parseNumber(name, value)
			}
		case "Peer":
			peer := &config.peers[len(config.peers)-1]
			switch name {
			case "PublicKey":
				peer.public, err = parseKey(value)
				publics = len(config.peers)
			case "PresharedKey":
				peer.preshared, err = parseKey(value)
			case "AllowedIPs":
				var some []netip.Prefix
				some, err = parsePrefixes(value)
				peer.allowed = append(peer.allowed, some...)
			case "Endpoint":
				peer.endpoint = value
			case "PersistentKeepalive":
				peer.keepalive, err = parseNumber(name, value)
			}
		}
		if err != nil {
			return nil, err
		}
	}
	switch {
	case interfaces != 1:
		return nil, fmt.Errorf("the configuration needs one [Interface]")
	case !private:
		return nil, fmt.Errorf("the interface has no PrivateKey")
	case publics != len(config.peers):
		return nil, fmt.Errorf("a peer has no PublicKey")
	}
	for _, peer := range config.peers {
		for _, allowed := range peer.allowed {
			if allowed.Bits() == 0 {
				return nil, fmt.Errorf("the island never carries a default route: %s", allowed)
			}
		}
	}
	return config, nil
}

func parseNumber(name, value string) (uint16, error) {
	number, err := strconv.ParseUint(value, 10, 16)
	if err != nil {
		return 0, fmt.Errorf("%s is not a number: %s", name, value)
	}
	return uint16(number), nil
}

func (config *quick) kept(count int) *quick {
	fewer := *config
	fewer.peers = config.peers[:min(count, len(config.peers))]
	return &fewer
}

func parseEdge(text string) (netip.AddrPort, error) {
	host, number, named := strings.Cut(text, ":")
	port := uint64(edgeServicePort)
	var err error
	if named {
		port, err = strconv.ParseUint(number, 10, 16)
	}
	address, parsed := netip.ParseAddr(host)
	if err != nil || port == 0 || parsed != nil || !address.Is4() || address.IsUnspecified() {
		return netip.AddrPort{}, fmt.Errorf("the edge's address %s is not an IPv4 address", text)
	}
	return netip.AddrPortFrom(address, uint16(port)), nil
}

func (config *quick) home() *quickPeer {
	if len(config.dns) == 0 {
		return nil
	}
	var home *quickPeer
	best := -1
	for at := range config.peers {
		for _, allowed := range config.peers[at].allowed {
			if allowed.Contains(config.dns[0]) && allowed.Bits() > best {
				home, best = &config.peers[at], allowed.Bits()
			}
		}
	}
	return home
}

func (config *quick) named(edge netip.Addr, peer quickPeer) string {
	role := "neighbour"
	if home := config.home(); home != nil && home.public == peer.public {
		role = "home"
	} else if slices.Contains(peer.allowed, netip.PrefixFrom(edge, 32)) {
		role = "edge"
	}
	return role + " " + peer.public.short()
}

func (config *quick) started(edge netip.Addr) string {
	var names []string
	for _, peer := range config.peers {
		names = append(names, config.named(edge, peer))
	}
	return fmt.Sprintf("%d peers (%s)", len(names), strings.Join(names, ", "))
}

func (config *quick) changes(wanted *quick, edge netip.Addr) string {
	var said, added, removed, moved []string
	if config.private != wanted.private {
		said = append(said, "own key changed")
	}
	if !slices.Equal(config.addresses, wanted.addresses) {
		said = append(said, "address now "+listed(wanted.addresses))
	}
	if !slices.Equal(config.dns, wanted.dns) {
		said = append(said, "resolver now "+listed(wanted.dns))
	}
	for _, peer := range wanted.peers {
		name := wanted.named(edge, peer)
		at := config.index(peer.public)
		if at < 0 {
			added = append(added, name)
			continue
		}
		old := config.peers[at]
		if old.preshared != peer.preshared {
			moved = append(moved, "key rotated for "+name)
		}
		if old.endpoint != peer.endpoint {
			moved = append(moved, "endpoint of "+name+" now "+orNone(peer.endpoint))
		}
		if !sameSet(old.allowed, peer.allowed) {
			moved = append(moved, "routes of "+name+" now "+orNone(listed(peer.allowed)))
		}
	}
	for _, peer := range config.peers {
		if wanted.index(peer.public) < 0 {
			removed = append(removed, peer.public.short())
		}
	}
	if len(added) > 0 {
		said = append(said, fmt.Sprintf("%d added (%s)", len(added), strings.Join(added, ", ")))
	}
	if len(removed) > 0 {
		said = append(said, fmt.Sprintf("%d removed (%s)", len(removed), strings.Join(removed, ", ")))
	}
	if said = append(said, moved...); len(said) == 0 {
		return "nothing changed"
	}
	return strings.Join(said, "; ")
}

func (config *quick) index(key wireKey) int {
	return slices.IndexFunc(config.peers, func(peer quickPeer) bool { return peer.public == key })
}

func sameSet(some, others []netip.Prefix) bool {
	within := func(all []netip.Prefix) func(netip.Prefix) bool {
		return func(each netip.Prefix) bool { return !slices.Contains(all, each) }
	}
	return !slices.ContainsFunc(some, within(others)) && !slices.ContainsFunc(others, within(some))
}

func listed[Each fmt.Stringer](all []Each) string {
	var texts []string
	for _, each := range all {
		texts = append(texts, each.String())
	}
	return strings.Join(texts, ", ")
}

func orNone(text string) string {
	if text == "" {
		return "none"
	}
	return text
}

func alive(now, handshake int64) bool {
	return handshake > 0 && now-handshake < int64(aliveFor/time.Second)
}

func age(now, handshake int64) string {
	seconds := max(0, now-handshake)
	switch {
	case handshake <= 0:
		return "never"
	case seconds < 120:
		return fmt.Sprintf("%d s ago", seconds)
	default:
		return fmt.Sprintf("%d min ago", seconds/60)
	}
}
