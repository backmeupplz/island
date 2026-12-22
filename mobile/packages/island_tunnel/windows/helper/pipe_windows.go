package main

import (
	"errors"
	"fmt"
	"net"
	"os"
	"runtime"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.zx2c4.com/wireguard/ipc/namedpipe"
)

const (
	pipeName = `\\.\pipe\island\tunnel`
	// SYSTEM serves; administrators and users at the machine read and write, but may not add an instance of their own
	// (FILE_CREATE_PIPE_INSTANCE, 0x4) that would answer the app in the helper's place. GENERIC_WRITE asks for that right
	// too, so a client opens the pipe for FILE_WRITE_DATA.
	pipeAccess = "O:SYG:SYD:P(A;;GA;;;SY)(A;;0x12019b;;;BA)(A;;0x12019b;;;IU)"

	busyWait  = 2 * time.Second
	busyEvery = 10 * time.Millisecond
)

var impersonateClient = windows.NewLazySystemDLL("advapi32.dll").NewProc("ImpersonateNamedPipeClient")

func listen(path, access string) (net.Listener, error) {
	descriptor, err := windows.SecurityDescriptorFromString(access)
	if err != nil {
		return nil, err
	}
	return (&namedpipe.ListenConfig{SecurityDescriptor: descriptor}).Listen(path)
}

func (served *daemon) accept(listener net.Listener) error {
	for {
		connection, err := listener.Accept()
		if errors.Is(err, net.ErrClosed) {
			return nil
		}
		if err != nil {
			return err
		}
		pipe := connection.(interface{ Handle() windows.Handle }).Handle()
		go served.talk(connection, func() (caller, error) { return callerOf(pipe) })
	}
}

func callerOf(pipe windows.Handle) (caller, error) {
	var token windows.Token
	runtime.LockOSThread()
	if ok, _, err := impersonateClient.Call(uintptr(pipe)); ok == 0 {
		runtime.UnlockOSThread()
		return caller{}, err
	}
	err := windows.OpenThreadToken(windows.CurrentThread(), windows.TOKEN_QUERY, true, &token)
	if reverted := windows.RevertToSelf(); reverted != nil {
		// The thread still acts as the caller, so it stays locked and dies with this goroutine.
		return caller{}, reverted
	}
	runtime.UnlockOSThread()
	if err != nil {
		return caller{}, err
	}
	defer token.Close()
	user, err := token.GetTokenUser()
	if err != nil {
		return caller{}, err
	}
	var session, size uint32
	if err := windows.GetTokenInformation(token, windows.TokenSessionId, (*byte)(unsafe.Pointer(&session)), 4, &size); err != nil {
		return caller{}, err
	}
	return caller{user: user.User.Sid.String(), session: session}, nil
}

func open(path string) (windows.Handle, error) {
	name, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return 0, err
	}
	for late := time.Now().Add(busyWait); ; time.Sleep(busyEvery) {
		pipe, err := windows.CreateFile(name, windows.GENERIC_READ|windows.FILE_WRITE_DATA, 0, nil, windows.OPEN_EXISTING, windows.SECURITY_SQOS_PRESENT|windows.SECURITY_IDENTIFICATION, 0)
		if err != windows.ERROR_PIPE_BUSY || time.Now().After(late) {
			return pipe, err
		}
	}
}

func dial(path string) (*os.File, error) {
	pipe, err := open(path)
	if err != nil {
		return nil, fmt.Errorf("the helper does not answer on %s: %w", path, err)
	}
	served, err := windows.GetSecurityInfo(pipe, windows.SE_KERNEL_OBJECT, windows.OWNER_SECURITY_INFORMATION)
	if err == nil {
		var owner *windows.SID
		if owner, _, err = served.Owner(); err == nil && !owner.IsWellKnown(windows.WinLocalSystemSid) {
			err = fmt.Errorf("%s is not the helper's: %s made it", path, owner)
		}
	}
	if err != nil {
		windows.CloseHandle(pipe)
		return nil, err
	}
	return os.NewFile(uintptr(pipe), path), nil
}
