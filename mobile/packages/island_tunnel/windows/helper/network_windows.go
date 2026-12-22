package main

import (
	"fmt"
	"slices"
	"time"

	"golang.org/x/sys/windows"
	"golang.zx2c4.com/wireguard/windows/tunnel/winipcfg"
)

const settleFor = time.Second

// Every address of every interface that is up, but the tunnel's own: what has to change for the network to have changed.
func networkFacts(own string) ([]string, error) {
	interfaces, err := winipcfg.GetAdaptersAddresses(windows.AF_UNSPEC, winipcfg.GAAFlagSkipAnycast|winipcfg.GAAFlagSkipMulticast|winipcfg.GAAFlagSkipDNSServer)
	if err != nil {
		return nil, err
	}
	var facts []string
	for _, each := range interfaces {
		if each.OperStatus != winipcfg.IfOperStatusUp || each.FriendlyName() == own {
			continue
		}
		facts = append(facts, fmt.Sprint(uint64(each.LUID)))
		for address := each.FirstUnicastAddress; address != nil; address = address.Next {
			facts = append(facts, fmt.Sprint(uint64(each.LUID), address.Address.IP()))
		}
	}
	slices.Sort(facts)
	return facts, nil
}

func (served *daemon) watchNetwork(own string, stopped <-chan struct{}) error {
	touched := make(chan struct{}, 1)
	touch := func() {
		select {
		case touched <- struct{}{}:
		default:
		}
	}
	links, err := winipcfg.RegisterInterfaceChangeCallback(func(winipcfg.MibNotificationType, *winipcfg.MibIPInterfaceRow) { touch() })
	if err != nil {
		return err
	}
	addresses, err := winipcfg.RegisterUnicastAddressChangeCallback(func(winipcfg.MibNotificationType, *winipcfg.MibUnicastIPAddressRow) { touch() })
	if err != nil {
		links.Unregister()
		return err
	}
	known, err := networkFacts(own)
	if err != nil {
		served.journal("the network cannot be read: " + err.Error())
	}
	go func() {
		defer links.Unregister()
		defer addresses.Unregister()
		for {
			select {
			case <-touched:
			case <-stopped:
				return
			}
			changed := false
			for settling := true; settling; {
				// Read at every touch, so a network that goes and comes back within the burst has changed too.
				facts, err := networkFacts(own)
				if err != nil {
					served.journal("the network cannot be read: " + err.Error())
				} else if !slices.Equal(facts, known) {
					known, changed = facts, true
				}
				select {
				case <-touched:
				case <-time.After(settleFor):
					settling = false
				case <-stopped:
					return
				}
			}
			if changed {
				served.woke("the network changed")
			} else {
				served.nudge()
			}
		}
	}()
	return nil
}
