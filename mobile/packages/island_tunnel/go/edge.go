package main

import (
	"encoding/binary"
	"net"
	"strconv"
	"sync/atomic"

	"golang.zx2c4.com/wireguard/tun"
)

const edgeServicePort = 7400

const edgeShellPort = 22

var edgeRule uint64

func parseEdge(text string) (uint64, bool) {
	if text == "" {
		return 0, true
	}
	host, port := text, uint64(edgeServicePort)
	if named, number, err := net.SplitHostPort(text); err == nil {
		parsed, err := strconv.ParseUint(number, 10, 16)
		if err != nil || parsed == 0 {
			return 0, false
		}
		host, port = named, parsed
	}
	ip := net.ParseIP(host).To4()
	if ip == nil {
		return 0, false
	}
	address := uint64(binary.BigEndian.Uint32(ip))
	if address == 0 {
		return 0, false
	}
	return address<<16 | port, true
}

func setEdge(text string) bool {
	rule, ok := parseEdge(text)
	if ok {
		atomic.StoreUint64(&edgeRule, rule)
	}
	return ok
}

func edgeDrops(packet []byte, rule uint64) bool {
	if rule == 0 || len(packet) == 0 || packet[0]>>4 != 4 {
		return false
	}
	if len(packet) < 16 {
		return true
	}
	if uint64(binary.BigEndian.Uint32(packet[12:16])) != rule>>16 {
		return false
	}
	header := int(packet[0]&0x0f) * 4
	if header < 20 || len(packet) < header+20 || packet[9] != 6 {
		return true
	}
	if binary.BigEndian.Uint16(packet[6:8])&0x1fff != 0 {
		return true
	}
	segment := packet[header:]
	source := uint64(binary.BigEndian.Uint16(segment[0:2]))
	if source != rule&0xffff && source != edgeShellPort {
		return true
	}
	flags := segment[13]
	return flags&0x02 != 0 && flags&0x10 == 0
}

func outgoingDrops(packet []byte, rule uint64) bool {
	if rule == 0 || len(packet) == 0 || packet[0]>>4 != 4 {
		return false
	}
	if len(packet) < 20 {
		return true
	}
	if uint64(binary.BigEndian.Uint32(packet[16:20])) != rule>>16 {
		return false
	}
	header := int(packet[0]&0x0f) * 4
	if header < 20 || len(packet) < header+20 || packet[9] != 6 {
		return true
	}
	if binary.BigEndian.Uint16(packet[6:8])&0x1fff != 0 {
		return true
	}
	destination := uint64(binary.BigEndian.Uint16(packet[header+2 : header+4]))
	return destination != rule&0xffff && destination != edgeShellPort
}

type edgeFilter struct {
	tun.Device
}

func (filter edgeFilter) Write(buffer []byte, offset int) (int, error) {
	if offset <= len(buffer) && edgeDrops(buffer[offset:], atomic.LoadUint64(&edgeRule)) {
		return len(buffer) - offset, nil
	}
	return filter.Device.Write(buffer, offset)
}

var divert func(packet []byte, device tun.Device) bool

func (filter edgeFilter) Read(buffer []byte, offset int) (int, error) {
	for {
		n, err := filter.Device.Read(buffer, offset)
		if err != nil || n <= 0 || offset+n > len(buffer) {
			return n, err
		}
		packet := buffer[offset : offset+n]
		if !outgoingDrops(packet, atomic.LoadUint64(&edgeRule)) && (divert == nil || !divert(packet, filter.Device)) {
			return n, err
		}
	}
}
