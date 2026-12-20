import Foundation

/// A stand-in for the Dart side: sample hubs and lines, and a connection
/// that pretends to connect. For screenshots and SwiftUI previews.
public final class DemoBackend: Backend {
    public var onState: (([String: Any]) -> Void)? {
        didSet { push() }
    }

    private let mapData: Data?
    private var status: String
    private var activeId = "hk"
    private var selectedNode = "auto"
    private var settings: [String: Any] = [
        "desktop_mode": "proxy", "bypass_cn": true, "auto_report": true, "mixed_port": 2080,
        "selection": "smart", "preference": "balanced", "auto_pause_on_router": true,
    ]
    private var connectedSince: Double?
    private var events: [[String: Any]] = []
    private var lanRouter = true
    private var paired = false
    private var serverSignedIn = true
    private var demoSettings: [String: Any] = [
        "name": "香港 HKT", "public_host": "203.0.113.10",
        "rotation": ["enabled": true, "interval": "6h0m0s", "grace": "3h0m0s", "port_min": 20000, "port_max": 60000,
                     "ports_per_protocol": 2, "hop_range_size": 1000, "auto_rotate_on_report": true],
        "protocols": [
            "vless_reality": ["enabled": true], "hysteria2": ["enabled": true], "shadowsocks": ["enabled": true],
            "vmess_ws": ["enabled": false], "wireguard": ["enabled": true], "openvpn": ["enabled": false],
        ],
    ]
    /// Where the device is; with lateMe it arrives after a few seconds, as
    /// when the app asks Cloudflare.
    private var meKnown = true
    private let late: Bool
    /// Multi Hop: the admin allows it and an exit is picked.
    private let hop: Bool
    private var hopExit = "surfshark:kr-seo"

