package main

import (
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"time"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/eventlog"
	"golang.org/x/sys/windows/svc/mgr"
)

const (
	serviceName  = "IslandTunnel"
	stopWait     = 20 * time.Second
	stateAccess  = "O:SYG:SYD:PAI(A;OICI;FA;;;SY)"
	resumedPower = 0x12
	eventID      = 1
)

type settings struct {
	pipe        string
	network     string
	state       string
	forgetAfter time.Duration
}

func run(chosen settings) error {
	asService, err := svc.IsWindowsService()
	if err != nil {
		return err
	}
	if asService {
		return svc.Run(serviceName, &service{chosen})
	}
	served, err := start(chosen, log.New(os.Stderr, "", 0).Print)
	if err != nil {
		return err
	}
	return <-served.ended
}

type running struct {
	*daemon
	ended chan error
	stop  func()
}

func start(chosen settings, journal func(...any)) (*running, error) {
	if err := keepState(chosen.state); err != nil {
		return nil, fmt.Errorf("the state directory cannot be kept: %w", err)
	}
	through := &ntTunnel{name: chosen.network}
	if err := through.resolve(nil); err != nil {
		return nil, fmt.Errorf("DNS cannot be handed back to the network: %w", err)
	}
	served := newDaemon(through, &state{directory: chosen.state}, askOwner, func(text string) { journal(text) }, chosen.forgetAfter)
	listener, err := listen(chosen.pipe, pipeAccess)
	if err != nil {
		return nil, err
	}
	stopped := make(chan struct{})
	if err := served.watchNetwork(chosen.network, stopped); err != nil {
		listener.Close()
		return nil, err
	}
	ended := make(chan error, 1)
	go served.monitor(stopped)
	go func() { ended <- served.accept(listener) }()
	served.journal("serving " + chosen.pipe)
	return &running{served, ended, func() {
		close(stopped)
		listener.Close()
		served.stop()
	}}, nil
}

func keepState(directory string) error {
	descriptor, err := windows.SecurityDescriptorFromString(stateAccess)
	if err != nil {
		return err
	}
	owner, _, err := descriptor.Owner()
	if err != nil {
		return err
	}
	access, _, err := descriptor.DACL()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(directory, 0o700); err != nil {
		return err
	}
	return windows.SetNamedSecurityInfo(directory, windows.SE_FILE_OBJECT, windows.OWNER_SECURITY_INFORMATION|windows.DACL_SECURITY_INFORMATION|windows.PROTECTED_DACL_SECURITY_INFORMATION, owner, nil, access, nil)
}

type service struct{ chosen settings }

func (each *service) Execute(_ []string, requests <-chan svc.ChangeRequest, statuses chan<- svc.Status) (bool, uint32) {
	statuses <- svc.Status{State: svc.StartPending}
	events, err := eventlog.Open(serviceName)
	if err != nil {
		return true, 1
	}
	defer events.Close()
	served, err := start(each.chosen, func(said ...any) { events.Info(eventID, fmt.Sprint(said...)) })
	if err != nil {
		events.Error(eventID, err.Error())
		return true, 2
	}
	now := svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown | svc.AcceptPowerEvent}
	statuses <- now
	for {
		select {
		case err := <-served.ended:
			events.Error(eventID, fmt.Sprintf("the pipe is gone: %v", err))
			served.stop()
			return true, 3
		case request := <-requests:
			switch request.Cmd {
			case svc.Interrogate:
				statuses <- now
			case svc.PowerEvent:
				if request.EventType == resumedPower {
					go served.woke("the machine woke from sleep")
				}
			case svc.Stop, svc.Shutdown:
				statuses <- svc.Status{State: svc.StopPending, WaitHint: uint32(stopWait / time.Millisecond)}
				served.stop()
				return false, 0
			}
		}
	}
}

func home() (string, error) {
	programs, err := windows.KnownFolderPath(windows.FOLDERID_ProgramFiles, 0)
	return filepath.Join(programs, "island"), err
}

func install() error {
	manager, err := mgr.Connect()
	if err != nil {
		return fmt.Errorf("run this as an administrator: %w", err)
	}
	defer manager.Disconnect()
	program, err := os.Executable()
	if err != nil {
		return err
	}
	kept, err := home()
	if err != nil {
		return err
	}
	placed := filepath.Join(kept, "island-helper.exe")
	existing, err := manager.OpenService(serviceName)
	if err == nil {
		defer existing.Close()
		if err := stopService(existing); err != nil {
			return err
		}
	}
	if err := os.MkdirAll(kept, 0o755); err != nil {
		return err
	}
	if program != placed {
		for from, to := range map[string]string{program: placed, filepath.Join(filepath.Dir(program), "wireguard.dll"): filepath.Join(kept, "wireguard.dll")} {
			if err := place(from, to); err != nil {
				return err
			}
		}
	}
	if existing == nil {
		existing, err = manager.CreateService(serviceName, placed, mgr.Config{
			StartType:    mgr.StartAutomatic,
			DisplayName:  "island tunnel helper",
			Description:  "Sets up the island app's WireGuard tunnel and keeps its keys.",
			Dependencies: []string{"Nsi", "TcpIp", "BFE"},
		}, "run")
		if err != nil {
			return err
		}
		defer existing.Close()
	}
	again := mgr.RecoveryAction{Type: mgr.ServiceRestart, Delay: 5 * time.Second}
	if err := existing.SetRecoveryActions([]mgr.RecoveryAction{again, again, again}, 60); err != nil {
		return err
	}
	if err := existing.SetRecoveryActionsOnNonCrashFailures(true); err != nil {
		return err
	}
	eventlog.Remove(serviceName)
	if err := eventlog.InstallAsEventCreate(serviceName, eventlog.Info|eventlog.Error); err != nil {
		return err
	}
	return existing.Start()
}

func place(from, to string) error {
	source, err := os.Open(from)
	if err != nil {
		return err
	}
	defer source.Close()
	// A program still on its way out can be renamed, though not written.
	aside := to + ".old"
	if err := os.Rename(to, aside); err == nil {
		defer os.Remove(aside)
	}
	target, err := os.Create(to)
	if err != nil {
		return err
	}
	_, err = io.Copy(target, source)
	return errors.Join(err, target.Close())
}

func stopService(each *mgr.Service) error {
	status, err := each.Control(svc.Stop)
	if err == windows.ERROR_SERVICE_NOT_ACTIVE {
		return nil
	}
	for late := time.Now().Add(stopWait); err == nil && status.State != svc.Stopped; status, err = each.Query() {
		if time.Now().After(late) {
			return fmt.Errorf("the helper that runs now does not stop")
		}
		time.Sleep(100 * time.Millisecond)
	}
	return err
}

func uninstall() error {
	manager, err := mgr.Connect()
	if err != nil {
		return fmt.Errorf("run this as an administrator: %w", err)
	}
	defer manager.Disconnect()
	existing, err := manager.OpenService(serviceName)
	if err != nil {
		return err
	}
	defer existing.Close()
	if err := stopService(existing); err != nil {
		return err
	}
	return errors.Join(existing.Delete(), eventlog.Remove(serviceName))
}
