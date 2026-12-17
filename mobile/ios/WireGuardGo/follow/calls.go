package follow

import (
	"bytes"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/keepalive"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
)

// The extension's own sockets bypass its tunnel, so every call to an island
// address is bound to the interface that carries the device's island address;
// a call before the tunnel has that address fails rather than leave unbound.
var dialer = boundDialer

func boundDialer(island string) func(context.Context, string) (net.Conn, error) {
	return func(ctx context.Context, address string) (net.Conn, error) {
		index := tunnelIndex(island)
		if index == 0 {
			return nil, fmt.Errorf("no interface carries the island address %s yet", island)
		}
		dialer := net.Dialer{Timeout: 10 * time.Second, Control: func(_, _ string, raw syscall.RawConn) error {
			var failed error
			err := raw.Control(func(fd uintptr) {
				failed = unix.SetsockoptInt(int(fd), unix.IPPROTO_IP, unix.IP_BOUND_IF, index)
			})
			return errors.Join(err, failed)
		}}
		return dialer.DialContext(ctx, "tcp", address)
	}
}

// publicDial reaches the edge's public address, where Enrolment is served. It
// is not bound to the tunnel: a rejoin must get through while the edge link is
// out of step, and the extension's own sockets bypass its tunnel anyway.
var publicDial = func(ctx context.Context, address string) (net.Conn, error) {
	dialer := net.Dialer{Timeout: 10 * time.Second}
	return dialer.DialContext(ctx, "tcp", address)
}

func tunnelIndex(own string) int {
	want, err := netip.ParseAddr(own)
	if err != nil {
		return 0
	}
	faces, err := net.Interfaces()
	if err != nil {
		return 0
	}
	for _, face := range faces {
		addresses, _ := face.Addrs()
		for _, address := range addresses {
			if prefix, err := netip.ParsePrefix(address.String()); err == nil && prefix.Addr() == want {
				return face.Index
			}
		}
	}
	return 0
}

func target(host string, port int) string {
	return net.JoinHostPort(host, strconv.Itoa(port))
}

// pinnedTLS trusts exactly the certificate the network descriptor pins.
func pinnedTLS(pem string) credentials.TransportCredentials {
	want := sha256.Sum256(PemDer(pem))
	return credentials.NewTLS(&tls.Config{
		InsecureSkipVerify: true,
		VerifyPeerCertificate: func(raw [][]byte, _ [][]*x509.Certificate) error {
			if len(raw) == 0 {
				return errors.New("the edge presented no certificate")
			}
			got := sha256.Sum256(raw[0])
			if !bytes.Equal(got[:], want[:]) {
				return errors.New("the edge's certificate is not the pinned one")
			}
			return nil
		},
	})
}

// islandConn reaches the edge's coordinator over TLS through the tunnel and
// tags every call with the device's edge base key.
func islandConn(at *Deployment, island, base string) (*grpc.ClientConn, error) {
	tag := func(ctx context.Context, method string) context.Context {
		return metadata.AppendToOutgoingContext(ctx, "island-call", CallValue(base, method, time.Now().Unix()))
	}
	return grpc.NewClient(
		target(at.EdgeAddress, at.CoordinatorPort),
		grpc.WithTransportCredentials(pinnedTLS(at.Certificate)),
		grpc.WithContextDialer(dialer(island)),
		grpc.WithUnaryInterceptor(func(ctx context.Context, method string, req, reply any, cc *grpc.ClientConn, invoker grpc.UnaryInvoker, opts ...grpc.CallOption) error {
			return invoker(tag(ctx, method), method, req, reply, cc, opts...)
		}),
		grpc.WithStreamInterceptor(func(ctx context.Context, desc *grpc.StreamDesc, cc *grpc.ClientConn, method string, streamer grpc.Streamer, opts ...grpc.CallOption) (grpc.ClientStream, error) {
			return streamer(tag(ctx, method), desc, cc, method, opts...)
		}),
		grpc.WithKeepaliveParams(keepalive.ClientParameters{Time: 30 * time.Second, Timeout: 10 * time.Second, PermitWithoutStream: true}),
	)
}

// plainConn reaches the hub's agent or a machine in plaintext through the tunnel.
func plainConn(host string, port int, island string) (*grpc.ClientConn, error) {
	return grpc.NewClient(
		target(host, port),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
		grpc.WithContextDialer(dialer(island)),
	)
}

// described is the error text the app shows, as Dart's described().
func described(err error) string {
	if found, ok := status.FromError(err); ok {
		if found.Message() != "" {
			return found.Message()
		}
		return found.Code().String()
	}
	return err.Error()
}
