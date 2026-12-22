package main

import (
	"fmt"
	"os"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	consentWait = 5 * time.Minute
	// What the prompt's process exits with, offset so that neither a crash nor a kill reads as a yes.
	consentCode = 0x15A0

	consentUnanswered = 7

	// The prompt runs as the user, as Windows Hello is theirs, but their other programs may not touch it: SYSTEM owns the
	// process, and everyone else may ask only what it is and how it was started.
	consentAccess = "O:SYG:SYD:P(A;;GA;;;SY)(A;;0x1000;;;AU)"
	highIntegrity = "S-1-16-12288"
)

var consentAnswers = map[uint32]string{
	1: "Windows Hello is not on this machine, so nobody can confirm",
	2: "Windows Hello is not set up for this user, so nobody can confirm",
	3: "Windows Hello is turned off by policy, so nobody can confirm",
	4: "Windows Hello is busy",
	5: "Windows Hello did not recognise the owner",
	6: "the owner did not confirm",

	uint32(windows.WAIT_TIMEOUT): "the owner did not confirm in time",
}

func askOwner(asking caller, reason string) error {
	var session, token windows.Token
	if err := windows.WTSQueryUserToken(asking.session, &session); err != nil {
		return fmt.Errorf("nobody is signed in where the app runs: %w", err)
	}
	defer session.Close()
	user, err := session.GetTokenUser()
	if err != nil {
		return err
	}
	if user.User.Sid.String() != asking.user {
		return fmt.Errorf("the app does not run as the user signed in there")
	}
	if err := windows.DuplicateTokenEx(session, windows.TOKEN_ALL_ACCESS, nil, windows.SecurityImpersonation, windows.TokenPrimary, &token); err != nil {
		return err
	}
	defer token.Close()
	level, err := windows.StringToSid(highIntegrity)
	if err != nil {
		return err
	}
	label := windows.Tokenmandatorylabel{Label: windows.SIDAndAttributes{Sid: level, Attributes: windows.SE_GROUP_INTEGRITY}}
	if err := windows.SetTokenInformation(token, windows.TokenIntegrityLevel, (*byte)(unsafe.Pointer(&label)), label.Size()); err != nil {
		return fmt.Errorf("the prompt cannot be protected: %w", err)
	}
	code, err := runConsent(token, reason)
	switch {
	case err != nil:
		return fmt.Errorf("Windows Hello could not ask: %w", err)
	case code == consentCode:
		return nil
	case consentAnswers[code-consentCode] != "":
		return fmt.Errorf("%s", consentAnswers[code-consentCode])
	default:
		return fmt.Errorf("Windows Hello could not ask: the prompt ended with %#x", code)
	}
}

func runConsent(token windows.Token, reason string) (uint32, error) {
	program, err := os.Executable()
	if err != nil {
		return 0, err
	}
	descriptor, err := windows.SecurityDescriptorFromString(consentAccess)
	if err != nil {
		return 0, err
	}
	access := &windows.SecurityAttributes{SecurityDescriptor: descriptor}
	access.Length = uint32(unsafe.Sizeof(*access))
	line, err := windows.UTF16PtrFromString(windows.ComposeCommandLine([]string{program, "consent", strings.ReplaceAll(reason, "\x00", " ")}))
	if err != nil {
		return 0, err
	}
	name, err := windows.UTF16PtrFromString(program)
	if err != nil {
		return 0, err
	}
	system, err := windows.GetSystemDirectory()
	if err != nil {
		return 0, err
	}
	at, err := windows.UTF16PtrFromString(system)
	if err != nil {
		return 0, err
	}
	desktop, err := windows.UTF16PtrFromString(`winsta0\default`)
	if err != nil {
		return 0, err
	}
	// No environment is given, so the prompt inherits the service's: the user's own could name other programs for it to load.
	startup := &windows.StartupInfo{Desktop: desktop}
	startup.Cb = uint32(unsafe.Sizeof(*startup))
	var made windows.ProcessInformation
	if err := windows.CreateProcessAsUser(token, name, line, access, access, false, windows.CREATE_NO_WINDOW, nil, at, startup, &made); err != nil {
		return 0, err
	}
	defer windows.CloseHandle(made.Process)
	windows.CloseHandle(made.Thread)
	ended, err := windows.WaitForSingleObject(made.Process, uint32(consentWait/time.Millisecond))
	if err != nil {
		return 0, err
	}
	if ended == uint32(windows.WAIT_TIMEOUT) {
		return consentCode + ended, windows.TerminateProcess(made.Process, 1)
	}
	var code uint32
	err = windows.GetExitCodeProcess(made.Process, &code)
	return code, err
}

