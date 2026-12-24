import Foundation
import SwiftUI

// MARK: - Backend

/// Where the app logic runs: the Dart code in a headless Flutter engine
/// (the real app) or a stand-in for screenshots ([DemoBackend]).
public protocol Backend: AnyObject {
    /// Called on the main thread with the whole state, whenever it changes.
    var onState: (([String: Any]) -> Void)? { get set }

    /// Runs an action (see lib/native_bridge.dart for the names).
    func call(_ method: String, _ args: [String: Any]?) async throws -> Any?
}

public struct BackendError: LocalizedError {
    public let message: String
    /// e.g. "expired" (sign in again), "untrusted" (a certificate to confirm).
    public let code: String?
    /// With "untrusted": the certificate's SHA-256.
    public let details: String?
    public init(_ message: String, code: String? = nil, details: String? = nil) {
        self.message = message
        self.code = code
        self.details = details
    }
    public var errorDescription: String? { message }
}

// MARK: - State, as lib/native_bridge.dart sends it

struct Coord: Decodable, Equatable {
    var lon: Double
    var lat: Double
}

struct NodeItem: Decodable, Identifiable, Equatable {
    var tag: String
    var proto: String
    var label: String
    var host: String
    var port: Int
    var portLabel: String
    var network: String
    var tunnel: Bool
    /// May not work on this network, which blocks VPNs.
    var unfit: Bool?
    var id: String { tag }
    var isUdp: Bool { network == "udp" }
}

struct ProfileItem: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var host: String
    var updatedAt: Double?
    var pinned: Bool
    var nodes: [NodeItem]
    var at: Coord?
    var place: String?
    var hopEnabled: Bool?
    var hopExit: HopExitItem?

    var canHop: Bool { hopEnabled == true }

    func node(_ tag: String?) -> NodeItem? { nodes.first { $0.tag == tag } }
}

/// A Multi Hop exit: a NordVPN, Surfshark or WireGuard server abroad.
struct HopExitItem: Decodable, Identifiable, Equatable {
    var id: String
    var provider: String
    var providerLabel: String
    var label: String
    var country: String?
    var countryName: String?
    var city: String?
    /// The continent, for the list (亞洲, 歐洲 …).
    var region: String
    var load: Int?
    var ready: Bool
    var server: String?
    var error: String?
    var at: Coord?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        provider = (try? c.decode(String.self, forKey: .provider)) ?? ""
        providerLabel = (try? c.decode(String.self, forKey: .providerLabel)) ?? provider
        label = (try? c.decode(String.self, forKey: .label)) ?? id
        country = try? c.decodeIfPresent(String.self, forKey: .country)
        countryName = try? c.decodeIfPresent(String.self, forKey: .countryName)
        city = try? c.decodeIfPresent(String.self, forKey: .city)
        region = (try? c.decode(String.self, forKey: .region)) ?? L("其他")
        load = try? c.decodeIfPresent(Int.self, forKey: .load)
        ready = (try? c.decode(Bool.self, forKey: .ready)) ?? false
        server = try? c.decodeIfPresent(String.self, forKey: .server)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        at = try? c.decodeIfPresent(Coord.self, forKey: .at)
    }

    enum K: String, CodingKey { case id, provider, providerLabel, label, country, countryName, city, region, load, ready, server, error, at }

    /// Ready and least busy first.
    var score: Int { (ready && error == nil ? 0 : 1000) + (load ?? 50) }
}

extension HopExitItem {
    /// Exits as the Dart side sends them (a JSON-like array).
    static func list(_ any: Any?) -> [HopExitItem] {
        guard let list = any, JSONSerialization.isValidJSONObject(list),
              let data = try? JSONSerialization.data(withJSONObject: list)
        else { return [] }
        return (try? JSONDecoder().decode([HopExitItem].self, from: data)) ?? []
    }

    static func one(_ any: Any?) -> HopExitItem? {
        guard let any else { return nil }
        return list([any]).first
    }
}

struct SettingsItem: Codable, Equatable {
    var desktopMode = "proxy"
    var bypassCN = true
    var autoReport = true
    var mixedPort = 2080
    var selection = "smart"
    var preference = "balanced"
    var autoPauseOnRouter = true
    var hopMode = "all"
    var hopDomains: [String] = []
    /// A code of [Lang]; empty follows the system.
    var language = ""

    enum CodingKeys: String, CodingKey {
        case desktopMode = "desktop_mode"
        case bypassCN = "bypass_cn"
        case autoReport = "auto_report"
        case mixedPort = "mixed_port"
        case selection, preference
        case autoPauseOnRouter = "auto_pause_on_router"
        case hopMode = "hop_mode"
        case hopDomains = "hop_domains"
        case language
    }
}

