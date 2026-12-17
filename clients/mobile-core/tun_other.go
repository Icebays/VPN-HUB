//go:build !darwin

package vpnhubcore

// TunnelFD is only meaningful inside an Apple Network Extension.
func TunnelFD() int32 { return -1 }
