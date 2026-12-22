package main

import (
	"errors"
	"fmt"
	"net"
	"net/netip"
	"slices"
	"time"

	"github.com/tailscale/wf"
	"golang.org/x/sys/windows"
	"golang.zx2c4.com/wireguard/windows/driver"
	"golang.zx2c4.com/wireguard/windows/tunnel/winipcfg"
)

const (
	filetimeEpoch = 116_444_736_000_000_000
	filetimeTicks = 10_000_000
	interfaceWait = 10 * time.Second

	// What the kernel gives a WireGuard link on Linux; wireguard-nt leaves its own without a limit.
	tunnelMTU = 1420
)

// The same GUID on every start, so Windows keeps one network profile and its firewall category for the island.
var adapterGUID = windows.GUID{Data1: 0x69736c61, Data2: 0x6e64, Data3: 0x4e54, Data4: [8]byte{0x9b, 0x1f, 0x0d, 0x5c, 0x1e, 0x7a, 0x20, 0x26}}

type ntTunnel struct {
	name    string
	adapter *driver.Adapter
	luid    winipcfg.LUID
	filter  *wf.Session
	edge    netip.AddrPort
}

func (tunnel *ntTunnel) present() bool {
	if tunnel.adapter == nil {
		return false
	}
	state, err := tunnel.adapter.AdapterState()
	if err != nil || state != driver.AdapterStateUp {
		return false
	}
	_, err = tunnel.luid.IPInterface(windows.AF_INET)
	return err == nil
}

func (tunnel *ntTunnel) apply(edge netip.AddrPort, previous, next *quick) error {
	endpoints := make([]netip.AddrPort, len(next.peers))
	for at, peer := range next.peers {
		if peer.endpoint == "" {
			continue
		}
		resolved, err := net.ResolveUDPAddr("udp", peer.endpoint)
		if err != nil {
			return fmt.Errorf("not an endpoint: %w", err)
		}
		found := resolved.AddrPort()
		endpoints[at] = netip.AddrPortFrom(found.Addr().Unmap(), found.Port())
	}
	fresh := !tunnel.present()
	if fresh {
		if err := tunnel.create(); err != nil {
			return err
		}
	}
	err := tunnel.configure(edge, previous, next, endpoints, fresh)
	if err != nil && fresh {
		return errors.Join(err, tunnel.takeDown())
	}
	return err
}

func (tunnel *ntTunnel) create() error {
	if err := tunnel.takeDown(); err != nil {
		return err
	}
	adapter, err := driver.CreateAdapter(tunnel.name, "WireGuard", &adapterGUID)
	if err != nil {
		return fmt.Errorf("the WireGuard adapter cannot be made: %w", err)
	}
	tunnel.adapter, tunnel.luid = adapter, adapter.LUID()
	return nil
}

func (tunnel *ntTunnel) configure(edge netip.AddrPort, previous, next *quick, endpoints []netip.AddrPort, fresh bool) error {
	if tunnel.filter == nil || tunnel.edge != edge {
		filter, err := filterEdge(uint64(tunnel.luid), edge)
		if err != nil {
			return fmt.Errorf("the edge's packets cannot be filtered: %w", err)
		}
		if err := tunnel.setPeers(previous, next, endpoints); err != nil {
			return errors.Join(fmt.Errorf("the driver refused the configuration: %w", err), filter.Close())
		}
		old := tunnel.filter
		tunnel.filter, tunnel.edge = filter, edge
		if old != nil {
			if err := old.Close(); err != nil {
				return err
			}
		}
	} else if err := tunnel.setPeers(previous, next, endpoints); err != nil {
		return fmt.Errorf("the driver refused the configuration: %w", err)
	}
	if fresh {
		if err := tunnel.bringUp(); err != nil {
			return err
		}
	}
	if err := tunnel.setAddresses(next.addresses); err != nil {
		return fmt.Errorf("the addresses cannot be set: %w", err)
	}
	if err := tunnel.setRoutes(next.peers); err != nil {
		return fmt.Errorf("the routes cannot be set: %w", err)
	}
	return nil
}

func (tunnel *ntTunnel) bringUp() error {
	appeared := make(chan struct{}, 1)
	watching, err := winipcfg.RegisterInterfaceChangeCallback(func(_ winipcfg.MibNotificationType, row *winipcfg.MibIPInterfaceRow) {
		if row.InterfaceLUID == tunnel.luid {
			select {
			case appeared <- struct{}{}:
			default:
			}
		}
	})
	if err != nil {
		return err
	}
	defer watching.Unregister()
	if err := tunnel.adapter.SetAdapterState(driver.AdapterStateUp); err != nil {
		return fmt.Errorf("the adapter does not come up: %w", err)
	}
	late := time.After(interfaceWait)
	for {
		err := tunnel.setInterface(windows.AF_INET)
		if err == nil {
			// Absent on a machine without IPv6.
			if err := tunnel.setInterface(windows.AF_INET6); err != windows.ERROR_NOT_FOUND {
				return err
			}
			return nil
		}
		if err != windows.ERROR_NOT_FOUND {
			return err
		}
		select {
		case <-appeared:
		case <-late:
			return fmt.Errorf("the adapter's interface does not appear: %w", err)
		}
	}
}

