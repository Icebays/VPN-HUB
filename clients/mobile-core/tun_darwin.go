//go:build darwin

package vpnhubcore

import "golang.org/x/sys/unix"

// TunnelFD returns the utun file descriptor that NEPacketTunnelProvider
// opened for this extension, or -1.
func TunnelFD() int32 {
	info := &unix.CtlInfo{}
	copy(info.Name[:], "com.apple.net.utun_control")
	for fd := 0; fd < 1024; fd++ {
		addr, err := unix.Getpeername(fd)
		if err != nil {
			continue
		}
		ctl, ok := addr.(*unix.SockaddrCtl)
		if !ok {
			continue
		}
		if info.Id == 0 {
			if err := unix.IoctlCtlInfo(fd, info); err != nil {
				continue
			}
		}
		if ctl.ID == info.Id {
			return int32(fd)
		}
	}
	return -1
}
