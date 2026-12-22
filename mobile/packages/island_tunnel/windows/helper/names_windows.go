package main

import (
	"net/netip"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

// A rule of the Name Resolution Policy Table for every name, which the DNS client puts before any interface's resolver.
// The key is volatile: a machine that loses power with home's resolver set boots with the network's.
const (
	namesTable     = `SYSTEM\CurrentControlSet\Services\Dnscache\Parameters\DnsPolicyConfig`
	namesRule      = `{69736c61-6e64-444e-9b1f-0d5c1e7a2026}`
	namesGeneric   = 0x8
	optionVolatile = 1
)

var (
	registryCreate = windows.NewLazySystemDLL("advapi32.dll").NewProc("RegCreateKeyExW")
	resolverFlush  = windows.NewLazySystemDLL("dnsapi.dll").NewProc("DnsFlushResolverCache")
)

func (tunnel *ntTunnel) resolve(servers []netip.Addr) error {
	defer resolverFlush.Call()
	err := registry.DeleteKey(registry.LOCAL_MACHINE, namesTable+`\`+namesRule)
	if err != nil && err != registry.ErrNotExist {
		return err
	}
	if len(servers) == 0 {
		return nil
	}
	table, _, err := registry.CreateKey(registry.LOCAL_MACHINE, namesTable, registry.CREATE_SUB_KEY)
	if err != nil {
		return err
	}
	defer table.Close()
	rule, err := createVolatile(table, namesRule)
	if err != nil {
		return err
	}
	defer rule.Close()
	var texts []string
	for _, server := range servers {
		texts = append(texts, server.String())
	}
	for _, set := range []func() error{
		func() error { return rule.SetDWordValue("Version", 1) },
		func() error { return rule.SetStringsValue("Name", []string{"."}) },
		func() error { return rule.SetStringValue("GenericDNSServers", strings.Join(texts, ";")) },
		func() error { return rule.SetDWordValue("ConfigOptions", namesGeneric) },
	} {
		if err := set(); err != nil {
			registry.DeleteKey(table, namesRule)
			return err
		}
	}
	return nil
}

func createVolatile(under registry.Key, name string) (registry.Key, error) {
	path, err := windows.UTF16PtrFromString(name)
	if err != nil {
		return 0, err
	}
	var made syscall.Handle
	code, _, _ := registryCreate.Call(uintptr(under), uintptr(unsafe.Pointer(path)), 0, 0, optionVolatile, registry.SET_VALUE, 0, uintptr(unsafe.Pointer(&made)), 0)
	if code != 0 {
		return 0, syscall.Errno(code)
	}
	return registry.Key(made), nil
}
