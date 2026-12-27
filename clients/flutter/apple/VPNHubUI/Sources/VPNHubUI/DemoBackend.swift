import Foundation

/// A stand-in for the Dart side: sample hubs and lines, and a connection
/// that pretends to connect. For screenshots and SwiftUI previews.
public final class DemoBackend: Backend {
    public var onState: (([String: Any]) -> Void)? {
        didSet { push() }
    }

    private let mapData: Data?
    private var status: String
    /// `-active nrt`: the host in use.
    private var activeId = UserDefaults.standard.string(forKey: "active") ?? "hk"
    private var selectedNode = "auto"
    private var settings: [String: Any] = [
        "desktop_mode": "proxy", "bypass_cn": true, "auto_report": true, "mixed_port": 2080,
        "selection": "smart", "preference": "balanced", "auto_pause_on_router": true,
    ]
    private var connectedSince: Double?
    private var events: [[String: Any]] = []
    private var lanRouter = !UserDefaults.standard.bool(forKey: "noRouter")
    /// `-setup YES`: the router is new.
    private let setup = UserDefaults.standard.bool(forKey: "setup")
    /// `-routerMode server`: the router is a server.
    /// `-routerVpn own` or `none`: the router's VPN, a hub's by default.
    private let routerMode = UserDefaults.standard.string(forKey: "routerMode") ?? "client"
    private let routerVpn = UserDefaults.standard.string(forKey: "routerVpn") ?? "hub"
    /// `-region HK`: where the router is.
    private let region = UserDefaults.standard.string(forKey: "region") ?? "CN"
    /// `-restricted YES`: a network that blocks VPNs.
    private let restricted = UserDefaults.standard.bool(forKey: "restricted")
    /// `-oldApp new` or `tooOld`: the reminder to update.
    private let oldApp = UserDefaults.standard.string(forKey: "oldApp")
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
    public init(status: String = "stopped", map: URL? = nil, lateMe: Bool = false, hop: Bool = false, paired: Bool = false) {
        self.paired = paired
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
        // `-connectAfter 3`: connects by itself, to film it.
        let wait = UserDefaults.standard.double(forKey: "connectAfter")
        if wait > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                Task { _ = try? await self?.answer("connect", nil) }
            }
        }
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
        ["id": "surfshark:kr-seo", "provider": "surfshark", "providerLabel": "Surfshark", "label": "南韓 首爾", "country": "KR", "countryName": "南韓",
         "city": "首爾", "region": "亞洲", "load": 31, "ready": true, "at": ["lon": 126.98, "lat": 37.57]],
        ["id": "surfshark:jp-tok", "provider": "surfshark", "providerLabel": "Surfshark", "label": "日本 東京", "country": "JP", "countryName": "日本",
         "city": "東京", "region": "亞洲", "load": 23, "ready": true, "at": ["lon": 139.69, "lat": 35.69]],
        ["id": "nordvpn:jp-osa", "provider": "nordvpn", "providerLabel": "NordVPN", "label": "日本 大阪", "country": "JP", "countryName": "日本",
         "city": "大阪", "region": "亞洲", "load": 17, "ready": true, "at": ["lon": 135.5, "lat": 34.69]],
        ["id": "surfshark:tw-tpe", "provider": "surfshark", "providerLabel": "Surfshark", "label": "台灣 台北", "country": "TW", "countryName": "台灣",
         "city": "台北", "region": "亞洲", "load": 44, "ready": true, "at": ["lon": 121.56, "lat": 25.04]],
        ["id": "surfshark:sg-sng", "provider": "surfshark", "providerLabel": "Surfshark", "label": "新加坡", "country": "SG", "countryName": "新加坡",
         "city": "新加坡", "region": "亞洲", "load": 38, "ready": true, "at": ["lon": 103.82, "lat": 1.35]],
        ["id": "nordvpn:hk-hkg", "provider": "nordvpn", "providerLabel": "NordVPN", "label": "香港", "country": "HK", "countryName": "香港",
         "city": "香港", "region": "亞洲", "load": 52, "ready": true, "at": ["lon": 114.17, "lat": 22.32]],
        ["id": "surfshark:th-bkk", "provider": "surfshark", "providerLabel": "Surfshark", "label": "泰國 曼谷", "country": "TH", "countryName": "泰國",
         "city": "曼谷", "region": "亞洲", "load": 12, "ready": true, "at": ["lon": 100.5, "lat": 13.75]],
        ["id": "surfshark:in-mum", "provider": "surfshark", "providerLabel": "Surfshark", "label": "印度 孟買", "country": "IN", "countryName": "印度",
         "city": "孟買", "region": "亞洲", "load": 20, "ready": true, "at": ["lon": 72.88, "lat": 19.08]],
        ["id": "surfshark:ae-dxb", "provider": "surfshark", "providerLabel": "Surfshark", "label": "阿拉伯聯合酋長國 杜拜", "country": "AE", "countryName": "阿拉伯聯合酋長國",
         "city": "杜拜", "region": "亞洲", "load": 9, "ready": true, "at": ["lon": 55.27, "lat": 25.2]],
        ["id": "nordvpn:us-lax", "provider": "nordvpn", "providerLabel": "NordVPN", "label": "美國 洛杉磯", "country": "US", "countryName": "美國",
         "city": "洛杉磯", "region": "北美洲", "load": 41, "ready": true, "at": ["lon": -118.24, "lat": 34.05]],
        ["id": "surfshark:us-nyc", "provider": "surfshark", "providerLabel": "Surfshark", "label": "美國 紐約", "country": "US", "countryName": "美國",
         "city": "紐約", "region": "北美洲", "load": 36, "ready": true, "at": ["lon": -74.01, "lat": 40.71]],
        ["id": "surfshark:us-den", "provider": "surfshark", "providerLabel": "Surfshark", "label": "美國 丹佛", "country": "US", "countryName": "美國",
         "city": "丹佛", "region": "北美洲", "load": 14, "ready": true, "at": ["lon": -104.99, "lat": 39.74]],
        ["id": "surfshark:ca-tor", "provider": "surfshark", "providerLabel": "Surfshark", "label": "加拿大 多倫多", "country": "CA", "countryName": "加拿大",
         "city": "多倫多", "region": "北美洲", "load": 22, "ready": true, "at": ["lon": -79.38, "lat": 43.65]],
        ["id": "surfshark:mx-qro", "provider": "surfshark", "providerLabel": "Surfshark", "label": "墨西哥 克雷塔羅", "country": "MX", "countryName": "墨西哥",
         "city": "克雷塔羅", "region": "北美洲", "load": 11, "ready": true, "at": ["lon": -100.39, "lat": 20.59]],
        ["id": "surfshark:uk-lon", "provider": "surfshark", "providerLabel": "Surfshark", "label": "英國 倫敦", "country": "GB", "countryName": "英國",
         "city": "倫敦", "region": "歐洲", "load": 35, "ready": true, "at": ["lon": -0.13, "lat": 51.51]],
        ["id": "surfshark:de-fra", "provider": "surfshark", "providerLabel": "Surfshark", "label": "德國 法蘭克福", "country": "DE", "countryName": "德國",
         "city": "法蘭克福", "region": "歐洲", "load": 18, "ready": true, "at": ["lon": 8.68, "lat": 50.11]],
        ["id": "nordvpn:fr-par", "provider": "nordvpn", "providerLabel": "NordVPN", "label": "法國 巴黎", "country": "FR", "countryName": "法國",
         "city": "巴黎", "region": "歐洲", "load": 27, "ready": true, "at": ["lon": 2.35, "lat": 48.86]],
        ["id": "surfshark:nl-ams", "provider": "surfshark", "providerLabel": "Surfshark", "label": "荷蘭 阿姆斯特丹", "country": "NL", "countryName": "荷蘭",
         "city": "阿姆斯特丹", "region": "歐洲", "load": 33, "ready": true, "at": ["lon": 4.9, "lat": 52.37]],
        ["id": "surfshark:es-mad", "provider": "surfshark", "providerLabel": "Surfshark", "label": "西班牙 馬德里", "country": "ES", "countryName": "西班牙",
         "city": "馬德里", "region": "歐洲", "load": 15, "ready": true, "at": ["lon": -3.7, "lat": 40.42]],
        ["id": "surfshark:au-syd", "provider": "surfshark", "providerLabel": "Surfshark", "label": "澳洲 悉尼", "country": "AU", "countryName": "澳洲",
         "city": "悉尼", "region": "大洋洲", "load": 26, "ready": true, "at": ["lon": 151.21, "lat": -33.87]],
        ["id": "surfshark:nz-akl", "provider": "surfshark", "providerLabel": "Surfshark", "label": "新西蘭 奧克蘭", "country": "NZ", "countryName": "新西蘭",
         "city": "奧克蘭", "region": "大洋洲", "load": 8, "ready": true, "at": ["lon": 174.76, "lat": -36.85]],
        ["id": "surfshark:br-sao", "provider": "surfshark", "providerLabel": "Surfshark", "label": "巴西 聖保羅", "country": "BR", "countryName": "巴西",
         "city": "聖保羅", "region": "中南美洲", "load": 19, "ready": true, "at": ["lon": -46.63, "lat": -23.55]],
        ["id": "surfshark:za-jnb", "provider": "surfshark", "providerLabel": "Surfshark", "label": "南非 約翰內斯堡", "country": "ZA", "countryName": "南非",
         "city": "約翰內斯堡", "region": "非洲", "load": 13, "ready": true, "at": ["lon": 28.05, "lat": -26.2]],
        ["id": "wireguard:a1", "provider": "wireguard", "providerLabel": "WireGuard", "label": "Proton 瑞士", "country": "CH", "countryName": "瑞士",
         "city": "Proton 瑞士", "region": "歐洲", "ready": true, "at": ["lon": 8.54, "lat": 47.37]],
    ]

    /// `-store YES` in English (App Store screenshots): the sample names too.
    private static let english = UserDefaults.standard.bool(forKey: "store") && Lang.system == .en

    private static func inEnglish(_ v: Any?) -> Any? {
        guard english else { return v }
        if let s = v as? String { return sampleNames.reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) } }
        if let a = v as? [Any] { return a.map { inEnglish($0) ?? $0 } }
        if let d = v as? [String: Any] {
            // The app translates the regions itself.
            return d.reduce(into: [String: Any]()) { $0[$1.key] = $1.key == "region" ? $1.value : inEnglish($1.value) ?? $1.value }
        }
        return v
    }

    /// Longer ones first, as some contain others.
    private static let sampleNames: [(String, String)] = [
        ("Hysteria2 的 UDP 端口逾時，已改用 VLESS-Reality", "Hysteria2’s UDP ports timed out, now on VLESS-Reality"),
        ("路由器上到網，但查不到網站地址，所以打不開網頁。可以改用公共 DNS。", "The router is online but cannot look up websites, so pages do not open. A public DNS can fix this."),
        ("客廳 OpenWrt", "Living room"),
        ("媽媽 iPhone", "Mum’s iPhone"),
        ("細佬 Switch", "Leo’s Switch"),
        ("域名解析（DNS）", "Domain names (DNS)"),
        ("阿拉伯聯合酋長國", "United Arab Emirates"),
        ("斷線約 3 分鐘", "It was off for about 3 minutes"),
        ("媽媽 iPad", "Mum’s iPad"),
        ("DNS 出問題", "DNS problem"),
        ("NAS 網頁", "NAS web page"),
        ("已連接 香港", "Connected to Hong Kong"),
        ("有新裝置連入", "New device joined"),
        ("阿姆斯特丹", "Amsterdam"),
        ("約翰內斯堡", "Johannesburg"),
        ("線路正常：", "Line is fine: "),
        ("寬頻已恢復", "Broadband is back"),
        ("香港銀行", "Hong Kong banks"),
        ("克雷塔羅", "Querétaro"),
        ("法蘭克福", "Frankfurt"),
        ("客廳電視", "Living room TV"),
        ("已導入：", "Imported: "),
        ("寬頻接駁", "Broadband link"),
        ("洛杉磯", "Los Angeles"),
        ("新加坡", "Singapore"),
        ("加拿大", "Canada"),
        ("多倫多", "Toronto"),
        ("墨西哥", "Mexico"),
        ("西班牙", "Spain"),
        ("馬德里", "Madrid"),
        ("新西蘭", "New Zealand"),
        ("奧克蘭", "Auckland"),
        ("聖保羅", "São Paulo"),
        ("蘇黎世", "Zurich"),
        ("互聯網", "Internet"),
        ("連得到", "Reachable"),
        ("香港", "Hong Kong"),
        ("東京", "Tokyo"),
        ("日本", "Japan"),
        ("大阪", "Osaka"),
        ("美國", "United States"),
        ("倫敦", "London"),
        ("英國", "United Kingdom"),
        ("南韓", "South Korea"),
        ("首爾", "Seoul"),
        ("台灣", "Taiwan"),
        ("台北", "Taipei"),
        ("泰國", "Thailand"),
        ("曼谷", "Bangkok"),
        ("杜拜", "Dubai"),
        ("印度", "India"),
        ("孟買", "Mumbai"),
        ("紐約", "New York"),
        ("丹佛", "Denver"),
        ("德國", "Germany"),
        ("法國", "France"),
        ("巴黎", "Paris"),
        ("荷蘭", "Netherlands"),
        ("澳洲", "Australia"),
        ("悉尼", "Sydney"),
        ("巴西", "Brazil"),
        ("南非", "South Africa"),
        ("瑞士", "Switzerland"),
        ("中國", "China"),
    ]

    /// The exits; for App Store screenshots (`-store YES`) without other
    /// companies' names: every exit as a plain WireGuard one.
    private static var exitList: [[String: Any]] {
        guard UserDefaults.standard.bool(forKey: "store") else { return exits }
        return exits.map { e in
            var e = e
            e["provider"] = "wireguard"
            e["providerLabel"] = "WireGuard"
            if e["id"] as? String == "wireguard:a1" {
                e["label"] = "瑞士 蘇黎世"
                e["city"] = "蘇黎世"
            }
            if english, let city = e["city"] as? String, let country = e["countryName"] as? String {
                e["label"] = city == country ? city : "\(city), \(country)"
            }
            return e
        }
    }

    private var profiles: [[String: Any]] {
        guard hop else { return Self.profiles }
        return Self.profiles.map { p in
            guard p["id"] as? String == "hk" else { return p }
            var q = p
            q["hopEnabled"] = true
            q["hopExit"] = Self.exitList.first { $0["id"] as? String == hopExit }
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
            // Bangkok; far away (San Francisco) for the late case, so the
            // map has to move.
            s["me"] = late ? ["lon": -122.4, "lat": 37.6] : ["lon": 100.5, "lat": 13.75]
            s["mePlace"] = late ? "美國" : "泰國"
        }
        if restricted {
            s["restricted"] = true
            s["diagnosis"] = nil
            s["me"] = ["lon": 113.3, "lat": 23.1]
            s["mePlace"] = "中國"
            s["profiles"] = profiles.map { p in
                var p = p
                let nodes = (p["nodes"] as? [[String: Any]] ?? []).map { n in
                    n.merging(["unfit": !["vless-reality", "hysteria2", "shadowsocks"].contains(n["proto"] as? String ?? "")]) { $1 }
                }
                p["nodes"] = nodes.filter { $0["unfit"] as? Bool != true } + nodes.filter { $0["unfit"] as? Bool == true }
                return p
            }
        }
        if let oldApp {
            let tooOld = oldApp == "tooOld"
            s["update"] = [
                "current": "3.6.1", "wanted": "3.7.0", "tooOld": tooOld, "mayConnect": tooOld,
                "url": "https://github.com/icebays/vpn-hub/releases",
            ] as [String: Any]
        }
        if let connectedSince { s["connectedSince"] = connectedSince }
        if lanRouter { s["lanRouter"] = ["id": "r1", "name": "客廳 OpenWrt", "host": "192.168.1.1", "paired": paired, "setup": setup, "model": "GL.iNet GL-MT6000"] }
        return s
    }

    private func push() {
        let s = Self.inEnglish(state) as? [String: Any] ?? [:]
        DispatchQueue.main.async { self.onState?(s) }
    }

    private func set(_ status: String, after seconds: Double = 0) async {
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        self.status = status
        connectedSince = status == "connected" ? Date().timeIntervalSince1970 * 1000 : nil
        push()
    }

    public func call(_ method: String, _ args: [String: Any]?) async throws -> Any? {
        Self.inEnglish(try await answer(method, args))
    }

    private func answer(_ method: String, _ args: [String: Any]?) async throws -> Any? {
        let a = args ?? [:]
        switch method {
        case "state": return state
        case "mapData": return mapData
        case "flagImage":
            return Bundle.main.url(forResource: "flags", withExtension: "png").flatMap { try? Data(contentsOf: $0) }
        case "flagIndex":
            return Bundle.main.url(forResource: "flags", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        case "connect":
            await set("connecting")
            await set("connected", after: 1.6)
        case "disconnect":
            await set("stopping")
            await set("stopped", after: 0.6)
        case "toggle":
            return try await answer(status == "connected" ? "disconnect" : "connect", nil)
        case "selectProfile":
            activeId = a["id"] as? String ?? activeId
            push()
        case "selectNode":
            selectedNode = a["tag"] as? String ?? selectedNode
            push()
        case "setLanguage":
            settings["language"] = a["code"]
            push()
        case "setSettings":
            for (k, v) in a["values"] as? [String: Any] ?? [:] { settings[k] = v }
            push()
        case "connectionInfo":
            let on = status == "connected", away = hop && !hopExit.isEmpty
            let host = activeId == "nrt" ? ("JP", "日本") : ("HK", "香港")
            func stop(_ kind: String, _ title: String, _ ip: String? = nil, _ country: String? = nil, _ place: String? = nil, leg: String? = nil, note: String? = nil) -> [String: Any] {
                var r: [String: Any] = ["kind": kind, "title": title]
                r["ip"] = ip
                r["country"] = country
                r["place"] = place
                r["leg"] = leg
                r["note"] = note
                return r
            }
            let first = on ? "sealed" : "plain"
            var path = [
                stop("device", L("這部裝置"), "192.168.1.20", leg: first),
                stop("network", L("本機網絡 IP"), "198.51.100.24", restricted ? "CN" : "TH", restricted ? "中國" : "泰國", leg: first, note: on ? "VLESS-Reality" : L("直連")),
            ]
            let web = stop("web", L("互聯網"))
            if !on {
                path += [web, stop("host", L("主機 IP"), "203.0.113.10", host.0, host.1)]
            } else if away {
                path += [
                    stop("host", L("主機 IP"), "203.0.113.10", "HK", "香港", leg: "hop", note: L("多跳")),
                    stop("exit", L("出口 IP"), "192.0.2.77", "KR", "南韓", leg: "plain"), web,
                ]
            } else {
                path += [stop("host", L("主機和出口 IP"), "203.0.113.10", host.0, host.1, leg: "plain"), web]
            }
            var r: [String: Any] = ["path": path, "loading": false]
            if on {
                r["down"] = 2_411_724 + Int.random(in: 0...200_000)
                r["up"] = 222_208 + Int.random(in: 0...20_000)
            }
            return r
        case "hopExits":
            try await Task.sleep(nanoseconds: 300_000_000)
            return Self.exitList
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
            return try routerCall(a["op"] as? String ?? "", a["args"] as? [String: Any] ?? [:])
        case "serverHop":
            return ["ready": true, "exits": Self.exitList] as [String: Any]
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
                "version": "v3.6.2", "name": "香港 HKT", "public_host": "203.0.113.10", "firewall": "nftables",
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
                if id == "u1" {
                    u["multi_hop"] = true
                    u["hop_exit"] = "surfshark:jp-tok"
                }
                return u
            }
            value = [
                user("u1", "alice", online: true, protos: ["VLESS-Reality"], down: 2_400_000, up: 180_000, total: 38_000_000_000, seen: 0),
                user("u2", "bob", online: true, protos: ["WireGuard"], down: 650_000, up: 42_000, total: 12_500_000_000, expires: 86400 * 60, seen: 0),
                user("u3", "媽媽 iPad", online: false, protos: [], down: 0, up: 0, total: 3_100_000_000, seen: 3 * 3600),
                user("u4", "test", online: false, protos: [], down: 0, up: 0, total: 0, enabled: false, seen: 86400 * 9),
            ]
        case ("GET", "/api/update"), ("POST", "/api/update/check"):
            value = ["current": "v3.6.2", "latest": "v3.7.0", "kind": "major", "state": "idle", "can_apply": true,
                     "versions": [["tag": "v3.7.0", "kind": "major", "url": "https://github.com/icebays/vpn-hub/releases"],
                                  ["tag": "v3.6.3", "kind": "hotfix", "url": "https://github.com/icebays/vpn-hub/releases"]] as [[String: Any]],
                     "checked_at": iso(now.addingTimeInterval(-5400)), "window": "03:00-05:00"]
        case ("GET", "/api/tls"):
            value = [
                "mode": "file", "cert": ["names": ["vpn.example.com"], "not_after": iso(now.addingTimeInterval(86400 * 74))],
                "acme": ["auto": true, "method": "dns", "provider": "aliyun", "busy": false, "domain": "vpn.example.com",
                         "ddns_provider": "cloudflare", "providers": ["cloudflare", "dnspod", "aliyun", "duckdns"]] as [String: Any],
            ] as [String: Any]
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

    private func routerCall(_ op: String, _ args: [String: Any]) throws -> Any? {
        switch op {
        case "changeVpn", "become":
            return nil
        case "vpnPlaces":
            return ["enabled": true, "exits": Self.vpnPlaces] as [String: Any]
        case "status":
            let own = routerVpn == "own"
            let one: [[String: Any]] = [["tag": "Surfshark", "proto": "wireguard", "network": "udp", "port": 51820, "delay": 48]]
            return [
                "mode": routerMode, "running": routerVpn != "none", "enabled": true, "configured": routerVpn != "none", "source": routerVpn == "none" ? "" : routerVpn,
                "current": own ? "Surfshark" : "hy2", "selection": "smart", "preference": "balanced", "region": region,
                "bypass_cn": region == "CN", "auto_report": true, "hub": own ? "Surfshark" : (routerVpn == "none" ? "" : "hk.example.net"),
                "vpn": own ? Self.surfshark(active: true) : NSNull(),
                "state": [
                    "condition": "normal", "best": own ? "Surfshark" : "hy2",
                    "nodes": own ? one : [
                        ["tag": "hy2", "proto": "hysteria2", "network": "udp", "port": 20443, "delay": 31],
                        ["tag": "vless", "proto": "vless-reality", "network": "tcp", "port": 10443, "delay": 38],
                        ["tag": "ss", "proto": "shadowsocks", "network": "tcp", "port": 18388, "delay": -1, "suspect": true],
                    ],
                ],
            ] as [String: Any]
        case "lan":
            return demoLan
        case "hop", "setHop":
            let exits = Self.exitList
            return ["enabled": true, "exit": exits.first { $0["country"] as? String == "JP" } ?? exits[0], "exits": exits] as [String: Any]
        case "upgradeStatus":
            return ["current": "v3.6.0", "latest": "v3.6.0", "available": false, "state": "idle"] as [String: Any]
        case "upgrade":
            return ["current": "v3.6.0", "latest": "v3.6.0", "available": false, "state": "installing"] as [String: Any]
        case "backups", "backupNow", "deleteBackup":
            return [["id": "a", "name": "客廳 OpenWrt", "time": 1_798_000_000_000]] as [[String: Any]]
        case "get", "post":
            return demoRouter(args["name"] as? String ?? "")
        default:
            return nil
        }
    }

    private static let vpnPlaces: [[String: Any]] = [
        ("jp-tok", "JP", "日本", "Tokyo", "亞洲", 12), ("hk-hkg", "HK", "香港", "Hong Kong", "亞洲", 31),
        ("us-lax", "US", "美國", "Los Angeles", "北美洲", 8), ("us-nyc", "US", "美國", "New York", "北美洲", 20),
        ("gb-lon", "GB", "英國", "London", "歐洲", 17), ("de-fra", "DE", "德國", "Frankfurt", "歐洲", 24),
    ].map { id, cc, country, city, region, load in
        [
            "id": id, "provider": "surfshark", "providerLabel": "Surfshark", "label": country == "香港" ? country : "\(country) \(city)",
            "country": cc, "countryName": country, "city": city, "region": region, "load": load, "ready": true,
        ]
    }

    private static func surfshark(active: Bool) -> [String: Any] {
        ["id": "s1", "kind": "surfshark", "name": "Surfshark", "lines": 1, "active": active, "places": true, "place": vpnPlaces[0]]
    }

    private var demoLan: [String: Any] {
        let kinds = [1: "phone", 2: "tv", 3: "console", 4: "nas", 5: "computer"]
        func device(_ n: Int, _ name: String, _ mode: String, _ today: Int, online: Bool = true) -> [String: Any] {
            [
                "mac": "02:00:00:00:00:0\(n)", "ip": online ? "192.168.1.\(20 + n)" : "", "name": name, "hostname": "", "mode": mode, "online": online,
                "kind": kinds[n] ?? "other", "wifi": n == 2 || n == 4 ? NSNull() : ["band": "5g", "signal": -52] as [String: Any],
                "paused": false, "blocked": false, "usage": ["today": [today / 12, today], "month": [today, today * 14]],
            ]
        }
        var games = device(3, "細佬 Switch", "split", 419_430_400)
        games["blocked"] = true
        games["schedule"] = ["enabled": true, "days": [0, 1, 2, 3, 4], "from": "22:00", "to": "07:00"] as [String: Any]
        return [
            "devices": [
                device(1, "媽媽 iPhone", "split", 1_288_490_188), device(2, "客廳電視", "global", 6_979_321_856), games,
                device(4, "NAS", "direct", 869_259_008), device(5, "MacBook Air", "split", 0, online: false),
            ],
            "rules": ["multi_hop": true, "proxy": ["chatgpt.com"], "direct": ["hsbc.com.hk"]] as [String: Any],
            "default_mode": "split",
        ]
    }

    private func demoRouter(_ op: String) -> [String: Any] {
        switch op {
        case "mode":
            let on = routerMode == "server"
            return ["mode": routerMode, "state": "done", "error": "", "server": [
                "ready": true, "set": on, "running": on, "host": "home.example.com", "panel": on ? "https://home.example.com:8443/" : "", "users": on ? 3 : 0,
            ] as [String: Any]]
        case "system":
            return [
                "name": "客廳 OpenWrt", "model": "GL.iNet GL-MT6000", "firmware": "OpenWrt 24.10.4 r28959", "uptime": 1_112_400, "lan_ip": "192.168.1.1",
                "wan": ["present": true, "up": true, "link": true, "proto": "pppoe", "ip": "203.0.113.24", "public": true, "uptime": 372_000] as [String: Any],
                "online": 4, "today": [734_003_200, 9_556_302_233], "ssids": ["Lok Home"], "wifi": true,
                "notice": ["title": "有新裝置連入"], "password_set": true,
            ]
        case "vpn":
            return [
                "source": routerVpn, "hub": "hk.example.net",
                "list": [
                    Self.surfshark(active: routerVpn == "own"),
                    ["id": "o1", "kind": "openvpn", "name": "公司", "lines": 1, "active": false, "places": false, "place": NSNull()] as [String: Any],
                ],
            ]
        case "wifi":
            func radio(_ id: String, _ band: String, _ ch: String, _ width: String, _ chs: [Int], _ widths: [String]) -> [String: Any] {
                [
                    "id": id, "band": band, "enabled": true, "ssid": "Lok Home", "key": "sunny-day-8", "encryption": "sae-mixed", "hidden": false,
                    "channel": ch, "htmode": width, "channels": chs, "htmodes": widths, "encryptions": ["psk2", "sae-mixed", "sae", "none"],
                ]
            }
            return [
                "supported": true, "wpa3": true,
                "radios": [
                    radio("radio0", "2g", "6", "HE20", [1, 6, 11], ["HE20", "HE40"]),
                    radio("radio1", "5g", "36", "HE160", [36, 40, 44, 48, 149, 153], ["HE20", "HE40", "HE80", "HE160"]),
                ],
                "guest": ["enabled": true, "ssid": "Lok Guest", "key": "welcome-88", "encryption": "psk2", "mode": "direct"] as [String: Any],
            ]
        case "wan":
            return ["proto": "pppoe", "username": "home1234@isp", "has_password": true, "vlan": 0, "mtu": 0, "dns": [String](), "ipv6": true, "has_ipv6": true]
        case "services":
            return ["services": [
                ["id": "netflix", "name": "Netflix", "target": "hop"], ["id": "youtube", "name": "YouTube", "target": "proxy"],
                ["id": "chatgpt", "name": "ChatGPT", "target": "proxy"], ["id": "hkbank", "name": "香港銀行", "target": "direct"],
            ]]
        case "ports":
            return [
                "ports": [
                    ["id": "a", "kind": "forward", "name": "NAS 網頁", "proto": "tcp", "port": "5001", "ip": "192.168.1.24", "to_port": "5001", "enabled": true],
                    ["id": "b", "kind": "forward", "name": "Minecraft", "proto": "tcp udp", "port": "25565", "ip": "192.168.1.24", "to_port": "25565", "enabled": false],
                ] as [[String: Any]],
                "wan_ip": "203.0.113.24", "public": true, "dmz": ["enabled": false, "ip": ""] as [String: Any],
            ]
        case "lan_net":
            return [
                "ip": "192.168.1.1", "mask": 24, "netmask": "255.255.255.0", "mac": "9c:9d:7e:10:20:30",
                "dhcp": ["enabled": true, "start": "192.168.1.100", "end": "192.168.1.249", "lease": 720, "gateway": "", "dns": [String]()] as [String: Any],
                "hosts": [["mac": "00:11:32:10:00:05", "ip": "192.168.1.24", "name": "NAS", "online": true]] as [[String: Any]],
            ]
        case "upnp":
            return [
                "installed": true, "enabled": true, "install": "none", "error": "",
                "ports": [["proto": "udp", "port": 3074, "ip": "192.168.1.61", "to_port": 3074, "name": "PlayStation"]] as [[String: Any]],
            ]
        case "routes":
            return [
                "routes": [["id": "vpnhub_route_1", "target": "10.0.5.0/24", "gateway": "192.168.1.2", "via": "lan", "enabled": true, "managed": true]] as [[String: Any]],
                "table": [
                    ["target": "default", "gateway": "203.0.113.1", "dev": "pppoe-wan"], ["target": "192.168.1.0/24", "gateway": "", "dev": "br-lan"],
                ] as [[String: Any]],
            ]
        case "sys":
            return [
                "name": "Home-Router", "time": "2026-12-26 21:30:05", "zone": "Asia/Hong Kong", "zones": ["Asia/Hong_Kong", "Asia/Shanghai", "Asia/Tokyo", "UTC"],
                "ntp": true, "reboot": ["enabled": true, "days": [1], "time": "04:30"] as [String: Any], "leds": ["supported": true, "on": true] as [String: Any],
            ]
        case "log":
            return ["lines": ["Sat Dec 26 21:29:58 2026 daemon.info dnsmasq-dhcp[1]: DHCPACK(br-lan) 192.168.1.61"]]
        case "ddns":
            return ["provider": "cloudflare", "domain": "home.example.com", "has_token": true, "enabled": true, "ipv4": "203.0.113.24", "updated_at": 1_798_000_000, "error": ""]
        case "notices":
            return [
                "notices": [
                    ["id": 2, "time": 1_798_000_000, "title": "有新裝置連入", "text": "iPad（192.168.1.61）"],
                    ["id": 1, "time": 1_797_950_000, "title": "寬頻已恢復", "text": "斷線約 3 分鐘"],
                ] as [[String: Any]],
                "push": ["service": "ntfy", "set": true, "chat": "", "kinds": ["router", "wan"]] as [String: Any],
            ]
        case "diagnose":
            return [
                "state": "done",
                "steps": [
                    ["name": "寬頻接駁", "ok": true, "detail": "PPPoE 203.0.113.24"], ["name": "互聯網", "ok": true, "detail": "連得到"],
                    ["name": "域名解析（DNS）", "ok": false, "detail": "192.0.2.1"],
                ] as [[String: Any]],
                "verdict": [
                    "ok": false, "title": "DNS 出問題", "text": "路由器上到網，但查不到網站地址，所以打不開網頁。可以改用公共 DNS。", "fixes": ["dns", "service"],
                ] as [String: Any],
            ]
        case "setup":
            return [
                "setup": true, "model": "GL.iNet GL-MT6000", "wifi": true, "wpa3": true, "configured": false, "password_set": false,
                "wan": ["present": true, "up": false, "link": true, "proto": "dhcp"] as [String: Any],
                "radios": [
                    ["id": "radio0", "band": "2g", "enabled": true, "channel": "auto", "htmode": "HE20", "channels": [1, 6, 11],
                     "htmodes": ["HE20", "HE40"], "encryptions": ["psk2", "sae-mixed", "sae"]] as [String: Any],
                    ["id": "radio1", "band": "5g", "enabled": true, "channel": "auto", "htmode": "HE80", "channels": [36, 40, 44, 48, 149, 153],
                     "htmodes": ["HE20", "HE40", "HE80", "HE160"], "encryptions": ["psk2", "sae-mixed", "sae"]] as [String: Any],
                ],
            ]
        default:
            return ["ok": true]
        }
    }
}
