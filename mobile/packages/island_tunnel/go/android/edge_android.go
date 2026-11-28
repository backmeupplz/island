package main

import "C"

//export wgSetEdge
func wgSetEdge(edge string) int32 {
	if !setEdge(edge) {
		return -1
	}
	return 0
}
