package main

import (
	"encoding/binary"
	"errors"
	"testing"

	"golang.zx2c4.com/wireguard/tun"
)

const (
	finFlag = 0x01
	synFlag = 0x02
	rstFlag = 0x04
	ackFlag = 0x10
)

func ipv4(source [4]byte, protocol byte, payload []byte) []byte {
	packet := make([]byte, 20+len(payload))
	packet[0] = 0x45
	binary.BigEndian.PutUint16(packet[2:4], uint16(len(packet)))
	packet[8] = 64
	packet[9] = protocol
	copy(packet[12:16], source[:])
	copy(packet[16:20], []byte{10, 66, 0, 7})
	copy(packet[20:], payload)
	return packet
}

func tcp(source [4]byte, sourcePort, destinationPort uint16, flags byte) []byte {
	segment := make([]byte, 20)
	binary.BigEndian.PutUint16(segment[0:2], sourcePort)
	binary.BigEndian.PutUint16(segment[2:4], destinationPort)
	segment[12] = 5 << 4
	segment[13] = flags
	return ipv4(source, 6, segment)
}

func udp(source [4]byte) []byte {
	segment := make([]byte, 8)
	binary.BigEndian.PutUint16(segment[0:2], 7400)
	binary.BigEndian.PutUint16(segment[2:4], 53)
	binary.BigEndian.PutUint16(segment[4:6], 8)
	return ipv4(source, 17, segment)
}

func icmp(source [4]byte) []byte {
	return ipv4(source, 1, []byte{8, 0, 0, 0, 0, 1, 0, 1})
}

func fragment(packet []byte, offset uint16) []byte {
	out := append([]byte(nil), packet...)
	binary.BigEndian.PutUint16(out[6:8], offset)
	return out
}

func withOptions(packet []byte) []byte {
	out := make([]byte, 0, len(packet)+4)
	out = append(out, packet[:20]...)
	out = append(out, 1, 1, 1, 0)
	out = append(out, packet[20:]...)
	out[0] = 0x46
	return out
}

var (
	edge  = [4]byte{10, 66, 0, 3}
	hub   = [4]byte{10, 66, 0, 1}
	other = [4]byte{10, 66, 0, 9}
)

func TestEdgeDrops(t *testing.T) {
	rule, ok := parseEdge("10.66.0.3")
	if !ok {
		t.Fatal("the edge address did not parse")
	}
	cases := []struct {
		name   string
		packet []byte
		drop   bool
	}{
		{"syn from the edge to ssh", tcp(edge, 40000, 22, synFlag), true},
		{"syn from the edge's service port", tcp(edge, 7400, 22, synFlag), true},
		{"ack from the edge's service port", tcp(edge, 7400, 51000, ackFlag), false},
		{"syn ack from the edge's service port", tcp(edge, 7400, 51000, synFlag|ackFlag), false},
		{"fin ack from the edge's service port", tcp(edge, 7400, 51000, finFlag|ackFlag), false},
		{"rst from the edge's service port", tcp(edge, 7400, 51000, rstFlag), false},
		{"ack from another edge port", tcp(edge, 7401, 51000, ackFlag), true},
		{"ack with options from the edge's service port", withOptions(tcp(edge, 7400, 51000, ackFlag)), false},
		{"later fragment from the edge", fragment(tcp(edge, 7400, 51000, ackFlag), 0x2001), true},
		{"first fragment from the edge", fragment(tcp(edge, 7400, 51000, ackFlag), 0x2000), false},
		{"udp from the edge", udp(edge), true},
		{"icmp from the edge", icmp(edge), true},
		{"syn from the hub", tcp(hub, 40000, 22, synFlag), false},
		{"udp from the hub", udp(hub), false},
		{"icmp from the hub", icmp(hub), false},
		{"syn from a neighbour", tcp(other, 40000, 8080, synFlag), false},
		{"truncated tcp from the edge", tcp(edge, 7400, 51000, ackFlag)[:30], true},
		{"header only from the edge", tcp(edge, 7400, 51000, ackFlag)[:20], true},
		{"short packet from the edge", tcp(edge, 7400, 51000, ackFlag)[:16], true},
		{"too short to name its source", []byte{0x45, 0, 0, 12, 0, 0, 0, 0, 64, 6, 0, 0}, true},
		{"bad header length from the edge", func() []byte { p := tcp(edge, 7400, 51000, ackFlag); p[0] = 0x44; return p }(), true},
		{"header length past the end from the edge", func() []byte { p := tcp(edge, 7400, 51000, ackFlag); p[0] = 0x4f; return p }(), true},
		{"empty packet", []byte{}, false},
		{"ipv6 packet", append([]byte{0x60}, make([]byte, 39)...), false},
	}
	for _, c := range cases {
		if got := edgeDrops(c.packet, rule); got != c.drop {
			t.Errorf("%s: dropped %v, want %v", c.name, got, c.drop)
		}
	}
}

