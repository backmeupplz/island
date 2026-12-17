package main

import (
	"fmt"
	"net"
	"os"
	"testing"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

type quietTun struct {
	closed chan struct{}
	events chan tun.Event
}

func newQuietTun() *quietTun {
	return &quietTun{closed: make(chan struct{}), events: make(chan tun.Event)}
}

func (t *quietTun) File() *os.File { return nil }

func (t *quietTun) Read([]byte, int) (int, error) {
	<-t.closed
	return 0, os.ErrClosed
}

func (t *quietTun) Write(packet []byte, offset int) (int, error) { return len(packet) - offset, nil }

func (t *quietTun) Flush() error { return nil }

func (t *quietTun) MTU() (int, error) { return 1420, nil }

func (t *quietTun) Name() (string, error) { return "quiet", nil }

func (t *quietTun) Events() <-chan tun.Event { return t.events }

func (t *quietTun) Close() error {
	select {
	case <-t.closed:
	default:
		close(t.closed)
		close(t.events)
	}
	return nil
}

func quietDevice(t *testing.T) *device.Device {
	dev := device.NewDevice(newQuietTun(), conn.NewStdNetBind(), device.NewLogger(device.LogLevelSilent, ""))
	t.Cleanup(dev.Close)
	return dev
}

func taken(t *testing.T) uint16 {
	holder, err := net.ListenUDP("udp4", &net.UDPAddr{})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { holder.Close() })
	return uint16(holder.LocalAddr().(*net.UDPAddr).Port)
}

func free(t *testing.T) uint16 {
	probe, err := net.ListenUDP("udp4", &net.UDPAddr{})
	if err != nil {
		t.Fatal(err)
	}
	port := uint16(probe.LocalAddr().(*net.UDPAddr).Port)
	probe.Close()
	return port
}

func said(lines *[]string) logf {
	return func(format string, args ...interface{}) {
		*lines = append(*lines, fmt.Sprintf(format, args...))
	}
}

func TestUpKeepsAFreePort(t *testing.T) {
	dev := quietDevice(t)
	port := free(t)
	if err := dev.IpcSet(fmt.Sprintf("listen_port=%d\n", port)); err != nil {
		t.Fatal(err)
	}
	var lines []string
	if err := up(dev, port, said(&lines)); err != nil {
		t.Fatal(err)
	}
	if got := listenPort(dev); got != port {
		t.Fatalf("listening on %d, wanted %d", got, port)
	}
	if len(lines) != 0 {
		t.Fatalf("logged %v", lines)
	}
}

func TestUpBindsAnotherPortWhenItsOwnIsTaken(t *testing.T) {
	dev := quietDevice(t)
	port := taken(t)
	if err := dev.IpcSet(fmt.Sprintf("listen_port=%d\n", port)); err != nil {
		t.Fatal(err)
	}
	var lines []string
	if err := up(dev, port, said(&lines)); err != nil {
		t.Fatal(err)
	}
	got := listenPort(dev)
	if got == 0 || got == port {
		t.Fatalf("listening on %d with %d taken", got, port)
	}
	if len(lines) != 1 {
		t.Fatalf("logged %v", lines)
	}
}

func TestConfigureKeepsTheBoundPortWhenTheWantedOneIsTaken(t *testing.T) {
	dev := quietDevice(t)
	if err := up(dev, 0, said(new([]string))); err != nil {
		t.Fatal(err)
	}
	before := listenPort(dev)
	port := taken(t)
	var lines []string
	if err := configure(dev, fmt.Sprintf("listen_port=%d\nreplace_peers=true\n", port), said(&lines)); err != nil {
		t.Fatal(err)
	}
	if got := listenPort(dev); got != before {
		t.Fatalf("listening on %d, was %d", got, before)
	}
	if len(lines) != 1 {
		t.Fatalf("logged %v", lines)
	}
}

func TestConfigureMovesToAFreePort(t *testing.T) {
	dev := quietDevice(t)
	if err := up(dev, 0, said(new([]string))); err != nil {
		t.Fatal(err)
	}
	port := free(t)
	var lines []string
	if err := configure(dev, fmt.Sprintf("listen_port=%d\n", port), said(&lines)); err != nil {
		t.Fatal(err)
	}
	if got := listenPort(dev); got != port {
		t.Fatalf("listening on %d, wanted %d", got, port)
	}
	if len(lines) != 0 {
		t.Fatalf("logged %v", lines)
	}
}

func TestConfigurePassesOtherErrorsOn(t *testing.T) {
	dev := quietDevice(t)
	if err := configure(dev, "listen_port=soon\n", said(new([]string))); err == nil {
		t.Fatal("a malformed port was accepted")
	}
}

func TestWithPortReplacesOnlyTheListenPort(t *testing.T) {
	settings := "private_key=aa\nlisten_port=51861\nreplace_peers=true\n"
	if got := withPort(settings, 0); got != "private_key=aa\nlisten_port=0\nreplace_peers=true\n" {
		t.Fatalf("got %q", got)
	}
	if portIn(settings) != 51861 || portIn("replace_peers=true\n") != 0 {
		t.Fatal("the port was misread")
	}
}
