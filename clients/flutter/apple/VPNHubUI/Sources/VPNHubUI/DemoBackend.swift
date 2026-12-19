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
    /// Where the device is; with lateMe it arrives after a few seconds, as
    /// when the app asks Cloudflare.
    private var meKnown = true
    private let late: Bool

    /// [status]: stopped, connecting or connected. [map]: world.bin.
    public init(status: String = "stopped", map: URL? = nil, lateMe: Bool = false) {
        self.status = status
        late = lateMe
        if lateMe {
            meKnown = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.meKnown = true
                self?.push()
            }
        }
        mapData = map.flatMap { try? Data(contentsOf: $0) }
        let now = Date().timeIntervalSince1970 * 1000
        if status == "connected" { connectedSince = now - 47 * 60_000 }
        events = [
            ["time": now - 2 * 60_000, "text": "線路正常：VLESS-Reality 52 ms", "warn": false],
            ["time": now - 19 * 60_000, "text": "Hysteria2 的 UDP 端口逾時，已改用 VLESS-Reality", "warn": true],
            ["time": now - 47 * 60_000, "text": "已連接 香港 HKT", "warn": false],
        ]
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

    private var state: [String: Any] {
        var s: [String: Any] = [
            "status": status, "paused": false, "autoPaused": false, "busy": status == "connecting",
            "activeId": activeId, "profiles": Self.profiles,
            "settings": settings, "selectedNode": selectedNode, "autoNode": "vless",
            "delays": ["vless": 52, "hy2": -1, "ss": 61, "wg": 48],
            "diagnosis": ["condition": "udpRestricted", "best": "vless", "suspect": ["hy2"], "suspectProtos": []],
            "lastEvaluated": Date().timeIntervalSince1970 * 1000 - 120_000, "evaluating": false,
            "networkType": "wifi",
            "routers": paired ? [["id": "r1", "name": "客廳 OpenWrt", "host": "192.168.1.1"]] : [],
            "events": events, "platform": "ios",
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
        case "openLink":
            return "已導入：香港 HKT"
        default:
            break
        }
        return nil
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