func (tunnel *ntTunnel) setInterface(family winipcfg.AddressFamily) error {
	row, err := tunnel.luid.IPInterface(family)
	if err != nil {
		return err
	}
	row.NLMTU = tunnelMTU
	row.ForwardingEnabled = false
	row.RouterDiscoveryBehavior = winipcfg.RouterDiscoveryDisabled
	row.DadTransmits = 0
	row.ManagedAddressConfigurationSupported = false
	row.OtherStatefulConfigurationSupported = false
	return row.Set()
}

func (tunnel *ntTunnel) setPeers(previous, next *quick, endpoints []netip.AddrPort) error {
	running, err := tunnel.running()
	if err != nil {
		return err
	}
	var removed []driver.Peer
	remove := func(key wireKey) {
		removed = append(removed, driver.Peer{Flags: driver.PeerHasPublicKey | driver.PeerRemove, PublicKey: key})
	}
	for key := range running {
		if next.index(key) < 0 {
			remove(key)
		}
	}
	wanted := make([]driver.Peer, len(next.peers))
	for at, peer := range next.peers {
		_, known := running[peer.public]
		wanted[at] = driver.Peer{
			Flags:               driver.PeerHasPublicKey | driver.PeerHasPresharedKey | driver.PeerHasPersistentKeepalive | driver.PeerReplaceAllowedIPs,
			PublicKey:           peer.public,
			PresharedKey:        peer.preshared,
			PersistentKeepalive: peer.keepalive,
			AllowedIPsCount:     uint32(len(peer.allowed)),
		}
		unmoved := false
		if previous != nil {
			before := previous.index(peer.public)
			unmoved = known && before >= 0 && previous.peers[before].endpoint == peer.endpoint
		}
		if unmoved || !endpoints[at].IsValid() {
			continue
		}
		wanted[at].Flags |= driver.PeerHasEndpoint
		if err := wanted[at].Endpoint.SetAddrPort(endpoints[at]); err != nil {
			return err
		}
		if known {
			remove(peer.public)
		}
	}
	var builder driver.ConfigBuilder
	given := driver.InterfaceHasPrivateKey
	if next.port != 0 {
		given |= driver.InterfaceHasListenPort
	}
	builder.AppendInterface(&driver.Interface{
		Flags:      given,
		ListenPort: next.port,
		PrivateKey: next.private,
		PeerCount:  uint32(len(removed) + len(wanted)),
	})
	for at := range removed {
		builder.AppendPeer(&removed[at])
	}
	for at := range wanted {
		builder.AppendPeer(&wanted[at])
		for _, allowed := range next.peers[at].allowed {
			entry := driver.AllowedIP{Cidr: uint8(allowed.Bits()), AddressFamily: familyOf(allowed.Addr())}
			copy(entry.Address[:], allowed.Addr().AsSlice())
			builder.AppendAllowedIP(&entry)
		}
	}
	return tunnel.adapter.SetConfiguration(builder.Interface())
}

func familyOf(address netip.Addr) winipcfg.AddressFamily {
	if address.Is4() {
		return windows.AF_INET
	}
	return windows.AF_INET6
}

func (tunnel *ntTunnel) running() (map[wireKey]int64, error) {
	report, err := tunnel.adapter.Configuration()
	if err != nil {
		return nil, err
	}
	found := map[wireKey]int64{}
	peer := report.FirstPeer()
	for at := range report.PeerCount {
		if at > 0 {
			peer = peer.NextPeer()
		}
		handshake := int64(0)
		if peer.LastHandshake > filetimeEpoch {
			handshake = int64(peer.LastHandshake-filetimeEpoch) / filetimeTicks
		}
		found[peer.PublicKey] = handshake
	}
	return found, nil
}

func (tunnel *ntTunnel) handshakes() (map[wireKey]int64, error) {
	if tunnel.adapter == nil {
		return nil, nil
	}
	return tunnel.running()
}

func (tunnel *ntTunnel) setAddresses(wanted []netip.Prefix) error {
	rows, err := winipcfg.GetUnicastIPAddressTable(windows.AF_UNSPEC)
	if err != nil {
		return err
	}
	var held []netip.Prefix
	for _, row := range rows {
		if row.InterfaceLUID == tunnel.luid && !row.Address.Addr().IsLinkLocalUnicast() {
			held = append(held, netip.PrefixFrom(row.Address.Addr(), int(row.OnLinkPrefixLength)))
		}
	}
	for _, address := range held {
		if !slices.Contains(wanted, address) {
			if err := tunnel.luid.DeleteIPAddress(address); err != nil {
				return err
			}
		}
	}
	for _, address := range wanted {
		if !slices.Contains(held, address) {
			if err := tunnel.luid.AddIPAddress(address); err != nil {
				return err
			}
		}
	}
	return nil
}

