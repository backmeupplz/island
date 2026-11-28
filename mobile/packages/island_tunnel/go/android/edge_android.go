package main

import "C"

//export wgSetEdge
func wgSetEdge(edge string) int32 {
	if !setEdge(edge) {
		return -1
	}
	return 0
}

//export wgSetDns
func wgSetDns(resolver string, servers string) int32 {
	if !setDNS(resolver, servers) {
		return -1
	}
	return 0
}
