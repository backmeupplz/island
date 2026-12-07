package main

import (
	"errors"
	"strconv"
	"strings"

	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/ipc"
)

type logf func(format string, args ...interface{})

func listenPort(dev *device.Device) uint16 {
	settings, err := dev.IpcGet()
	if err != nil {
		return 0
	}
	return portIn(settings)
}

func portIn(settings string) uint16 {
	for _, line := range strings.Split(settings, "\n") {
		if strings.HasPrefix(line, "listen_port=") {
			port, err := strconv.ParseUint(strings.TrimPrefix(line, "listen_port="), 10, 16)
			if err == nil {
				return uint16(port)
			}
		}
	}
	return 0
}

func withPort(settings string, port uint16) string {
	lines := strings.Split(settings, "\n")
	for index, line := range lines {
		if strings.HasPrefix(line, "listen_port=") {
			lines[index] = "listen_port=" + strconv.FormatUint(uint64(port), 10)
		}
	}
	return strings.Join(lines, "\n")
}

func up(dev *device.Device, wanted uint16, log logf) error {
	err := dev.Up()
	if err == nil {
		return nil
	}
	if retry := dev.IpcSet("listen_port=0\n"); retry != nil {
		return retry
	}
	if retry := dev.Up(); retry != nil {
		return retry
	}
	port := listenPort(dev)
	if port == 0 {
		return errors.New("no UDP socket is bound")
	}
	log("listen port %d could not be bound (%v): listening on %d instead", wanted, err, port)
	return nil
}

func configure(dev *device.Device, settings string, log logf) error {
	before := listenPort(dev)
	err := dev.IpcSet(settings)
	var failed *device.IPCError
	if !errors.As(err, &failed) || failed.ErrorCode() != ipc.IpcErrorPortInUse {
		return err
	}
	fallback := before
	if fallback == portIn(settings) {
		fallback = 0
	}
	if retry := dev.IpcSet(withPort(settings, fallback)); retry != nil {
		return retry
	}
	port := listenPort(dev)
	if port == 0 {
		return errors.New("no UDP socket is bound")
	}
	log("listen port %d could not be bound (%v): listening on %d instead", portIn(settings), err, port)
	return nil
}