func TestNoEdgeNoFilter(t *testing.T) {
	for _, packet := range [][]byte{tcp(edge, 40000, 22, synFlag), udp(edge), icmp(edge), {0x45, 0}} {
		if edgeDrops(packet, 0) {
			t.Errorf("dropped %x with no edge set", packet)
		}
	}
}

func TestParseEdge(t *testing.T) {
	cases := []struct {
		text string
		rule uint64
		ok   bool
	}{
		{"", 0, true},
		{"10.66.0.3", 0x0a420003<<16 | 7400, true},
		{"10.66.0.3:7500", 0x0a420003<<16 | 7500, true},
		{"10.66.0.3:0", 0, false},
		{"10.66.0.3:70000", 0, false},
		{"0.0.0.0", 0, false},
		{"fd00::3", 0, false},
		{"edge", 0, false},
	}
	for _, c := range cases {
		rule, ok := parseEdge(c.text)
		if rule != c.rule || ok != c.ok {
			t.Errorf("%q: got %x %v, want %x %v", c.text, rule, ok, c.rule, c.ok)
		}
	}
}

func TestOtherPort(t *testing.T) {
	rule, _ := parseEdge("10.66.0.3:7500")
	if edgeDrops(tcp(edge, 7500, 51000, ackFlag), rule) {
		t.Error("dropped an ack from the configured port")
	}
	if !edgeDrops(tcp(edge, 7400, 51000, ackFlag), rule) {
		t.Error("passed an ack from the default port when another is configured")
	}
}

type recording struct {
	tun.Device
	written [][]byte
}

func (device *recording) Write(buffer []byte, offset int) (int, error) {
	if offset > len(buffer) {
		return 0, errors.New("offset past the buffer")
	}
	device.written = append(device.written, append([]byte(nil), buffer[offset:]...))
	return len(buffer) - offset, nil
}

func TestFilterWrite(t *testing.T) {
	defer setEdge("")
	inner := &recording{}
	filter := edgeFilter{inner}
	const offset = 16
	send := func(packet []byte) {
		buffer := append(make([]byte, offset), packet...)
		if n, err := filter.Write(buffer, offset); err != nil || n != len(packet) {
			t.Fatalf("write returned %d %v", n, err)
		}
	}
	if !setEdge("10.66.0.3") {
		t.Fatal("setEdge refused the edge")
	}
	send(tcp(edge, 40000, 22, synFlag))
	send(tcp(edge, 7400, 51000, ackFlag))
	send(udp(hub))
	if len(inner.written) != 2 {
		t.Fatalf("passed %d packets, want 2", len(inner.written))
	}
	if setEdge("not an address") {
		t.Fatal("setEdge took a malformed edge")
	}
	send(icmp(edge))
	if len(inner.written) != 2 {
		t.Fatal("a malformed edge turned the filter off")
	}
	setEdge("")
	send(icmp(edge))
	if len(inner.written) != 3 {
		t.Fatal("clearing the edge did not turn the filter off")
	}
}

func toward(packet []byte) []byte {
	out := append([]byte(nil), packet...)
	copy(out[12:16], []byte{10, 66, 0, 7})
	copy(out[16:20], edge[:])
	binary.BigEndian.PutUint16(out[20:22], 51000)
	binary.BigEndian.PutUint16(out[22:24], 7400)
	return out
}

func TestOutgoing(t *testing.T) {
	rule, _ := parseEdge("10.66.0.3")
	allowed := toward(tcp(hub, 0, 0, synFlag))
	if outgoingDrops(allowed, rule) {
		t.Error("dropped a connection to the edge's service")
	}
	other := toward(tcp(hub, 0, 0, synFlag))
	binary.BigEndian.PutUint16(other[22:24], 443)
	if !outgoingDrops(other, rule) {
		t.Error("passed a connection to another port on the edge")
	}
	if !outgoingDrops(toward(udp(hub)), rule) {
		t.Error("passed UDP to the edge")
	}
	if !outgoingDrops(fragment(allowed, 1), rule) {
		t.Error("passed a fragment to the edge")
	}
	if outgoingDrops(udp(hub), rule) {
		t.Error("dropped traffic that is not for the edge")
	}
}

func TestShell(t *testing.T) {
	rule, _ := parseEdge("10.66.0.3")
	out := toward(tcp(hub, 0, 0, synFlag))
	binary.BigEndian.PutUint16(out[22:24], 22)
	if outgoingDrops(out, rule) {
		t.Error("dropped a shell connection to the edge")
	}
	if edgeDrops(tcp(edge, 22, 51000, synFlag|ackFlag), rule) {
		t.Error("dropped the edge's reply to a shell connection")
	}
	if !edgeDrops(tcp(edge, 22, 51000, synFlag), rule) {
		t.Error("passed a connection the edge opened from its shell port")
	}
	if !edgeDrops(tcp(edge, 23, 51000, ackFlag), rule) {
		t.Error("passed traffic from another port on the edge")
	}
}
