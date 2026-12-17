package com.vpnhub.vpnhub

/**
 * JNI bridge to hev-socks5-tunnel (libhev-socks5-tunnel.so), which moves
 * packets between the VPN TUN fd and sing-box's local SOCKS5 inbound.
 * The library registers these natives for `com/vpnhub/vpnhub/TProxyService`
 * (built with -DPKGNAME=com/vpnhub/vpnhub, see scripts/fetch-cores.sh);
 * every name and signature must match or JNI_OnLoad fails.
 */
object TProxyService {
    init {
        System.loadLibrary("hev-socks5-tunnel")
    }

    @JvmStatic
    external fun TProxyStartService(configPath: String, fd: Int): Boolean

    @JvmStatic
    external fun TProxyStopService(): Boolean

    @JvmStatic
    external fun TProxyIsRunning(): Boolean

    @JvmStatic
    external fun TProxyGetStats(): LongArray?
}
