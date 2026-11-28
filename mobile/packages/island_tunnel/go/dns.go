package main

import (
	"bytes"
	"encoding/binary"
	"net"
	"strings"
	"sync/atomic"
	"time"

	"golang.zx2c4.com/wireguard/tun"
)

const (
	dnsPort      = 53
	dnsHeadroom  = 16
	dnsWaiting   = 64
	dnsDialFor   = 2 * time.Second
	dnsAnswerFor = 3 * time.Second
)

type dnsRoute struct {
	resolver [4]byte
	servers  []string
}

var dnsDiverted atomic.Value

var dnsInFlight = make(chan struct{}, dnsWaiting)

func init() {
	dnsDiverted.Store((*dnsRoute)(nil))
	divert = divertDNS
}

func parseDNS(resolver string, servers string) (*dnsRoute, bool) {
	if strings.TrimSpace(servers) == "" {
		return nil, true
	}
	ip := net.ParseIP(strings.TrimSpace(resolver)).To4()
	if ip == nil || ip.IsUnspecified() {
		return nil, false
	}
	route := &dnsRoute{}
	copy(route.resolver[:], ip)
	for _, server := range strings.Split(servers, ",") {
		host := strings.TrimSpace(server)
		if host == "" {
			continue
		}
		if net.ParseIP(strings.SplitN(host, "%", 2)[0]) == nil {
			return nil, false
		}
		route.servers = append(route.servers, net.JoinHostPort(host, "53"))
	}
	if len(route.servers) == 0 {
		return nil, true
	}
	return route, true
}

func setDNS(resolver string, servers string) bool {
	route, ok := parseDNS(resolver, servers)
	if ok {
		dnsDiverted.Store(route)
	}
	return ok
}

func dnsQuery(packet []byte, resolver [4]byte) (client [4]byte, port uint16, query []byte, ok bool) {
	if len(packet) < 20 || packet[0]>>4 != 4 || packet[9] != 17 {
		return client, 0, nil, false
	}
	header := int(packet[0]&0x0f) * 4
	total := int(binary.BigEndian.Uint16(packet[2:4]))
	if header < 20 || total > len(packet) || total < header+8 {
		return client, 0, nil, false
	}
	if binary.BigEndian.Uint16(packet[6:8])&0x3fff != 0 {
		return client, 0, nil, false
	}
	if !bytes.Equal(packet[16:20], resolver[:]) {
		return client, 0, nil, false
	}
	segment := packet[header:total]
	if binary.BigEndian.Uint16(segment[2:4]) != dnsPort {
		return client, 0, nil, false
	}
	length := int(binary.BigEndian.Uint16(segment[4:6]))
	if length < 8+12 || length > len(segment) {
		return client, 0, nil, false
	}
	copy(client[:], packet[12:16])
	return client, binary.BigEndian.Uint16(segment[0:2]), segment[8:length], true
}

func checksum(sum uint32, data []byte) uint32 {
	for len(data) >= 2 {
		sum += uint32(binary.BigEndian.Uint16(data[:2]))
		data = data[2:]
	}
	if len(data) == 1 {
		sum += uint32(data[0]) << 8
	}
	return sum
}

func folded(sum uint32) uint16 {
	for sum>>16 != 0 {
		sum = sum&0xffff + sum>>16
	}
	return ^uint16(sum)
}

func dnsAnswer(resolver, client [4]byte, port uint16, answer []byte) []byte {
	packet := make([]byte, 28+len(answer))
	packet[0] = 0x45
	binary.BigEndian.PutUint16(packet[2:4], uint16(len(packet)))
	binary.BigEndian.PutUint16(packet[6:8], 0x4000)
	packet[8] = 64
	packet[9] = 17
	copy(packet[12:16], resolver[:])
	copy(packet[16:20], client[:])
	binary.BigEndian.PutUint16(packet[10:12], folded(checksum(0, packet[:20])))
	segment := packet[20:]
	binary.BigEndian.PutUint16(segment[0:2], dnsPort)
	binary.BigEndian.PutUint16(segment[2:4], port)
	binary.BigEndian.PutUint16(segment[4:6], uint16(len(segment)))
	copy(segment[8:], answer)
	pseudo := checksum(0, packet[12:20]) + 17 + uint32(len(segment))
	sum := folded(checksum(pseudo, segment))
	if sum == 0 {
		sum = 0xffff
	}
	binary.BigEndian.PutUint16(segment[6:8], sum)
	return packet
}

func exchange(servers []string, query []byte) []byte {
	answer := make([]byte, 65535-28)
	for _, server := range servers {
		conn, err := net.DialTimeout("udp", server, dnsDialFor)
		if err != nil {
			continue
		}
		_ = conn.SetDeadline(time.Now().Add(dnsAnswerFor))
		if _, err := conn.Write(query); err == nil {
			n, err := conn.Read(answer)
			if err == nil && n >= 12 && answer[0] == query[0] && answer[1] == query[1] {
				conn.Close()
				return answer[:n]
			}
		}
		conn.Close()
	}
	return nil
}

func forward(device tun.Device, route *dnsRoute, client [4]byte, port uint16, query []byte) {
	defer func() { <-dnsInFlight }()
	answer := exchange(route.servers, query)
	if answer == nil {
		return
	}
	packet := dnsAnswer(route.resolver, client, port, answer)
	buffer := make([]byte, dnsHeadroom+len(packet))
	copy(buffer[dnsHeadroom:], packet)
	_, _ = device.Write(buffer, dnsHeadroom)
}

func divertDNS(packet []byte, device tun.Device) bool {
	route, _ := dnsDiverted.Load().(*dnsRoute)
	if route == nil {
		return false
	}
	client, port, query, ok := dnsQuery(packet, route.resolver)
	if !ok {
		return false
	}
	select {
	case dnsInFlight <- struct{}{}:
		go forward(device, route, client, port, append([]byte(nil), query...))
	default:
	}
	return true
}