struct DiagnosisItem: Decodable, Equatable {
    var condition: String
    var best: String?
    var suspect: [String]
    var suspectProtos: [String]
}

struct RouterRef: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var host: String
}

/// A VPN-HUB server the admin signed in to from the app.
struct ServerRef: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var url: String
    var username: String
    var signedIn: Bool

    var host: String { URL(string: url)?.host ?? url }
}

struct LanRouterItem: Decodable, Equatable {
    var id: String
    var name: String
    var host: String
    var paired: Bool
    /// In its first-time setup: new, or reset.
    var setup = false
    var model = ""
}

struct EventItem: Decodable, Identifiable, Equatable {
    var time: Double
    var text: String
    var warn: Bool
    var id: String { "\(time)\(text)" }
}

/// This version of the app is old, or too old to connect.
struct UpdateItem: Decodable, Equatable {
    var current: String
    var wanted: String
    var tooOld: Bool
    var url: String?
    var until: Double?
    /// The half hour to download the update is still to be had.
    var mayConnect: Bool
}

struct AppState: Decodable, Equatable {
    var status = "stopped"
    var paused = false
    var autoPaused = false
    var pausedUntil: Double?
    var connectedSince: Double?
    var busy = false
    var message: String?
    var update: UpdateItem?
    var activeId: String?
    var profiles: [ProfileItem] = []
    var me: Coord?
    var mePlace: String?
    var settings = SettingsItem()
    /// The language in use.
    var lang = Lang.current.rawValue
    var selectedNode: String?
    var autoNode: String?
    var delays: [String: Int] = [:]
    var diagnosis: DiagnosisItem?
    var lastEvaluated: Double?
    var evaluating = false
    var networkType = "other"
    /// This network blocks VPNs.
    var restricted = false
    var routers: [RouterRef] = []
    var servers: [ServerRef] = []
    var lanRouter: LanRouterItem?
    var events: [EventItem] = []
    var platform = "ios"
    /// Traffic goes on through the Multi Hop exit now.
    var hopping = false

    var active: ProfileItem? { profiles.first { $0.id == activeId } }
    var connected: Bool { status == "connected" }

    /// The line traffic goes through now.
    var currentTag: String? { selectedNode == "auto" ? autoNode : selectedNode }

    var phase: Phase {
        if paused && !connected && status != "connecting" { return autoPaused ? .routerPaused : .paused }
        switch status {
        case "connected": return .on
        case "connecting": return .connecting
        case "stopping": return .stopping
        case "error": return .error
        case "paused": return .paused
        default: return .off
        }
    }

    static func decode(_ dict: [String: Any]) -> AppState? {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict)
        else { return nil }
        return try? JSONDecoder().decode(AppState.self, from: data)
    }

    init() {}

    // Every key may be missing (older Dart side): fall back to the defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func v<T: Decodable>(_ k: Key, _ d: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? d }
        status = v(.status, "stopped")
        paused = v(.paused, false)
        autoPaused = v(.autoPaused, false)
        pausedUntil = v(.pausedUntil, nil)
        connectedSince = v(.connectedSince, nil)
        busy = v(.busy, false)
        message = v(.message, nil)
        update = v(.update, nil)
        activeId = v(.activeId, nil)
        profiles = v(.profiles, [])
        me = v(.me, nil)
        mePlace = v(.mePlace, nil)
        settings = v(.settings, SettingsItem())
        lang = v(.lang, Lang.current.rawValue)
        selectedNode = v(.selectedNode, nil)
        autoNode = v(.autoNode, nil)
        delays = v(.delays, [:])
        diagnosis = v(.diagnosis, nil)
        lastEvaluated = v(.lastEvaluated, nil)
        evaluating = v(.evaluating, false)
        networkType = v(.networkType, "other")
        restricted = v(.restricted, false)
        routers = v(.routers, [])
        servers = v(.servers, [])
        lanRouter = v(.lanRouter, nil)
        events = v(.events, [])
        platform = v(.platform, "ios")
        hopping = v(.hopping, false)
    }

    enum Key: String, CodingKey {
        case status, paused, autoPaused, pausedUntil, connectedSince, busy, message, update, activeId, profiles, me, mePlace, settings
        case selectedNode, autoNode, delays, diagnosis, lastEvaluated, evaluating, networkType, restricted, routers, servers, lanRouter, lang, events, platform, hopping
    }
}

