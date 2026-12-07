package main

import (
	"encoding/binary"
	"net"
	"sync"
	"testing"
	"time"
)

var resolverAddress = [4]byte{10, 20, 0, 1}

func dnsPacket(destination [4]byte, port uint16, query []byte) []byte {
	segment := make([]byte, 8+len(query))
	binary.BigEndian.PutUint16(segment[0:2], 40000)
	binary.BigEndian.PutUint16(segment[2:4], port)
	binary.BigEndian.PutUint16(segment[4:6], uint16(len(segment)))
	copy(segment[8:], query)
	packet := ipv4([4]byte{10, 20, 0, 7}, 17, segment)
	copy(packet[12:16], []byte{10, 20, 0, 7})
	copy(packet[16:20], destination[:])
	return packet
}

func question() []byte {
	query := []byte{0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0}
	query = append(query, 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'o', 'r', 'g', 0, 0, 1, 0, 1)
	return query
}

func TestDNSQuery(t *testing.T) {
	client, port, query, ok := dnsQuery(dnsPacket(resolverAddress, 53, question()), resolverAddress)
	if !ok || client != [4]byte{10, 20, 0, 7} || port != 40000 || len(query) != len(question()) {
		t.Fatalf("did not read the query: %v %v %d %d", ok, client, port, len(query))
	}
	if _, _, _, ok := dnsQuery(dnsPacket([4]byte{10, 20, 0, 2}, 53, question()), resolverAddress); ok {
		t.Error("took a query for another resolver")
	}
	if _, _, _, ok := dnsQuery(dnsPacket(resolverAddress, 853, question()), resolverAddress); ok {
		t.Error("took traffic to another port")
	}
	if _, _, _, ok := dnsQuery(fragment(dnsPacket(resolverAddress, 53, question()), 0x2000), resolverAddress); ok {
		t.Error("took a fragment")
	}
	if _, _, _, ok := dnsQuery(dnsPacket(resolverAddress, 53, []byte{1, 2, 3}), resolverAddress); ok {
		t.Error("took a query shorter than a DNS header")
	}
}

func TestDNSAnswer(t *testing.T) {
	answer := append(question(), 0xc0)
	packet := dnsAnswer(resolverAddress, [4]byte{10, 20, 0, 7}, 40000, answer)
	if folded(checksum(0, packet[:20])) != 0 {
		t.Error("the IPv4 header checksum does not verify")
	}
	pseudo := checksum(0, packet[12:20]) + 17 + uint32(len(packet)-20)
	if folded(checksum(pseudo, packet[20:])) != 0 {
		t.Error("the UDP checksum does not verify")
	}
	if binary.BigEndian.Uint16(packet[20:22]) != 53 || binary.BigEndian.Uint16(packet[22:24]) != 40000 {
		t.Error("the answer's ports are wrong")
	}
	if string(packet[28:]) != string(answer) {
		t.Error("the answer's payload changed")
	}
}

func TestParseDNS(t *testing.T) {
	if route, ok := parseDNS("10.20.0.1", ""); !ok || route != nil {
		t.Error("no servers should turn diverting off")
	}
	if _, ok := parseDNS("not an address", "192.0.2.53"); ok {
		t.Error("took a malformed resolver")
	}
	if _, ok := parseDNS("10.20.0.1", "192.0.2.53,nonsense"); ok {
		t.Error("took a malformed server")
	}
	route, ok := parseDNS("10.20.0.1", "192.0.2.53, 2001:db8::53, fe80::1%wlan0")
	if !ok || len(route.servers) != 3 || route.servers[0] != "192.0.2.53:53" || route.servers[1] != "[2001:db8::53]:53" {
		t.Fatalf("read the servers wrong: %v", route)
	}
}

type answering struct {
	recording
	mutex sync.Mutex
	done  chan struct{}
}

func (device *answering) Write(buffer []byte, offset int) (int, error) {
	device.mutex.Lock()
	defer device.mutex.Unlock()
	n, err := device.recording.Write(buffer, offset)
	close(device.done)
	return n, err
}

func TestDivertForwards(t *testing.T) {
	server, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Skip("no loopback UDP here")
	}
	defer server.Close()
	go func() {
		buffer := make([]byte, 512)
		n, from, err := server.ReadFrom(buffer)
		if err == nil {
			buffer[2] |= 0x80
			_, _ = server.WriteTo(buffer[:n], from)
		}
	}()
	host, port, _ := net.SplitHostPort(server.LocalAddr().String())
	route, ok := parseDNS("10.20.0.1", host)
	if !ok {
		t.Fatal("parseDNS refused loopback")
	}
	route.servers = []string{net.JoinHostPort(host, port)}
	dnsDiverted.Store(route)
	defer setDNS("", "")
	device := &answering{done: make(chan struct{})}
	if divertDNS(dnsPacket([4]byte{10, 20, 0, 2}, 53, question()), device) {
		t.Error("diverted a query for another address")
	}
	if !divertDNS(dnsPacket(resolverAddress, 53, question()), device) {
		t.Fatal("did not divert a query for home's resolver")
	}
	select {
	case <-device.done:
	case <-time.After(5 * time.Second):
		t.Fatal("no answer came back into the tunnel")
	}
	written := device.written[0]
	if [4]byte{written[12], written[13], written[14], written[15]} != resolverAddress || written[30]&0x80 == 0 {
		t.Error("the answer did not come from home's resolver address")
	}
	setDNS("", "")
	if divertDNS(dnsPacket(resolverAddress, 53, question()), device) {
		t.Error("diverted with diverting off")
	}
}