func (tunnel *ntTunnel) setRoutes(peers []quickPeer) error {
	rows, err := winipcfg.GetIPForwardTable2(windows.AF_UNSPEC)
	if err != nil {
		return err
	}
	var wanted, held []netip.Prefix
	for _, peer := range peers {
		for _, allowed := range peer.allowed {
			wanted = append(wanted, allowed.Masked())
		}
	}
	for at := range rows {
		if rows[at].InterfaceLUID != tunnel.luid || rows[at].Protocol != winipcfg.RouteProtocolNetMgmt {
			continue
		}
		destination := rows[at].DestinationPrefix.Prefix()
		if slices.Contains(wanted, destination) {
			held = append(held, destination)
		} else if err := rows[at].Delete(); err != nil {
			return err
		}
	}
	for _, destination := range wanted {
		if slices.Contains(held, destination) {
			continue
		}
		held = append(held, destination)
		direct := netip.IPv4Unspecified()
		if destination.Addr().Is6() {
			direct = netip.IPv6Unspecified()
		}
		if err := tunnel.luid.AddRoute(destination, direct, 0); err != nil && err != windows.ERROR_OBJECT_ALREADY_EXISTS {
			return err
		}
	}
	return nil
}

func (tunnel *ntTunnel) takeDown() error {
	var err error
	if tunnel.adapter != nil {
		tunnel.luid.FlushRoutes(windows.AF_UNSPEC)
		tunnel.luid.FlushIPAddresses(windows.AF_UNSPEC)
		err = tunnel.adapter.Close()
		tunnel.adapter, tunnel.luid = nil, 0
	}
	if tunnel.filter != nil {
		err = errors.Join(err, tunnel.filter.Close())
		tunnel.filter, tunnel.edge = nil, netip.AddrPort{}
	}
	return err
}

func filterEdge(luid uint64, edge netip.AddrPort) (*wf.Session, error) {
	session, err := wf.New(&wf.Options{Name: "island", Description: "What the island's edge may send and be sent", Dynamic: true})
	if err != nil {
		return nil, err
	}
	if err := installEdgeRules(session, luid, edge); err != nil {
		return nil, errors.Join(err, session.Close())
	}
	return session, nil
}

func installEdgeRules(session *wf.Session, luid uint64, edge netip.AddrPort) error {
	guid, err := windows.GenerateGUID()
	if err != nil {
		return err
	}
	sublayer := wf.SublayerID(guid)
	if err := session.AddSublayer(&wf.Sublayer{ID: sublayer, Name: "island edge", Weight: 0xffff}); err != nil {
		return err
	}
	at := []*wf.Match{
		{Field: wf.FieldIPLocalInterface, Op: wf.MatchTypeEqual, Value: luid},
		{Field: wf.FieldIPRemoteAddress, Op: wf.MatchTypeEqual, Value: edge.Addr()},
	}
	tcp := &wf.Match{Field: wf.FieldIPProtocol, Op: wf.MatchTypeEqual, Value: wf.IPProtoTCP}
	port := func(number uint16) *wf.Match {
		return &wf.Match{Field: wf.FieldIPRemotePort, Op: wf.MatchTypeEqual, Value: number}
	}
	first := &wf.Match{Field: wf.FieldFlags, Op: wf.MatchTypeFlagsNoneSet, Value: wf.ConditionFlagIsReauthorize}
	rules := []struct {
		name   string
		layer  wf.LayerID
		weight uint64
		action wf.Action
		extra  []*wf.Match
	}{
		{"the edge opens no connection", wf.LayerALEAuthRecvAcceptV4, 1, wf.ActionBlock, []*wf.Match{first}},
		{"the edge's TCP replies", wf.LayerInboundTransportV4, 2, wf.ActionPermit, []*wf.Match{tcp, port(edge.Port()), port(edgeShellPort)}},
		{"nothing else from the edge", wf.LayerInboundTransportV4, 1, wf.ActionBlock, nil},
		{"no ICMP error from the edge", wf.LayerInboundICMPErrorV4, 1, wf.ActionBlock, nil},
		{"TCP to the edge's ports", wf.LayerOutboundTransportV4, 2, wf.ActionPermit, []*wf.Match{tcp, port(edge.Port()), port(edgeShellPort)}},
		{"nothing else to the edge", wf.LayerOutboundTransportV4, 1, wf.ActionBlock, nil},
	}
	for _, rule := range rules {
		guid, err := windows.GenerateGUID()
		if err != nil {
			return err
		}
		err = session.AddRule(&wf.Rule{
			ID:         wf.RuleID(guid),
			Name:       "island: " + rule.name,
			Layer:      rule.layer,
			Sublayer:   sublayer,
			Weight:     rule.weight,
			Conditions: append(slices.Clone(at), rule.extra...),
			Action:     rule.action,
		})
		if err != nil {
			return fmt.Errorf("%s: %w", rule.name, err)
		}
	}
	return nil
}