    /// [status]: stopped, connecting or connected. [map]: world.bin.
    public init(status: String = "stopped", map: URL? = nil, lateMe: Bool = false, hop: Bool = false) {
        self.status = status
        late = lateMe
        self.hop = hop
        meKnown = !lateMe
        mapData = map.flatMap { try? Data(contentsOf: $0) }
        let now = Date().timeIntervalSince1970 * 1000
        if status == "connected" { connectedSince = now - 47 * 60_000 }
        events = [
            ["time": now - 2 * 60_000, "text": "線路正常：VLESS-Reality 52 ms", "warn": false],
            ["time": now - 19 * 60_000, "text": "Hysteria2 的 UDP 端口逾時，已改用 VLESS-Reality", "warn": true],
            ["time": now - 47 * 60_000, "text": "已連接 香港 HKT", "warn": false],
        ]
        if lateMe {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.meKnown = true
                self?.push()
            }
        }
    }

    private static func node(_ tag: String, _ proto: String, _ label: String, _ port: Int, _ network: String, tunnel: Bool = false) -> [String: Any] {
        ["tag": tag, "proto": proto, "label": label, "host": "203.0.113.10", "port": port, "portLabel": "\(port)", "network": network, "tunnel": tunnel]
    }

    private static let lines: [[String: Any]] = [
        node("vless", "vless-reality", "VLESS-Reality", 10443, "tcp"),
        node("hy2", "hysteria2", "Hysteria2", 20443, "udp"),
        node("ss", "shadowsocks", "Shadowsocks", 18388, "tcp"),
        node("wg", "wireguard", "WireGuard", 51820, "udp", tunnel: true),
    ]

    private static func profile(_ id: String, _ name: String, _ lon: Double, _ lat: Double, _ place: String) -> [String: Any] {
        [
            "id": id, "name": name, "host": "\(id).example.net", "updatedAt": Date().timeIntervalSince1970 * 1000 - 3_600_000,
            "pinned": true, "nodes": lines, "at": ["lon": lon, "lat": lat], "place": place,
        ]
    }

    private static let profiles: [[String: Any]] = [
        profile("hk", "香港 HKT", 114.17, 22.32, "香港"),
        profile("nrt", "東京 IIJ", 140.39, 35.77, "日本"),
        profile("lax", "洛杉磯 CN2", -118.41, 33.94, "美國"),
        profile("sin", "新加坡", 103.99, 1.36, "新加坡"),
        profile("lhr", "倫敦", -0.45, 51.47, "英國"),
    ]

    private static let exits: [[String: Any]] = [
        ["id": "surfshark:kr-seo", "provider": "surfshark", "providerLabel": "Surfshark", "label": "南韓 首爾", "country": "KR",
         "load": 31, "ready": true, "server": "kr-seo.prod.surfshark.com", "at": ["lon": 126.98, "lat": 37.57]],
        ["id": "surfshark:jp-tok", "provider": "surfshark", "providerLabel": "Surfshark", "label": "日本 東京", "country": "JP",
         "load": 23, "ready": true, "server": "jp-tok.prod.surfshark.com", "at": ["lon": 139.69, "lat": 35.69]],
        ["id": "nordvpn:8971", "provider": "nordvpn", "providerLabel": "NordVPN", "label": "美國 洛杉磯", "country": "US",
         "load": 41, "ready": true, "at": ["lon": -118.24, "lat": 34.05]],
        ["id": "surfshark:uk-lon", "provider": "surfshark", "providerLabel": "Surfshark", "label": "英國 倫敦", "country": "GB",
         "load": 35, "ready": true, "at": ["lon": -0.13, "lat": 51.51]],
        ["id": "surfshark:de-fra", "provider": "surfshark", "providerLabel": "Surfshark", "label": "德國 法蘭克福", "country": "DE",
         "load": 18, "ready": true, "at": ["lon": 8.68, "lat": 50.11]],
        ["id": "wireguard:a1", "provider": "wireguard", "providerLabel": "WireGuard", "label": "Proton 瑞士", "country": "CH",
         "ready": true, "at": ["lon": 8.54, "lat": 47.37]],
    ]

    private var profiles: [[String: Any]] {
        guard hop else { return Self.profiles }
        return Self.profiles.map { p in
            guard p["id"] as? String == "hk" else { return p }
            var q = p
            q["hopEnabled"] = true
            q["hopExit"] = Self.exits.first { $0["id"] as? String == hopExit }
            return q
        }
    }

    private var state: [String: Any] {
        var s: [String: Any] = [
            "status": status, "paused": false, "autoPaused": false, "busy": status == "connecting",
            "activeId": activeId, "profiles": profiles,
            "hopping": hop && !hopExit.isEmpty && settings["hop_mode"] as? String != "off" && activeId == "hk",
            "settings": settings, "selectedNode": selectedNode, "autoNode": "vless",
            "delays": ["vless": 52, "hy2": -1, "ss": 61, "wg": 48],
            "diagnosis": ["condition": "udpRestricted", "best": "vless", "suspect": ["hy2"], "suspectProtos": []],
            "lastEvaluated": Date().timeIntervalSince1970 * 1000 - 120_000, "evaluating": false,
            "networkType": "wifi",
            "routers": paired ? [["id": "r1", "name": "客廳 OpenWrt", "host": "192.168.1.1"]] : [],
            "events": events, "platform": "ios",
            "servers": [["id": "s1", "name": "香港 HKT", "url": "https://203.0.113.10:8443/k3v9x2", "username": "admin", "signedIn": serverSignedIn]],
        ]
        if meKnown {
            // Shenzhen; far away (San Francisco) for the late case, so the
            // map has to move.
            s["me"] = late ? ["lon": -122.4, "lat": 37.6] : ["lon": 114.06, "lat": 22.54]
            s["mePlace"] = late ? "美國" : "中國"
        }
        if let connectedSince { s["connectedSince"] = connectedSince }
        if lanRouter { s["lanRouter"] = ["id": "r1", "name": "客廳 OpenWrt", "host": "192.168.1.1", "paired": paired] }
        return s
    }

    private func push() {
        let s = state
        DispatchQueue.main.async { self.onState?(s) }
    }

    private func set(_ status: String, after seconds: Double = 0) async {
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        self.status = status
        connectedSince = status == "connected" ? Date().timeIntervalSince1970 * 1000 : nil
        push()
    }

    public func call(_ method: String, _ args: [String: Any]?) async throws -> Any? {
        let a = args ?? [:]
        switch method {
        case "state": return state
        case "mapData": return mapData
        case "connect":
            await set("connecting")
            await set("connected", after: 1.6)
        case "disconnect":
            await set("stopping")
            await set("stopped", after: 0.6)
        case "toggle":
            return try await call(status == "connected" ? "disconnect" : "connect", nil)
        case "selectProfile":
            activeId = a["id"] as? String ?? activeId
            push()
        case "selectNode":
            selectedNode = a["tag"] as? String ?? selectedNode
            push()
        case "setSettings":
            for (k, v) in a["values"] as? [String: Any] ?? [:] { settings[k] = v }
            push()
        case "hopExits":
            try await Task.sleep(nanoseconds: 300_000_000)
            return Self.exits
        case "setHopExit":
            hopExit = a["id"] as? String ?? ""
            push()
        case "setHopMode":
            settings["hop_mode"] = a["mode"] as? String ?? "all"
            settings["hop_domains"] = a["domains"] as? [String] ?? []
            push()
        case "importLink":
            return ["name": "香港 HKT", "nodes": Self.lines.count]
        case "pairRouter", "pairRouterLink":
            try await Task.sleep(nanoseconds: 700_000_000)
            paired = true
            push()
            return ["id": "r1", "name": "客廳 OpenWrt"]
        case "forgetRouter":
            paired = false
            push()
        case "router":
            return try routerCall(a["op"] as? String ?? "")
        case "signIn":
            try await Task.sleep(nanoseconds: 600_000_000)
            serverSignedIn = true
            push()
            return ["id": "s1", "name": "香港 HKT"]
        case "forgetServer":
            break
        case "server":
            return try serverCall(a["method"] as? String ?? "GET", a["path"] as? String ?? "", a["json"] as? String)
        case "openLink":
            return "已導入：香港 HKT"
        default:
            break
        }
        return nil
    }

    /// The panel API of one sample server, as JSON text.
    private func serverCall(_ method: String, _ path: String, _ body: String?) throws -> Any? {
        let now = Date()
        func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
        func proto(_ p: String, _ name: String, _ key: String, _ l4: [String], _ ports: [[Int]]) -> [String: Any] {
            let on = ((demoSettings["protocols"] as? [String: Any])?[key] as? [String: Any])?["enabled"] as? Bool ?? false
            return ["proto": p, "name": name, "enabled": on, "l4": l4, "hop": p == "hysteria2",
                    "current": ports.map { ["start": $0[0], "end": $0[1]] }, "last_rotated": iso(now.addingTimeInterval(-7200))]
        }
        let value: Any
        switch (method, path) {
        case ("GET", "/api/status"):
            value = [
                "version": "v3.2.0", "name": "香港 HKT", "public_host": "203.0.113.10", "firewall": "nftables",
                "direct_mode": false, "sing_box": ["running": true],
                "next_rotation": iso(now.addingTimeInterval(3 * 3600 + 1200)), "users": 4, "active_users": 3,
                "protocols": [
                    proto("vless-reality", "VLESS-Reality", "vless_reality", ["tcp"], [[10443, 10443], [31877, 31877]]),
                    proto("hysteria2", "Hysteria2", "hysteria2", ["udp"], [[42000, 42999]]),
                    proto("shadowsocks", "Shadowsocks", "shadowsocks", ["tcp", "udp"], [[18388, 18388], [27741, 27741]]),
                    proto("vmess-ws", "VMess-WS", "vmess_ws", ["tcp"], []),
                    proto("wireguard", "WireGuard", "wireguard", ["udp"], [[51820, 51820], [36112, 36112]]),
                    proto("openvpn", "OpenVPN", "openvpn", ["tcp", "udp"], []),
                ],
                "health": ["alerts": [["level": "warn", "kind": "protocol", "proto": "hysteria2", "users": 2, "last": iso(now.addingTimeInterval(-1800))]],
                           "burned_ports": 3, "reports_24h": 5],
            ] as [String: Any]
        case ("GET", "/api/users"):
            func user(_ id: String, _ name: String, online: Bool, protos: [String], down: Int, up: Int, total: Int64, enabled: Bool = true, expires: Double? = nil, seen: Double) -> [String: Any] {
                var u: [String: Any] = [
                    "id": id, "name": name, "enabled": enabled, "active": enabled, "upload": total / 9, "download": total,
                    "last_seen": iso(now.addingTimeInterval(-seen)),
                    "sub_url": "https://203.0.113.10:8443/s/\(id)token",
                    "app_link": "vpnhub://import?url=https%3A%2F%2F203.0.113.10%3A8443%2Fs%2F\(id)token&name=%E9%A6%99%E6%B8%AF",
                    "live": ["online": online, "conns": online ? 14 : 0, "protocols": protos, "devices": online ? 2 : 0,
                             "up_bps": up, "down_bps": down, "upload": total / 9, "download": total],
                ]
                if let expires { u["expires_at"] = iso(now.addingTimeInterval(expires)) }
                return u
            }
            value = [
                user("u1", "alice", online: true, protos: ["VLESS-Reality"], down: 2_400_000, up: 180_000, total: 38_000_000_000, seen: 0),
                user("u2", "bob", online: true, protos: ["WireGuard"], down: 650_000, up: 42_000, total: 12_500_000_000, expires: 86400 * 60, seen: 0),
                user("u3", "媽媽 iPad", online: false, protos: [], down: 0, up: 0, total: 3_100_000_000, seen: 3 * 3600),
                user("u4", "test", online: false, protos: [], down: 0, up: 0, total: 0, enabled: false, seen: 86400 * 9),
            ]
        case ("GET", "/api/update"), ("POST", "/api/update/check"):
            value = ["current": "v3.2.0", "latest": "v3.2.0", "kind": "none", "state": "idle", "can_apply": true,
                     "checked_at": iso(now.addingTimeInterval(-5400)), "window": "03:00-05:00"]
        case ("GET", "/api/settings"):
            value = demoSettings
        case ("PUT", "/api/settings"):
            if let body, let d = body.data(using: .utf8), let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] { demoSettings = o }
            value = ["ok": true]
        case ("GET", "/api/reports"):
            value = [
                ["time": iso(now.addingTimeInterval(-1800)), "user": "alice", "kind": "protocol", "proto": "hysteria2", "port": 0, "ip": "223.104.3.18", "network": "cellular"],
                ["time": iso(now.addingTimeInterval(-7400)), "user": "bob", "kind": "port", "proto": "shadowsocks", "port": 18388, "ip": "113.88.21.7", "network": "wifi"],
            ]
        default:
            value = ["ok": true]
        }
        let d = try JSONSerialization.data(withJSONObject: value)
        return String(decoding: d, as: UTF8.self)
    }

    private func routerCall(_ op: String) throws -> Any? {
        switch op {
        case "status":
            return [
                "running": true, "enabled": true, "current": "vless", "selection": "smart", "preference": "balanced",
                "bypass_cn": true, "auto_report": true, "hub": "hk.example.net",
                "state": [
                    "condition": "normal", "best": "vless",
                    "nodes": [
                        ["tag": "vless", "proto": "vless-reality", "network": "tcp", "port": 10443, "delay": 38],
                        ["tag": "hy2", "proto": "hysteria2", "network": "udp", "port": 20443, "delay": 31],
                        ["tag": "ss", "proto": "shadowsocks", "network": "tcp", "port": 18388, "delay": -1, "suspect": true],
                    ],
                ],
            ] as [String: Any]
        case "lan":
            return [
                "devices": [
                    ["mac": "a4:83:e7:00:00:01", "ip": "192.168.1.20", "name": "", "hostname": "iPhone", "mode": "split", "online": true],
                    ["mac": "a4:83:e7:00:00:02", "ip": "192.168.1.31", "name": "客廳電視", "hostname": "", "mode": "global", "online": true],
                    ["mac": "a4:83:e7:00:00:03", "ip": "192.168.1.40", "name": "", "hostname": "MacBook-Air", "mode": "direct", "online": false],
                ],
                "rules": ["proxy": ["netflix.com", "openai.com"], "direct": ["bilibili.com"]],
            ] as [String: Any]
        default:
            return nil
        }
    }
}
