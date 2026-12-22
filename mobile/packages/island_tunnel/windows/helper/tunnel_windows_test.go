package main

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strconv"
	"testing"
	"time"

	"golang.org/x/sys/windows"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/adapters/gonet"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv4"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
)

const testSwitch = "ISLAND_TEST_TUNNEL"

// Another end of the tunnel, WireGuard and its network stack both inside this process.
type farEnd struct {
	*netstack.Net
	public string
	port   uint16
}

func newFarEnd(t *testing.T, address string, member string) farEnd {
	t.Helper()
	private, public := testKeyPair(t)
	through, inside, err := netstack.CreateNetTUN([]netip.Addr{netip.MustParseAddr(address)}, nil, 1420)
	if err != nil {
		t.Fatal(err)
	}
	made := device.NewDevice(through, conn.NewDefaultBind(), device.NewLogger(device.LogLevelError, address+" "))
	t.Cleanup(made.Close)
	if err := made.IpcSet(fmt.Sprintf("private_key=%s\npublic_key=%s\nallowed_ip=10.77.0.10/32\n", hexKey(t, private), hexKey(t, member))); err != nil {
		t.Fatal(err)
	}
	if err := made.Up(); err != nil {
		t.Fatal(err)
	}
	shown, err := made.IpcGet()
	if err != nil {
		t.Fatal(err)
	}
	end := farEnd{Net: inside, public: public}
	if _, err := fmt.Sscanf(shown[len("private_key=")+65:], "listen_port=%d", &end.port); err != nil {
		t.Fatal(err)
	}
	return end
}

func hexKey(t *testing.T, text string) string {
	t.Helper()
	key, err := parseKey(text)
	if err != nil {
		t.Fatal(err)
	}
	return hex.EncodeToString(key[:])
}

func (end farEnd) serve(t *testing.T, port int) net.Listener {
	t.Helper()
	listener, err := end.ListenTCP(&net.TCPAddr{Port: port})
	if err != nil {
		t.Fatal(err)
	}
	go acceptAll(listener)
	return listener
}

// Netstack does not say which port a connection comes from, so this asks the stack inside it.
func (end farEnd) dialFrom(port uint16) func(context.Context, string, string) (net.Conn, error) {
	inside := *(**stack.Stack)(reflect.ValueOf(end.Net).Elem().FieldByName("stack").Addr().UnsafePointer())
	return func(limited context.Context, _, address string) (net.Conn, error) {
		to := netip.MustParseAddrPort(address)
		return gonet.DialTCPWithBind(limited, inside, tcpip.FullAddress{NIC: 1, Port: port}, tcpip.FullAddress{NIC: 1, Addr: tcpip.AddrFromSlice(to.Addr().AsSlice()), Port: to.Port()}, ipv4.ProtocolNumber)
	}
}

// Whether a datagram sent to the end's address on this port gets there.
func (end farEnd) hears(t *testing.T, address string, port int) bool {
	t.Helper()
	listener, err := end.ListenUDP(&net.UDPAddr{Port: port})
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	sender, err := net.Dial("udp", net.JoinHostPort(address, strconv.Itoa(port)))
	if err != nil {
		t.Fatal(err)
	}
	defer sender.Close()
	sender.Write([]byte("island"))
	listener.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, _, err = listener.ReadFrom(make([]byte, 16))
	return err == nil
}

func acceptAll(listener net.Listener) {
	for {
		connection, err := listener.Accept()
		if err != nil {
			return
		}
		connection.Write([]byte("island"))
		connection.Close()
	}
}

func reaches(dial func(context.Context, string, string) (net.Conn, error), address string) error {
	limited, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	connection, err := dial(limited, "tcp", address)
	if err != nil {
		return err
	}
	defer connection.Close()
	connection.SetReadDeadline(time.Now().Add(3 * time.Second))
	said, err := io.ReadAll(connection)
	if err == nil && string(said) != "island" {
		err = fmt.Errorf("it said %q", said)
	}
	return err
}

func (end farEnd) answerNames(t *testing.T, address netip.Addr) {
	t.Helper()
	asked, err := end.ListenUDP(&net.UDPAddr{Port: 53})
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		question := make([]byte, 512)
		for {
			size, from, err := asked.ReadFrom(question)
			if err != nil {
				return
			}
			answer := append([]byte{}, question[:size]...)
			answer[2], answer[3], answer[10], answer[11] = 0x81, 0x80, 0, 0
			at := 12
			for at < size && answer[at] != 0 {
				at += int(answer[at]) + 1
			}
			answer = answer[:at+5]
			if answer[at+2] == 1 {
				answer[7] = 1
				answer = append(answer, 0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 5, 0, 4)
				answer = append(answer, address.AsSlice()...)
			}
			asked.WriteTo(answer, from)
		}
	}()
}

