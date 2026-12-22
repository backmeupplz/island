package follow

import "golang.org/x/sys/unix"

func bindTo(socket, index int) error {
	return unix.SetsockoptInt(socket, unix.IPPROTO_IP, unix.IP_BOUND_IF, index)
}
