package hub

import "syscall"

// sysProcAttr makes sing-box die with the hub.
func sysProcAttr() *syscall.SysProcAttr {
	return &syscall.SysProcAttr{Pdeathsig: syscall.SIGTERM}
}