func eventually(t *testing.T, what string, within time.Duration, check func() error) {
	t.Helper()
	var err error
	for late := time.Now().Add(within); time.Now().Before(late); time.Sleep(200 * time.Millisecond) {
		if err = check(); err == nil {
			return
		}
	}
	t.Fatalf("%s: %v", what, err)
}

func TestTheTunnelThroughWireGuardNT(t *testing.T) {
	if os.Getenv(testSwitch) == "" {
		t.Skip("set " + testSwitch + "=1 as an administrator, with wireguard.dll beside the test program: it changes this machine's network")
	}
	program, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	rule := "island helper test"
	if said, err := exec.Command("netsh", "advfirewall", "firewall", "add", "rule", "name="+rule, "dir=in", "action=allow", "program="+program).CombinedOutput(); err != nil {
		t.Fatal(err, string(said))
	}
	t.Cleanup(func() { exec.Command("netsh", "advfirewall", "firewall", "delete", "rule", "name="+rule).Run() })

	private, public := testKeyPair(t)
	home, edge := newFarEnd(t, "10.77.0.1", public), newFarEnd(t, "10.77.0.3", public)
	home.serve(t, 9000)
	echoing, err := home.ListenTCP(&net.TCPAddr{Port: 9001})
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		for {
			connection, err := echoing.Accept()
			if err != nil {
				return
			}
			go func() { io.Copy(connection, connection); connection.Close() }()
		}
	}()
	home.answerNames(t, netip.MustParseAddr("10.77.0.42"))
	coordinator := edge.serve(t, 7400)
	edge.serve(t, 8080)
	listener, err := net.Listen("tcp4", ":9100")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go acceptAll(listener)

	through := &ntTunnel{name: "island-test"}
	served := newDaemon(through, &state{directory: t.TempDir()}, func(caller, string) error { return nil }, func(text string) { t.Log(text) }, time.Minute)
	stopped := make(chan struct{})
	if err := served.watchNetwork("island-test", stopped); err != nil {
		t.Fatal(err)
	}
	go served.monitor(stopped)
	defer func() { close(stopped); served.stop() }()
	asking := caller{user: "tester"}
	peer := func(end farEnd, allowed string) string {
		return fmt.Sprintf("\n[Peer]\nPublicKey = %s\nAllowedIPs = %s\nEndpoint = 127.0.0.1:%d\nPersistentKeepalive = 5\n", end.public, allowed, end.port)
	}
	config := "[Interface]\nPrivateKey = " + private + "\nAddress = 10.77.0.10/24\nDNS = 10.77.0.1\n" + peer(home, "10.77.0.0/24") + peer(edge, "10.77.0.3/32")
	if _, err := served.apply(asking, config, "10.77.0.3"); err != nil {
		t.Fatal(err)
	}
	out := (&net.Dialer{}).DialContext

	eventually(t, "home answers", 20*time.Second, func() error { return reaches(out, "10.77.0.1:9000") })
	eventually(t, "the edge's service answers", 20*time.Second, func() error { return reaches(out, "10.77.0.3:7400") })
	if reaches(out, "10.77.0.3:8080") == nil {
		t.Error("the edge's other port answers")
	}
	if !home.hears(t, "10.77.0.1", 7400) || edge.hears(t, "10.77.0.3", 7400) {
		t.Error("a datagram reaches the edge, or none reaches home")
	}
	if err := reaches(home.DialContext, "10.77.0.10:9100"); err != nil {
		t.Error("home does not reach the member:", err)
	}
	if reaches(edge.DialContext, "10.77.0.10:9100") == nil {
		t.Error("the edge opens a connection to the member")
	}
	coordinator.Close()
	if err := reaches(home.dialFrom(7400), "10.77.0.10:9100"); err != nil {
		t.Error("home does not reach the member from port 7400:", err)
	}
	if reaches(edge.dialFrom(7400), "10.77.0.10:9100") == nil {
		t.Error("the edge opens a connection to the member from its service's port")
	}

	eventually(t, "names go to home", 20*time.Second, func() error {
		limited, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		found, err := net.DefaultResolver.LookupHost(limited, fmt.Sprintf("probe%d.island.example", time.Now().UnixNano()))
		if err == nil && (len(found) != 1 || found[0] != "10.77.0.42") {
			err = fmt.Errorf("the name is %v", found)
		}
		return err
	})

	held, err := out(context.Background(), "tcp", "10.77.0.1:9001")
	if err != nil {
		t.Fatal(err)
	}
	defer held.Close()
	held.SetDeadline(time.Now().Add(30 * time.Second))
	third, _ := testKeyPair(t)
	_, stranger := testKeyPair(t)
	wider := config + "\n[Peer]\nPublicKey = " + stranger + "\nPresharedKey = " + third + "\nAllowedIPs = 10.77.0.11/32\n"
	if _, err := served.apply(asking, wider, "10.77.0.3"); err != nil {
		t.Fatal(err)
	}
	sent := bytes.Repeat([]byte("island"), 200_000)
	go held.Write(sent)
	echoed := make([]byte, len(sent))
	if _, err := io.ReadFull(held, echoed); err != nil || !bytes.Equal(echoed, sent) {
		t.Errorf("a connection does not outlive an apply in place: %v", err)
	}
	if row, err := through.luid.IPInterface(windows.AF_INET); err != nil || row.NLMTU != tunnelMTU {
		t.Errorf("the tunnel's MTU is %d, %v", row.NLMTU, err)
	}
	if known, err := through.running(); err != nil || len(known) != 3 {
		t.Errorf("the driver holds %v, %v", known, err)
	}
	if _, err := served.apply(asking, config, "10.77.0.3"); err != nil {
		t.Fatal(err)
	}
	if known, err := through.running(); err != nil || len(known) != 2 {
		t.Errorf("the driver holds %v, %v", known, err)
	}

	served.guard.Lock()
	through.takeDown()
	served.guard.Unlock()
	eventually(t, "the tunnel comes back", 20*time.Second, func() error { return reaches(out, "10.77.0.1:9000") })

	if err := served.down(asking); err != nil {
		t.Fatal(err)
	}
	if reaches(out, "10.77.0.1:9000") == nil {
		t.Error("home answers with the tunnel down")
	}
	text := served.state.readLog("tester")
	t.Log(text)
}