var (
	runtimeDLL       = windows.NewLazySystemDLL("combase.dll")
	runtimeStart     = runtimeDLL.NewProc("RoInitialize")
	runtimeFactory   = runtimeDLL.NewProc("RoGetActivationFactory")
	runtimeString    = runtimeDLL.NewProc("WindowsCreateString")
	userDLL          = windows.NewLazySystemDLL("user32.dll")
	createWindow     = userDLL.NewProc("CreateWindowExW")
	bringForward     = userDLL.NewProc("SetForegroundWindow")
	systemMetrics    = userDLL.NewProc("GetSystemMetrics")
	peekMessage      = userDLL.NewProc("PeekMessageW")
	dispatchMessage  = userDLL.NewProc("DispatchMessageW")
	verifierInterop  = windows.GUID{Data1: 0x39e050c3, Data2: 0x4e74, Data3: 0x441a, Data4: [8]byte{0x8d, 0xc0, 0xb8, 0x11, 0x04, 0xdf, 0x94, 0x9c}}
	verifierAnswer   = windows.GUID{Data1: 0xfd596ffd, Data2: 0x2318, Data3: 0x558f, Data4: [8]byte{0x9d, 0xbe, 0xd2, 0x1d, 0xf4, 0x37, 0x64, 0xa5}}
	asyncInformation = windows.GUID{Data1: 0x00000036, Data4: [8]byte{0xc0, 0, 0, 0, 0, 0, 0, 0x46}}
)

const (
	verifierClass = "Windows.Security.Credentials.UI.UserConsentVerifier"

	methodQuery       = 0
	methodVerify      = 6
	methodAsyncStatus = 7
	methodAnswer      = 8

	asyncStarted   = 0
	asyncCompleted = 1

	windowPopup       = 0x80000000
	windowVisible     = 0x10000000
	windowTopmost     = 0x00000008
	windowTool        = 0x00000080
	metricWidth       = 0
	metricHeight      = 1
	messageRemove     = 1
	answerPollEvery   = 50 * time.Millisecond
	messageStructSize = 48
)

type object struct{ methods *[16]uintptr }

// The pointers given are uintptrs by the time call has them, so without this the stack they point into could move.
//
//go:uintptrescapes
func (each *object) call(method int, given ...uintptr) error {
	code, _, _ := syscall.SyscallN(each.methods[method], append([]uintptr{uintptr(unsafe.Pointer(each))}, given...)...)
	return result(code)
}

func result(code uintptr) error {
	if int32(code) < 0 {
		return syscall.Errno(uint32(code))
	}
	return nil
}

func handleString(text string) (uintptr, error) {
	units, err := windows.UTF16FromString(text)
	if err != nil {
		return 0, err
	}
	var handle uintptr
	code, _, _ := runtimeString.Call(uintptr(unsafe.Pointer(&units[0])), uintptr(len(units)-1), uintptr(unsafe.Pointer(&handle)))
	return handle, result(code)
}

// consent is the prompt's process: it asks Windows Hello for the owner and exits with the answer.
func consent(reason string) (uint32, error) {
	runtime.LockOSThread()
	if code, _, _ := runtimeStart.Call(0); result(code) != nil {
		return 0, result(code)
	}
	class, err := handleString(verifierClass)
	if err != nil {
		return 0, err
	}
	message, err := handleString(reason)
	if err != nil {
		return 0, err
	}
	var verifier, asked, information *object
	if code, _, _ := runtimeFactory.Call(class, uintptr(unsafe.Pointer(&verifierInterop)), uintptr(unsafe.Pointer(&verifier))); result(code) != nil {
		return 0, result(code)
	}
	window, err := promptWindow()
	if err != nil {
		return 0, err
	}
	if err := verifier.call(methodVerify, window, message, uintptr(unsafe.Pointer(&verifierAnswer)), uintptr(unsafe.Pointer(&asked))); err != nil {
		return 0, err
	}
	if err := asked.call(methodQuery, uintptr(unsafe.Pointer(&asyncInformation)), uintptr(unsafe.Pointer(&information))); err != nil {
		return 0, err
	}
	var pending [messageStructSize]byte
	for {
		for {
			if waiting, _, _ := peekMessage.Call(uintptr(unsafe.Pointer(&pending)), 0, 0, 0, messageRemove); waiting == 0 {
				break
			}
			dispatchMessage.Call(uintptr(unsafe.Pointer(&pending)))
		}
		status := int32(asyncStarted)
		if err := information.call(methodAsyncStatus, uintptr(unsafe.Pointer(&status))); err != nil {
			return 0, err
		}
		if status == asyncCompleted {
			answer := uint32(consentUnanswered)
			err := asked.call(methodAnswer, uintptr(unsafe.Pointer(&answer)))
			return answer, err
		}
		if status != asyncStarted {
			return 0, fmt.Errorf("the prompt failed with status %d", status)
		}
		time.Sleep(answerPollEvery)
	}
}

// The prompt centres itself on a window of ours, so there is one, a single pixel in the middle of the screen.
func promptWindow() (uintptr, error) {
	class, err := windows.UTF16PtrFromString("Static")
	if err != nil {
		return 0, err
	}
	title, err := windows.UTF16PtrFromString("island")
	if err != nil {
		return 0, err
	}
	width, _, _ := systemMetrics.Call(metricWidth)
	height, _, _ := systemMetrics.Call(metricHeight)
	window, _, err := createWindow.Call(windowTopmost|windowTool, uintptr(unsafe.Pointer(class)), uintptr(unsafe.Pointer(title)), windowPopup|windowVisible, width/2, height/2, 1, 1, 0, 0, 0, 0)
	if window == 0 {
		return 0, err
	}
	bringForward.Call(window)
	return window, nil
}