extension SettingsItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        desktopMode = (try? c.decode(String.self, forKey: .desktopMode)) ?? "proxy"
        bypassCN = (try? c.decode(Bool.self, forKey: .bypassCN)) ?? true
        autoReport = (try? c.decode(Bool.self, forKey: .autoReport)) ?? true
        mixedPort = (try? c.decode(Int.self, forKey: .mixedPort)) ?? 2080
        selection = (try? c.decode(String.self, forKey: .selection)) ?? "smart"
        preference = (try? c.decode(String.self, forKey: .preference)) ?? "balanced"
        autoPauseOnRouter = (try? c.decode(Bool.self, forKey: .autoPauseOnRouter)) ?? true
        hopMode = (try? c.decode(String.self, forKey: .hopMode)) ?? "all"
        hopDomains = (try? c.decode([String].self, forKey: .hopDomains)) ?? []
    }
}

/// What the home screen shows.
enum Phase: Equatable {
    case off, connecting, on, paused, routerPaused, stopping, error

    var title: String {
        switch self {
        case .on: return L("已受保護")
        case .routerPaused: return L("由路由器保護")
        case .paused: return L("已暫停")
        case .connecting: return L("連接中…")
        case .stopping: return L("斷開中…")
        case .error: return L("連接失敗")
        case .off: return L("未受保護")
        }
    }

    var tone: Color {
        switch self {
        case .on, .routerPaused: return .green
        case .paused: return .orange
        case .off, .error: return .red
        case .connecting, .stopping: return .accentColor
        }
    }

    var symbol: String {
        switch self {
        case .on, .routerPaused: return "checkmark.shield.fill"
        case .paused: return "pause.circle.fill"
        case .error: return "exclamationmark.shield.fill"
        case .connecting, .stopping: return "ellipsis.circle.fill"
        case .off: return "shield.slash.fill"
        }
    }
}

// MARK: - The app model

/// The state the screens show, and the actions they can take.
@MainActor
public final class AppModel: ObservableObject {
    @Published private(set) var state = AppState()
    @Published private(set) var world: WorldOutline?
    @Published private(set) var flags: FlagAtlas?

    /// A short message at the top (result of an action).
    @Published var toast: Toast?

    /// The tab (iPhone) or sidebar item (Mac) on show.
    @Published var tab: AppTab = .home

    /// Shows home, profiles, manage or settings (for screenshots).
    public func show(tab name: String) {
        if let t = AppTab(rawValue: name) { tab = t }
    }

    /// A server's page to open in the 管理 tab (for screenshots).
    @Published var startServer: String?

    public func show(server id: String) {
        tab = .manage
        startServer = id
    }

    /// A user's page on that server, and a router's page (for screenshots).
    @Published var startUser: String?
    @Published var startRouter: String?

    public func show(user id: String, server: String) {
        show(server: server)
        startUser = id
    }

    /// A server's certificate page (for screenshots).
    @Published var startCertificate = false

    public func show(certificate server: String) {
        show(server: server)
        startCertificate = true
    }

    public func show(router id: String) {
        tab = .manage
        startRouter = id
    }

    func setLanguage(_ code: String) { fire("setLanguage", ["code": code]) }

    /// Starts a new router's first-time setup, which needs no password.
    func setUp(_ r: LanRouterItem) {
        Task {
            var ready = r.paired
            if !ready { ready = await run("pairRouter", ["host": r.host, "claim": true], failure: L("未能開始設定")).succeeded }
            if ready { show(router: r.id) }
        }
    }

    /// The first state has arrived.
    @Published private(set) var ready = false

    let backend: Backend
    let demo: Bool

    public init(backend: Backend, demo: Bool = false) {
        self.backend = backend
        self.demo = demo
        backend.onState = { [weak self] dict in
            guard let self, let s = AppState.decode(dict) else { return }
            Lang.current = Lang(rawValue: s.lang) ?? .system
            if s != self.state { self.state = s }
            if !self.ready {
                self.ready = true
                self.loadMap()
                self.loadFlags()
            }
        }
        Task { [weak self] in
            // The Dart side pushes the state when it starts; ask too, in
            // case it started first.
            if let dict = try? await backend.call("state", nil) as? [String: Any] {
                self?.backend.onState?(dict)
            }
        }
    }

    private var loadingMap = false
    private var loadingFlags = false

    /// Loads the country flags once; again if it failed.
    func loadFlags() {
        guard flags == nil, !loadingFlags, ready else { return }
        loadingFlags = true
        Task {
            defer { loadingFlags = false }
            if let png = try? await backend.call("flagImage", nil) as? Data,
               let index = try? await backend.call("flagIndex", nil) as? String {
                flags = FlagAtlas(png: png, index: index)
            }
        }
    }