func TestTheStateIsForSystemAlone(t *testing.T) {
	if !windows.GetCurrentProcessToken().IsElevated() {
		t.Skip("only an administrator can give a directory to SYSTEM")
	}
	directory := filepath.Join(t.TempDir(), "kept")
	if err := keepState(directory); err != nil {
		t.Fatal(err)
	}
	given, err := windows.GetNamedSecurityInfo(directory, windows.SE_FILE_OBJECT, windows.DACL_SECURITY_INFORMATION)
	if err != nil {
		t.Fatal(err)
	}
	if text := given.String(); text != "D:PAI(A;OICI;FA;;;SY)" {
		t.Errorf("the state directory is %s", text)
	}
}

func TestThePipeKnowsItsCaller(t *testing.T) {
	user, err := windows.GetCurrentProcessToken().GetTokenUser()
	if err != nil {
		t.Fatal(err)
	}
	own := user.User.Sid.String()
	path := `\\.\pipe\island\test-` + filepath.Base(t.TempDir()) + fmt.Sprint(os.Getpid())
	listener, err := listen(path, "D:P(A;;GA;;;"+own+")")
	if err != nil {
		t.Fatal(err)
	}
	served := newDaemon(&fakeTunnel{}, &state{directory: t.TempDir()}, nil, func(string) {}, time.Minute)
	go served.accept(listener)
	defer listener.Close()

	pipe, err := open(path)
	if err != nil {
		t.Fatal(err)
	}
	connection := os.NewFile(uintptr(pipe), path)
	defer connection.Close()
	for _, asked := range []string{`{"call":"secretWrite","key":"island.key","value":"kept"}`, `{"call":"secretRead","key":"island.key"}`} {
		if err := writeBytes(connection, []byte(asked)); err != nil {
			t.Fatal(err)
		}
		answer, err := readFrame(connection)
		if err != nil {
			t.Fatal(err)
		}
		t.Log(string(answer))
		var told struct{ Reply, Value string }
		if err := json.Unmarshal(answer, &told); err != nil || (told.Reply == "kept" && told.Value != "kept") || told.Reply == "error" {
			t.Errorf("%s answered %s", asked, answer)
		}
	}
	if _, err := os.Stat(served.state.path("secrets", own)); err != nil {
		t.Error("the secret is not kept for the caller:", err)
	}
	if _, err := dial(path); err == nil {
		t.Error("a pipe SYSTEM did not make is taken for the helper's")
	}
}