    /// Loads the world outline once; again if it failed.
    func loadMap() {
        guard world == nil, !loadingMap else { return }
        loadingMap = true
        Task {
            defer { loadingMap = false }
            if let data = try? await backend.call("mapData", nil) as? Data {
                world = WorldOutline(data)
            }
        }
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let error: Bool
    }

    func say(_ text: String, error: Bool = false) {
        toast = Toast(text: text, error: error)
    }

    enum Outcome {
        case ok(Any?)
        case failed

        var value: Any? {
            if case .ok(let v) = self { return v }
            return nil
        }

        var succeeded: Bool {
            if case .ok = self { return true }
            return false
        }
    }

    /// Runs an action; shows [done] on success and the error otherwise.
    @discardableResult
    func run(_ method: String, _ args: [String: Any]? = nil, done: String? = nil, failure: String? = nil) async -> Outcome {
        do {
            let r = try await backend.call(method, args)
            if let done { say(done) }
            return .ok(r)
        } catch {
            let text = error.localizedDescription
            say(failure.map { "\($0)：\(text)" } ?? text, error: true)
            return .failed
        }
    }

    func fire(_ method: String, _ args: [String: Any]? = nil, done: String? = nil, failure: String? = nil) {
        Task { await run(method, args, done: done, failure: failure) }
    }

    // Shorthands.
    func toggle() { fire("toggle") }
    func connect() { fire("connect") }
    func disconnect() { fire("disconnect") }
    func resume() { fire("resume") }
    func pause(minutes: Int) { fire("pause", ["minutes": minutes]) }
    func evaluate() { fire("evaluate") }
    func linesShown() { fire("linesShown") }
    func select(profile id: String) { fire("selectProfile", ["id": id]) }
    func select(node tag: String) { fire("selectNode", ["tag": tag]) }
    func clearMessage() { fire("clearMessage") }
    func closeUpdate() { fire("closeUpdate") }
    func connectToUpdate() { fire("connectToUpdate") }

    func set(_ values: [String: Any]) { fire("setSettings", ["values": values]) }

    /// Imports a `vpnhub://` or subscription link.
    func importLink(_ link: String) async {
        let r = await run("importLink", ["link": link], failure: L("導入失敗"))
        if let dict = r.value as? [String: Any], let name = dict["name"] as? String {
            say(L("已導入：\(name)（\(dict["nodes"] as? Int ?? 0) 個節點）"))
        }
    }

    private var lastLink: URL?
    private var lastLinkAt = Date.distantPast

    /// A link opened from outside the app (camera, browser).
    public func open(_ url: URL) {
        guard url.scheme == "vpnhub" else { return }
        // The app delegate and SwiftUI may both hand over the same link.
        if url == lastLink, Date().timeIntervalSince(lastLinkAt) < 3 { return }
        lastLink = url
        lastLinkAt = Date()
        switch url.host {
        case "admin-auth":
            // The passkey page returning; the sign-in is already waiting.
            return
        case "admin":
            Task { await addServer(link: url.absoluteString) }
            return
        default:
            break
        }
        Task {
            if let text = await run("openLink", ["link": url.absoluteString]).value as? String {
                say(text)
                // From the router's first-time setup page: go on with it here.
                if url.host == "router", let r = state.lanRouter, r.setup { show(router: r.id) }
            }
        }
    }

    /// The exits this user may pick, from the hub.
    /// Addresses and speed; the logic keeps them fresh while it is asked.
    func connectionInfo() async -> ConnectionInfo {
        ConnectionInfo(try? await backend.call("connectionInfo", nil))
    }

    func hopExits() async throws -> [HopExitItem] {
        HopExitItem.list(try await backend.call("hopExits", nil))
    }

    /// An admin's view of a server's Multi Hop: are exits set up, and every exit.
    func serverHop(_ serverID: String) async throws -> (ready: Bool, exits: [HopExitItem]) {
        let r = try await backend.call("serverHop", ["id": serverID]) as? [String: Any] ?? [:]
        return (r["ready"] as? Bool ?? false, HopExitItem.list(r["exits"]))
    }

    /// Picks the exit; an empty id turns Multi Hop off.
    func setHopExit(_ id: String) async -> Bool {
        await run("setHopExit", ["id": id], done: id.isEmpty ? L("已取消多跳") : L("已換多跳出口"), failure: L("未能設定出口")).succeeded
    }

    func setHopMode(_ mode: String, domains: [String]) {
        fire("setHopMode", ["mode": mode, "domains": domains])
    }

    /// One call to a paired router's LAN API.
    func router(_ id: String, _ op: String, _ args: [String: Any] = [:]) async throws -> Any? {
        try await backend.call("router", ["id": id, "op": op, "args": args])
    }
}
