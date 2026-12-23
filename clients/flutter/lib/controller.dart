import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:io';

import 'core/clash_api.dart';
import 'core/connection_info.dart';
import 'core/hop.dart';
import 'core/profile_fix.dart';
import 'core/diagnosis.dart';
import 'core/vpn_core.dart';
import 'geo.dart';
import 'hub_client.dart';
import 'models.dart';
import 'router_client.dart';
import 'server_admin.dart';
import 'i18n.dart';
import 'i18n.dart' as i18n;

/// App state: profiles, settings, the running core and the anti-blocking
/// loop (subscription refresh after port rotation, health checks, reports).
class AppController extends ChangeNotifier {
  AppController({VpnCore? core}) : core = core ?? VpnCore();

  final VpnCore core;
  final List<Profile> profiles = [];
  AppSettings settings = AppSettings();
  String? activeId;

  /// Latest latency per node tag (null = failed, absent = untested).
  final Map<String, int?> delays = {};
  String? selectedNode; // what the "proxy" selector currently uses
  String? autoNode; // what "auto" (url-test) picked
  String? message;
  bool busy = false;

  late String _apiSecret;
  String? _runningConfig;
  Timer? _evalTimer;
  Timer? _netTimer;
  Timer? _refreshTimer;
  Timer? _netDebounce;
  String? _netFingerprint;
  bool _evaluating = false;
  bool get evaluating => _evaluating;
  final Map<String, int> _findingRounds = {};
  bool _exitDown = false; // the Multi Hop exit did not answer last time

  /// Latest network diagnosis (null until the first evaluation).
  Diagnosis? diagnosis;
  DateTime? lastEvaluated;

  /// wifi / cellular / ethernet / other.
  String networkType = 'other';

  /// Recent automatic actions, newest first (shown in the UI).
  final List<AppEvent> events = [];

  /// Probe targets; overridable for tests. [probeUrl] is tested through
  /// each node by the core and must be https: sing-box ignores http URLs.
  String probeUrl = 'https://www.gstatic.com/generate_204';
  List<String> localProbeUrls = const [
    'http://connect.rom.miui.com/generate_204',
    'http://www.qualcomm.cn/generate_204',
    'http://cp.cloudflare.com/generate_204',
  ];
  StreamSubscription<CoreStatus>? _statusSub;

  // ---- pause ----

  /// End of a timed pause (15 min, 30 min, 2 h), or null.
  DateTime? pausedUntil;

  /// Paused because this device is on a VPN-HUB router's network.
  bool autoPaused = false;
  bool get paused => pausedUntil != null || autoPaused;
  Timer? _pauseTimer;

  // ---- VPN-HUB routers ----

  /// Routers this device has paired with.
  final List<PairedRouter> routers = [];

  /// The VPN-HUB router on the current network, if any.
  RouterInfo? lanRouter;

  /// The user turned the VPN on while on [lanRouter]'s network: do not
  /// auto-pause again until the network changes.
  bool _userOverride = false;
  Timer? _routerTimer;
  bool _scanning = false;

  // ---- VPN-HUB servers managed from the app ----

  /// Servers the admin signed in to (the token is kept, not the password).
  final List<AdminServer> servers = [];

  PairedRouter? get currentRouter => lanRouter == null ? null : routers.where((r) => r.id == lanRouter!.id).firstOrNull;

  CoreStatus get status => core.status;
  bool get connected => status == CoreStatus.connected;

  /// When the current connection came up (for the timer on the home page).
  DateTime? connectedSince;
  Profile? get active => profiles.where((p) => p.id == activeId).firstOrNull;
  ClashApi get clash => ClashApi(_apiSecret);

  /// Addresses and speed, for the card behind the state chip.
  late ConnectionWatch watch = ConnectionWatch(this);

  static const _kProfiles = 'profiles';
  static const _kSettings = 'settings';
  static const _kActive = 'active';
  static const _kSecret = 'api_secret';
  static const _kPendingServer = 'pending_server_report';
  static const _kPausedUntil = 'paused_until';
  static const _kAutoPaused = 'auto_paused';
  static const _kRouters = 'routers';
  static const _kServers = 'admin_servers';
  static const _kMe = 'my_location';

  /// Roughly where this device is (by its own IP, not the tunnel's), for
  /// the map. Looked up while the VPN is off.
  Spot? me;
  DateTime? _meAt;
  bool _locating = false;

  /// Whether to look up locations over the internet (off in tests).
  bool locate = true;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final list = p.getString(_kProfiles);
    if (list != null) {
      profiles
        ..clear()
        ..addAll((jsonDecode(list) as List).map((e) => Profile.fromJson(e as Map<String, dynamic>)));
    }
    final s = p.getString(_kSettings);
    if (s != null) settings = AppSettings.fromJson(jsonDecode(s) as Map<String, dynamic>);
    _useLanguage();
    activeId = p.getString(_kActive) ?? profiles.firstOrNull?.id;
    if (settings.selection == SelectionMode.manual) selectedNode = settings.node;
    if (settings.selection == SelectionMode.auto) selectedNode = 'auto';
    _apiSecret = p.getString(_kSecret) ?? _randomSecret();
    await p.setString(_kSecret, _apiSecret);
    final rs = p.getString(_kRouters);
    if (rs != null) {
      routers
        ..clear()
        ..addAll((jsonDecode(rs) as List).map((e) => PairedRouter.fromJson(e as Map<String, dynamic>)));
    }
    final ss = p.getString(_kServers);
    if (ss != null) {
      servers
        ..clear()
        ..addAll((jsonDecode(ss) as List).map((e) => AdminServer.fromJson(e as Map<String, dynamic>)));
    }
    final pu = p.getInt(_kPausedUntil);
    pausedUntil = pu == null ? null : DateTime.fromMillisecondsSinceEpoch(pu);
    autoPaused = p.getBool(_kAutoPaused) ?? false;
    final m = p.getString(_kMe);
    if (m != null) me = Spot.fromJson(jsonDecode(m) as Map<String, dynamic>);
    _statusSub = core.statusStream.listen((st) {
      if (st == CoreStatus.connected) {
        connectedSince ??= DateTime.now();
        if (paused) {
          // Android resumed by itself (timer, notification, left the router).
          _log(tr('VPN 已恢復'));
          _clearPause();
        }
        _startLoops();
        // First make sure the core runs on the line wanted, then look.
        unawaited(_applyNode().then((_) => evaluate()));
        unawaited(_locateServer());
      } else if (st != CoreStatus.connecting) {
        connectedSince = null;
        _stopLoops();
        // Off the tunnel again: where the device really is may have changed.
        if (st == CoreStatus.stopped || st == CoreStatus.paused) {
          Timer(const Duration(seconds: 2), () => unawaited(locateMe(force: true)));
        }
      }
      if (st == CoreStatus.error) message = core.lastError;
      notifyListeners();
    });
    _armPause();
    _routerTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      unawaited(scanRouter());
      unawaited(locateMe());
    });
    unawaited(scanRouter());
    unawaited(locateMe());
    notifyListeners();
  }

  /// Looks up [me] by a direct request, around the VPN if it is on.
  /// Without [force], at most every 15 minutes.
  Future<void> locateMe({bool force = false}) async {
    if (!locate || _locating || status == CoreStatus.connecting) return;
    if (!force && _meAt != null && DateTime.now().difference(_meAt!) < const Duration(minutes: 15)) return;
    _locating = true;
    try {
      final up = connected;
      // While connected, asked around the VPN: the app may have started, or
      // the phone moved, with it on.
      final s = await ownSpot(this);
      // No answer while connected: again in two minutes.
      _meAt = DateTime.now().subtract(Duration(minutes: s == null && up ? 13 : 0));
      // The answer is only good if the VPN did not come up or go meanwhile.
      if (s == null || connected != up || status == CoreStatus.connecting) return;
      if (s != me) {
        me = s;
        notifyListeners();
        final p = await SharedPreferences.getInstance();
        await p.setString(_kMe, jsonEncode(s.toJson()));
      }
    } finally {
      _locating = false;
    }
  }

  /// For a hub that does not say where it is: asks, through the tunnel,
  /// where the traffic comes out, and remembers it for the map.
  Future<void> _locateServer() async {
    final p = active;
    if (!locate || p == null || (p.location?.known ?? false)) return;
    final s = await traceSpot(proxyPort: settings.mixedPort);
    if (s == null || !connected || active?.id != p.id || (p.location?.known ?? false)) return;
    p.location = s;
    await _save();
    notifyListeners();
  }

  static String _randomSecret() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kProfiles, jsonEncode(profiles.map((e) => e.toJson()).toList()));
    await p.setString(_kSettings, jsonEncode(settings.toJson()));
    if (activeId != null) await p.setString(_kActive, activeId!);
  }

  void clearMessage() {
    if (message == null) return;
    message = null;
    notifyListeners();
  }

  Future<void> saveSettings() async {
    await _save();
    notifyListeners();
    if (connected) await reconnect();
  }

  /// Again, as the system's language may have changed.
  void _useLanguage() {
    i18n.setLanguage(settings.language);
    ChannelCore.useLanguage(i18n.lang.code);
  }

  void systemLanguageChanged() {
    _useLanguage();
    notifyListeners();
  }

  /// [code] of an [i18n.Lang]; empty follows the system.
  Future<void> setLanguage(String code) async {
    settings.language = code;
    _useLanguage();
    await _save();
    notifyListeners();
  }

  /// Selection mode / preference changes need no reconnect.
  Future<void> saveSelectionSettings() async {
    await _save();
    notifyListeners();
    if (!connected) return;
    if (settings.selection == SelectionMode.auto) {
      await selectNode('auto', manual: false);
    }
    await evaluate();
  }

  HubClient _hub(Profile p) => HubClient(p, proxyPort: connected ? settings.mixedPort : null);

  // ---- profiles ----

  Future<Profile> importLink(String link) async {
    final p = Profile.fromLink(link);
    if (p == null) throw HubException(tr('無法識別的鏈接，請使用面板上的 VPN-HUB 導入鏈接或訂閱鏈接'));
    final existing = profiles.where((e) => e.subUrl == p.subUrl).firstOrNull;
    final target = existing ?? p;
    await _hub(target).refreshInfo();
    if (existing == null) profiles.add(p);
    activeId ??= target.id;
    await _save();
    notifyListeners();
    return target;
  }

  Future<void> removeProfile(Profile p) async {
    if (p.id == activeId && connected) await disconnect();
    profiles.remove(p);
    if (activeId == p.id) activeId = profiles.firstOrNull?.id;
    await _save();
    notifyListeners();
  }

  Future<void> selectProfile(Profile p) async {
    final wasConnected = connected;
    activeId = p.id;
    await _save();
    notifyListeners();
    if (wasConnected) await reconnect();
  }

  Future<void> updateProfile(Profile p) async {
    await _hub(p).refreshInfo();
    await _save();
    notifyListeners();
  }

  // ---- connection ----

  /// What hops for [p]: nothing until an exit is picked. Being allowed to
  /// hop is not enough: the hub has nowhere to send that traffic, so the
  /// device was connected without internet.
  @visibleForTesting
  HopMode hopModeFor(Profile p) => p.hopEnabled && p.hopExit != null ? settings.hopMode : HopMode.off;

  Future<String> _fetchConfig(Profile p) async {
    final hub = _hub(p);
    final cfg = await hub.fetchConfig(
      platform: core.platform,
      mode: core.profileMode(settings),
      bypassCN: settings.bypassCN,
      mixedPort: settings.mixedPort,
      apiSecret: _apiSecret,
    );
    try {
      await hub.refreshInfo();
      await _save();
    } catch (_) {}
    return withNode(applyHop(directToHub(fixProfile(cfg), p.subUrl), hopModeFor(p), settings.hopDomains), p);
  }

  /// Lines the running profile's "proxy" selector offers.
  List<String> _nodeOptions = const [];

  /// The line to run on: the user's pick (by tag, or else a line of the
  /// same protocol when a rotation renamed it), "auto", or, with [smart],
  /// the line smart selection was on (so a restart does not flip lines).
  String? _wantedNode(Profile p, List<String> options, {bool smart = false}) {
    String? pick;
    switch (settings.selection) {
      case SelectionMode.auto:
        pick = 'auto';
      case SelectionMode.manual:
        final t = settings.node;
        if (t != null && options.contains(t)) {
          pick = t;
        } else if (settings.nodeProto != null) {
          pick = p.nodes.where((n) => n.proto == settings.nodeProto && options.contains(n.tag)).firstOrNull?.tag;
        }
      case SelectionMode.smart:
        if (smart) pick = selectedNode;
    }
    return pick != null && options.contains(pick) ? pick : null;
  }

  /// Every line that can carry traffic, the one to run on first: the
  /// user's pick (or, in smart mode, the line it was on), then other lines
  /// of that protocol, then the rest by preference.
  List<String> _pickOrder(Profile p) {
    final want = _wantedNode(p, _nodeOptions, smart: true);
    final proto = want == null ? null : p.nodeByTag(want)?.proto;
    int rank(String t) {
      final pr = p.nodeByTag(t)?.proto;
      if (t == want) return -2;
      if (proto != null && pr == proto) return -1;
      return protoBias(pr, settings.preference);
    }

    final lines = [
      for (final t in _nodeOptions)
        if (t != 'auto' && t != 'direct') t,
    ];
    final at = {for (final (i, t) in lines.indexed) t: i};
    return lines..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : at[a]! - at[b]!);
  }

  /// Puts the line to run on into the profile, at the head of a `pick`
  /// group that the core itself keeps alive: it stays on that line while
  /// the line answers and moves to the next one when it does not. A line
  /// written straight into `proxy` would leave the device without internet
  /// once blocked, with nobody to change it while the app is suspended.
  @visibleForTesting
  String withNode(String cfg, Profile p) {
    try {
      final j = jsonDecode(cfg) as Map<String, dynamic>;
      final outs = j['outbounds'] as List;
      final maps = outs.whereType<Map<String, dynamic>>();
      final sel = maps.where((o) => o['tag'] == 'proxy' && o['type'] == 'selector').firstOrNull;
      if (sel == null) return cfg;
      _nodeOptions = [
        for (final o in (sel['outbounds'] as List? ?? const []))
          if (o != _pick) '$o',
      ];
      final auto = maps.where((o) => o['tag'] == 'auto').firstOrNull;
      // A silently blocked line is only noticed by these tests.
      const pace = {'interval': '30s', 'idle_timeout': '5m'};
      for (final g in maps) {
        if (g['type'] == 'urltest') g.addAll(pace);
      }
      final lines = _pickOrder(p);
      if (lines.isNotEmpty) {
        outs
          ..removeWhere((o) => o is Map && o['tag'] == _pick)
          ..insert(0, <String, dynamic>{
            'type': 'urltest',
            'tag': _pick,
            'outbounds': lines,
            'url': auto?['url'] ?? ClashApi.testUrl,
            ...pace,
            // Far above any delay: a faster line is no reason to leave.
            'tolerance': 30000,
            'interrupt_exist_connections': false,
          });
        sel['outbounds'] = [..._nodeOptions, _pick];
        sel['default'] = settings.selection == SelectionMode.auto && _nodeOptions.contains('auto') ? 'auto' : _pick;
      }
      // The rule lists are fetched while the core starts, when a WireGuard
      // or OpenVPN line is not up yet; going through it, the start failed.
      if (auto != null) {
        for (final c in (j['http_clients'] as List?) ?? const []) {
          if (c is Map && c['detour'] == 'proxy') c['detour'] = 'auto';
        }
      }
      return const JsonEncoder.withIndent('  ').convert(j);
    } catch (_) {
      return cfg;
    }
  }

  /// The group [withNode] adds.
  static const _pick = 'pick';

  /// What `proxy` is on: a line, or "auto".
  Future<String?> _line() async {
    final now = await clash.now('proxy');
    return now == _pick ? clash.now(_pick) : now;
  }

  /// Moves the `pick` group to [tag] if that line answers. The group only
  /// leaves a line whose last test failed, so the others' results are
  /// dropped (a test that cannot finish does that); the core tests them
  /// again within its interval.
  Future<bool> _steer(String tag) async {
    if (await clash.now('proxy') != _pick) await clash.select('proxy', _pick);
    final cur = await clash.now(_pick);
    if (cur == tag) return true;
    if (await clash.delay(tag, timeoutMs: 5000) == null) return false;
    Future<void> drop(String t) => clash.delay(t, timeoutMs: 1);
    await Future.wait([
      for (final t in _nodeOptions)
        if (t != 'auto' && t != 'direct' && t != tag && t != cur) drop(t),
    ]);
    if (cur != null) await drop(cur);
    return await clash.now(_pick) == tag;
  }

  String _lineLabel(Profile p, String? tag) {
    final n = tag == null ? null : p.nodeByTag(tag);
    return n == null ? (tag ?? tr('其他線路')) : '${NodeInfo.protoLabel(n.proto)} ${n.portLabel}';
  }

  /// Once the core is up: puts it on the wanted line and checks that it
  /// is there, retrying while the core's controller and the line start.
  /// When the line picked does not answer, says so: the core is on
  /// another one, so the device still has internet.
  Future<void> _applyNode() async {
    final p = active;
    if (p == null) return;
    final group = settings.selection == SelectionMode.auto ? 'auto' : _pick;
    final want = settings.selection == SelectionMode.manual ? _wantedNode(p, _nodeOptions) : null;
    var up = false;
    final since = DateTime.now();
    for (var i = 0; i < 12 && DateTime.now().difference(since) < const Duration(seconds: 12); i++) {
      if (!connected) return;
      try {
        // sing-box's cache may have brought back an older choice.
        if (await clash.now('proxy') != group) {
          await clash.select('proxy', group);
          await clash.closeConnections();
        }
        up = true;
        if (want == null || await _steer(want)) {
          selectedNode = await _line();
          if (want != null) {
            if (settings.node != want) {
              // Found again by protocol after a rotation.
              settings.node = want;
              await _save();
            }
            _log(tr('使用線路：{}', [_lineLabel(p, want)]));
          }
          notifyListeners();
          return;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    if (!connected) return;
    try {
      selectedNode = await _line();
    } catch (_) {}
    _log(up && want != null ? tr('{} 連不上，暫時使用 {}', [_lineLabel(p, want), _lineLabel(p, selectedNode)]) : tr('未能切換到所選線路，請再揀一次'), warn: true);
    notifyListeners();
  }

  /// Waits (at most [max]) for the core to reach one of [want].
  Future<void> _waitFor(Set<CoreStatus> want, Duration max) async {
    if (want.contains(status)) return;
    try {
      await core.statusStream.firstWhere(want.contains).timeout(max);
    } catch (_) {}
  }

  static const _down = {CoreStatus.stopped, CoreStatus.error};

  /// Stops the core and waits until it is down, so a new start never
  /// meets the old tunnel still running.
  Future<void> _stopFully() async {
    await core.stop();
    await _waitFor(_down, const Duration(seconds: 8));
  }

  // ---- Multi Hop ----

  /// Whether this device's traffic (some or all) goes on to the exit now.
  bool get hopping {
    final p = active;
    return p != null &&
        p.hopEnabled &&
        (p.hopExit?.ready ?? false) &&
        settings.hopMode != HopMode.off &&
        !(settings.hopMode == HopMode.only && settings.hopDomains.isEmpty);
  }

  /// Every exit the active profile's user may pick.
  Future<List<HopExit>> hopExits() async {
    final p = active;
    if (p == null) return [];
    final list = await _hub(p).hopExits();
    await _save();
    notifyListeners();
    return list;
  }

  /// Picks the exit. The hub reroutes at once; this device reconnects
  /// only when it was not hopping before.
  Future<void> setHopExit(String id) async {
    final p = active;
    if (p == null) return;
    await _hub(p).setHopExit(id);
    await _save();
    _log(id.isEmpty ? tr('已取消多跳出口') : tr('多跳出口：{}', [hopExitLabel(p.hopExit)]));
    notifyListeners();
    // Reconnect so every connection goes out of the new exit at once.
    if (connected || status == CoreStatus.connecting) await reconnect();
  }

  /// What hops on this device.
  Future<void> setHopMode(HopMode mode, List<String> domains) async {
    settings
      ..hopMode = mode
      ..hopDomains = {for (final d in domains) ?cleanDomain(d)}.toList();
    await saveSettings();
  }

  /// [user]: the user asked for it (rather than an automatic resume), so a
  /// pause is cancelled and auto-pause on a router network is overridden.
  Future<void> connect({bool user = false}) async {
    if (user) {
      if (lanRouter != null) _userOverride = true;
      if (paused) _clearPause();
    }
    final p = active;
    if (p == null) {
      message = tr('請先導入訂閱');
      notifyListeners();
      return;
    }
    await _guard(() async {
      // A stop still under way (or an old tunnel) must be gone first.
      if (status == CoreStatus.stopping) await _waitFor(_down, const Duration(seconds: 8));
      final cfg = await _fetchConfig(p);
      _runningConfig = cfg;
      delays.clear();
      diagnosis = null; // the last connection's; this one is not tested yet
      _exitDown = false;
      await core.start(cfg);
    });
  }

  Future<void> disconnect({bool user = false}) async {
    if (user && paused) _clearPause();
    await _guard(() async {
      await _stopFully();
      _runningConfig = null;
    });
  }

  /// Disconnects, waits until the old tunnel is down, then connects with
  /// a freshly built profile: after a line, host or exit change, or the
  /// end of a pause, nothing of the old connection is left.
  Future<void> reconnect({bool user = false}) async {
    await disconnect();
    await connect(user: user);
  }

  Future<void> toggle() => connected || status == CoreStatus.connecting ? disconnect(user: true) : connect(user: true);

  // ---- pause ----

  /// Pauses the VPN for [d] (Surfshark-style 15 min / 30 min / 2 h).
  Future<void> pause(Duration d) async {
    if (!connected) return;
    final until = DateTime.now().add(d);
    pausedUntil = until;
    autoPaused = false;
    await _savePause();
    _log(tr('已暫停 VPN，{} 自動恢復', [_hm(until)]));
    await _guard(() => core.pause(until: until));
    // Make sure it did pause: a tunnel still carrying traffic is stopped.
    await _waitFor({CoreStatus.paused, ..._down}, const Duration(seconds: 8));
    if (connected) {
      _log(tr('暫停未生效，已直接斷開'), warn: true);
      await _guard(_stopFully);
    }
    _armPause();
  }

  /// Ends a pause now (button): a clean reconnect, not the paused tunnel.
  Future<void> resume() async {
    _clearPause();
    await reconnect(user: true);
  }

  void _clearPause() {
    pausedUntil = null;
    autoPaused = false;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    unawaited(_savePause());
    notifyListeners();
  }

  void _armPause() {
    _pauseTimer?.cancel();
    final until = pausedUntil;
    if (until == null) return;
    final left = until.difference(DateTime.now());
    if (left <= Duration.zero) {
      _clearPause();
      if (!connected) unawaited(reconnect());
      return;
    }
    _pauseTimer = Timer(left, () {
      _log(tr('暫停時間已到，恢復 VPN'));
      _clearPause();
      if (!connected) unawaited(reconnect());
    });
  }

  Future<void> _savePause() async {
    final p = await SharedPreferences.getInstance();
    if (pausedUntil == null) {
      await p.remove(_kPausedUntil);
    } else {
      await p.setInt(_kPausedUntil, pausedUntil!.millisecondsSinceEpoch);
    }
    await p.setBool(_kAutoPaused, autoPaused);
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  // ---- VPN-HUB routers ----

  /// Looks for a VPN-HUB router on the current network, then pauses this
  /// device's VPN on it (unless the user turned the VPN on there) and
  /// resumes once the device leaves.
  Future<void> scanRouter() async {
    if (_scanning) return;
    _scanning = true;
    try {
      final r = await RouterClient.discover(paired: routers);
      final changed = r?.id != lanRouter?.id || r?.setup != lanRouter?.setup;
      lanRouter = r;
      if (r != null) {
        final known = routers.where((p) => p.id == r.id).firstOrNull;
        if (known != null && known.host != r.host && r.host != RouterClient.dnsName) {
          known.host = r.host; // the router's LAN address changed
          await _saveRouters();
        }
      }
      if (changed) {
        _userOverride = false;
        if (r != null) _log(tr('偵測到 VPN-HUB 路由器「{}」', [r.name]));
        notifyListeners();
      }
      if (r != null && !r.setup && connected && settings.autoPauseOnRouter && !_userOverride && !busy) {
        autoPaused = true;
        pausedUntil = null;
        _pauseTimer?.cancel();
        await _savePause();
        _log(tr('已連上路由器「{}」的網絡，整個網絡已經翻牆，自動暫停本機 VPN', [r.name]));
        await _guard(() => core.pause(routerHosts: {r.host, RouterClient.dnsName, ...routers.map((p) => p.host)}.toList()));
      } else if (r == null && autoPaused && !connected && status != CoreStatus.connecting) {
        _log(tr('已離開路由器的網絡，恢復 VPN'));
        _clearPause();
        await reconnect();
      }
    } catch (e) {
      debugPrint('router scan: $e');
    } finally {
      _scanning = false;
    }
  }

  static String deviceName() {
    final os = Platform.isAndroid
        ? 'Android'
        : Platform.isIOS
        ? 'iPhone/iPad'
        : Platform.isMacOS
        ? 'Mac'
        : Platform.isWindows
        ? 'Windows'
        : 'Linux';
    try {
      return '$os ${Platform.localHostname}'.trim();
    } catch (_) {
      return os;
    }
  }

  /// Pairs with a router once, by its admin password or a QR code.
  /// [claim]: a router in its first-time setup needs neither.
  Future<PairedRouter> pairRouter(String host, {String? password, String? code, String? pin, bool claim = false}) async {
    final r = await RouterClient.pair(host, password: password, code: code, pin: pin, claim: claim, device: deviceName());
    routers
      ..removeWhere((e) => e.id == r.id)
      ..add(r);
    await _saveRouters();
    _log(tr('已和路由器「{}」配對', [r.name]));
    unawaited(scanRouter());
    notifyListeners();
    return r;
  }

  /// Pairs from a `vpnhub://router?...` link (QR code in LuCI).
  Future<PairedRouter> pairRouterLink(String link) async {
    final l = RouterPairLink.parse(link);
    if (l == null) throw RouterException(tr('這不是路由器配對二維碼'));
    return pairRouter(l.host, code: l.code, pin: l.pin);
  }

  RouterClient routerClient(PairedRouter r) => RouterClient(r, onPin: () => unawaited(_saveRouters()));

  final routerBackups = RouterBackups();

  /// Saves the router's settings on this device.
  Future<void> backupRouter(PairedRouter r) async => routerBackups.add(r.id, await routerClient(r).get('backup'));

  /// Puts a saved copy back on [r] (it may come from another router).
  Future<Map<String, dynamic>> restoreRouter(PairedRouter r, String backup) async =>
      routerClient(r).post('restore', {'backup': await routerBackups.read(backup)});

  /// The link that gives a router one of this device's subscriptions.
  Future<String> linkOf(Profile p) async => profileLink(p, await HubClient(p, proxyPort: _proxy).publicKeyPin());

  static String profileLink(Profile p, String? pin) => Uri(
    scheme: 'vpnhub',
    host: 'import',
    queryParameters: {'url': p.subUrl, 'fp': ?p.certSha256, 'pin': ?pin, 'name': p.name},
  ).toString().replaceAll('+', '%20');

  /// Forgets a router that has been reset: its token is gone already.
  Future<void> dropRouter(PairedRouter r) async {
    routers.removeWhere((e) => e.id == r.id);
    await _saveRouters();
    notifyListeners();
  }

  Future<void> forgetRouter(PairedRouter r) async {
    try {
      await routerClient(r).unpair();
    } catch (_) {}
    routers.removeWhere((e) => e.id == r.id);
    await _saveRouters();
    notifyListeners();
  }

  // ---- servers ----

  AdminClient admin(AdminServer s) => AdminClient(s, proxyPort: connected ? settings.mixedPort : null);

  /// The certificate pinned by an imported subscription from the same
  /// server (the panel and subscriptions share one listener).
  String? _knownPin(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return null;
    for (final p in profiles) {
      final s = Uri.tryParse(p.subUrl);
      if (s != null && p.certSha256 != null && s.host == u.host && s.port == u.port) return p.certSha256;
    }
    return null;
  }

  /// Signs in to a server (again, when [url] is one already added).
  /// [trust]: a certificate fingerprint the user confirmed. Throws
  /// `passkey` when the passkey comes next: open its page in the browser
  /// and call [waitPasskey].
  Future<AdminServer> signIn(String url, String username, String password, {String? trust}) async {
    final base = AdminClient.normalize(url);
    final old = servers.where((e) => e.url == base).firstOrNull;
    final pin = trust ?? old?.certSha256 ?? _knownPin(base);
    return _keep(() => AdminClient.login(base, username, password, pin: pin, proxyPort: _proxy), base, pin);
  }

  /// `vpnhub://admin?u=<panel>&c=<one-time code>[&fp=&pin=]`: the panel's
  /// "add to the phone app" link. Throws `passkey` like [signIn].
  Future<AdminServer> addServerLink(String link) async {
    final q = Uri.parse(link).queryParameters;
    final u = q['u'], code = q['c'];
    if (u == null || code == null) throw AdminException(tr('這個連結不完整，請在面板再產生一個'));
    final base = AdminClient.normalize(u);
    final old = servers.where((e) => e.url == base).firstOrNull;
    final pin = q['fp'] ?? old?.certSha256 ?? _knownPin(base);
    return _keep(() => AdminClient.codeLogin(base, code, pin: pin, proxyPort: _proxy), base, pin);
  }

  /// Panels waiting on a passkey: ticket -> (panel, pinned certificate).
  final _passkeyWaits = <String, (String, String?)>{};

  /// Finishes a sign-in once the browser has checked the passkey.
  Future<AdminServer> waitPasskey(String ticket) async {
    final w = _passkeyWaits[ticket];
    if (w == null) throw AdminException(tr('登入已逾時，請再輸入一次密碼'));
    final (base, pin) = w;
    try {
      return await _keep(() => AdminClient.waitPasskey(base, ticket, pin: pin, proxyPort: _proxy), base, pin);
    } finally {
      _passkeyWaits.remove(ticket);
    }
  }

  int? get _proxy => connected ? settings.mixedPort : null;

  Future<AdminServer> _keep(Future<AdminServer> Function() signIn, String base, String? pin) async {
    final AdminServer s;
    try {
      s = await signIn();
    } on AdminException catch (e) {
      final t = e.ticket;
      if (e.code == 'passkey' && t != null) _passkeyWaits[t] = (base, pin);
      rethrow;
    }
    final i = servers.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      if (s.username.isEmpty) s.username = servers[i].username;
      servers[i] = s;
    } else {
      servers.add(s);
    }
    await _saveServers();
    _log(tr('已登入伺服器「{}」', [s.name]));
    notifyListeners();
    return s;
  }

  Future<void> forgetServer(AdminServer s) async {
    servers.removeWhere((e) => e.id == s.id);
    await _saveServers();
    notifyListeners();
  }

  /// Calls a server's panel API. An expired sign-in clears the token,
  /// so the app asks for the password.
  Future<Object?> serverCall(AdminServer s, String method, String path, [Object? body]) async {
    final c = admin(s);
    try {
      return await c.call(method, path, body);
    } on AdminException catch (e) {
      if (e.code == 'expired' && s.token.isNotEmpty) {
        s.token = '';
        await _saveServers();
        notifyListeners();
      }
      rethrow;
    } finally {
      if (c.renewed) await _saveServers();
    }
  }

  Future<void> _saveServers() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kServers, jsonEncode(servers.map((e) => e.toJson()).toList()));
  }

  Future<void> _saveRouters() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kRouters, jsonEncode(routers.map((e) => e.toJson()).toList()));
  }

  Future<void> _guard(Future<void> Function() f) async {
    busy = true;
    message = null;
    notifyListeners();
    try {
      await f();
    } catch (e) {
      message = e.toString();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Selects a node. A choice by the user is kept (manual mode, or auto
  /// for "auto"), also before connecting; while connected, the VPN then
  /// reconnects on it so nothing stays on the old line. [manual] false:
  /// an automatic switch, made in place.
  Future<void> selectNode(String tag, {bool manual = true}) async {
    if (!manual) {
      try {
        await clash.select('proxy', tag);
        selectedNode = tag;
      } catch (e) {
        message = tr('切換節點失敗：{}', [e]);
      }
      notifyListeners();
      return;
    }
    final mode = tag == 'auto' ? SelectionMode.auto : SelectionMode.manual;
    final same = settings.selection == mode && (mode == SelectionMode.auto || settings.node == tag);
    final n = active?.nodeByTag(tag);
    settings
      ..selection = mode
      ..node = mode == SelectionMode.manual ? tag : settings.node
      ..nodeProto = mode == SelectionMode.manual ? n?.proto : settings.nodeProto;
    await _save();
    selectedNode = tag;
    notifyListeners();
    final running = connected || status == CoreStatus.connecting;
    if (!running || (same && connected && await _runningOn(tag))) return;
    _log(tr('改用{}，重新連接', [n == null ? tr('自動選擇') : ' ${NodeInfo.protoLabel(n.proto)} ${n.portLabel}']));
    await reconnect();
  }

  Future<bool> _runningOn(String tag) async {
    try {
      return await _line() == tag;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshDelays() async {
    final p = active;
    if (p == null || !connected) return;
    try {
      selectedNode = await _line();
      autoNode = await clash.now('auto');
    } catch (_) {}
    await Future.wait(
      p.nodes.map((n) async {
        delays[n.tag] = await clash.delay(n.tag);
        notifyListeners();
      }),
    );
    notifyListeners();
  }

  // ---- anti-blocking loop ----

  void _startLoops() {
    _stopLoops();
    _evalTimer = Timer.periodic(const Duration(minutes: 2), (_) => evaluate());
    _netTimer = Timer.periodic(const Duration(seconds: 10), (_) => _watchNetwork());
    _refreshTimer = Timer.periodic(const Duration(minutes: 10), (_) => _maybeRefresh());
    unawaited(_watchNetwork());
  }

  void _stopLoops() {
    _evalTimer?.cancel();
    _netTimer?.cancel();
    _refreshTimer?.cancel();
    _netDebounce?.cancel();
    _evalTimer = _netTimer = _refreshTimer = _netDebounce = null;
  }

  void _log(String text, {bool warn = false}) {
    events.insert(0, AppEvent(DateTime.now(), text, warn: warn));
    if (events.length > 30) events.removeLast();
    debugPrint('vpnhub: $text');
  }

  /// Re-download the profile when the hub has rotated (or will rotate)
  /// ports, or when the advertised update interval has passed.
  Future<void> _maybeRefresh({bool force = false}) async {
    final p = active;
    if (p == null || !connected) return;
    final now = DateTime.now();
    final due =
        force ||
        p.updatedAt == null ||
        now.difference(p.updatedAt!) > Duration(hours: max(1, p.updateHours)) ||
        (p.nextRotation != null && now.isAfter(p.nextRotation!));
    if (!due) return;
    try {
      final cfg = await _fetchConfig(p);
      if (!sameProfile(cfg, _runningConfig)) {
        _log(tr('伺服器端口已更新，已重新載入設定'));
        _runningConfig = cfg;
        // Stop the old tunnel fully before the new one starts.
        await _stopFully();
        await core.start(cfg);
      }
    } catch (e) {
      debugPrint('refresh failed: $e');
    }
  }

  /// Whether [a] and [b] differ at most in which line is tried first: the
  /// running core moves between lines by itself, no reason to restart it.
  @visibleForTesting
  static bool sameProfile(String a, String? b) {
    if (a == b || b == null) return a == b;
    String plain(String cfg) {
      final j = jsonDecode(cfg) as Map<String, dynamic>;
      for (final o in (j['outbounds'] as List? ?? const [])) {
        if (o is Map && o['tag'] == _pick) o['outbounds'] = [...o['outbounds'] as List]..sort();
      }
      return jsonEncode(j);
    }

    try {
      return plain(a) == plain(b);
    } catch (_) {
      return false;
    }
  }

  /// Re-evaluates soon after the device changes network (Wi-Fi <-> 4G,
  /// new hotspot...), since the best protocol depends on the network.
  Future<void> _watchNetwork() async {
    List<NetworkInterface> list;
    try {
      list = await NetworkInterface.list(includeLoopback: false);
    } catch (_) {
      return;
    }
    // Ignore our own tunnel interfaces.
    list = list.where((i) => !tunnelName.hasMatch(i.name)).toList();
    final fp = (list.map((i) => '${i.name}=${i.addresses.map((a) => a.address).join(',')}').toList()..sort()).join(';');
    final type = networkTypeOf(list.map((i) => i.name));
    if (_netFingerprint == null) {
      _netFingerprint = fp;
      networkType = type;
      return;
    }
    if (fp == _netFingerprint) return;
    _netFingerprint = fp;
    networkType = type;
    _findingRounds.clear(); // old findings belong to the old network
    _log(tr('網絡已變更（{}），重新評估線路', [_netLabel(type)]));
    notifyListeners();
    _netDebounce?.cancel();
    _netDebounce = Timer(const Duration(seconds: 3), () => evaluate());
  }

  static String _netLabel(String t) => {'wifi': 'Wi-Fi', 'cellular': tr('流動數據'), 'ethernet': tr('有線網絡')}[t] ?? tr('其他網絡');

  /// Whether the device itself can reach the internet (mainland sites).
  ///
  /// Done with a plain HTTP request rather than the core's delay test:
  /// sing-box replaces `http://` test URLs with its default
  /// (www.gstatic.com), which is blocked in mainland China, so a delay
  /// test through `direct` would always report "offline" there.
  Future<bool> _probeLocal() async {
    Future<bool> one(String url) async {
      final c = HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionTimeout = const Duration(seconds: 4);
      try {
        final req = await c.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 4));
        final resp = await req.close().timeout(const Duration(seconds: 4));
        await resp.drain<void>();
        return resp.statusCode < 500;
      } catch (_) {
        return false;
      } finally {
        c.close(force: true);
      }
    }

    final results = await Future.wait(localProbeUrls.map(one));
    return results.any((ok) => ok);
  }

  Future<NodeProbe> _probeNode(NodeInfo n) async {
    final samples = <int?>[];
    for (var i = 0; i < 3; i++) {
      samples.add(await clash.delay(n.tag, url: probeUrl, timeoutMs: 5000));
    }
    return NodeProbe(n, samples);
  }

  /// Probes the local network and every node, then
  ///  * picks the best node for the current network (smart mode),
  ///  * reports ports / protocols that look blocked (after two rounds),
  ///  * remembers a probable server IP block and reports it once the hub
  ///    is reachable again.
  Future<void> evaluate() async {
    final p = active;
    if (p == null || !connected || _evaluating || p.nodes.isEmpty) return;
    _evaluating = true;
    notifyListeners();
    try {
      final localOk = await _probeLocal();
      final probes = await Future.wait(p.nodes.map(_probeNode));
      if (!connected) return;
      String? current;
      try {
        current = await _line();
        autoNode = await clash.now('auto');
      } catch (_) {}
      final d = diagnose(probes: probes, localOk: localOk, current: current, preference: settings.preference);
      final previous = diagnosis?.condition;
      diagnosis = d;
      lastEvaluated = DateTime.now();
      for (final pr in probes) {
        delays[pr.node.tag] = pr.median;
      }
      final previousLine = selectedNode;
      selectedNode = current;
      if (d.condition != previous) {
        switch (d.condition) {
          case NetCondition.offline:
            _log(tr('本機網絡無法上網，暫停偵測'), warn: true);
          case NetCondition.udpRestricted:
            _log(tr('目前網絡限制 UDP，已改用 TCP 協議'), warn: true);
          case NetCondition.serverUnreachable:
            _log(tr('所有節點都無法連接：伺服器 IP 可能被封鎖'), warn: true);
          default:
        }
      }

      // Selection.
      if (settings.selection == SelectionMode.smart && d.best != null && d.best != current) {
        if (await _steer(d.best!)) _log(tr('智能選擇：{}', [_lineLabel(p, d.best)]));
        selectedNode = await _line();
      } else if (settings.selection == SelectionMode.manual) {
        // The core left a line that stopped answering: say so, and go back
        // once the line has recovered.
        final want = _wantedNode(p, _nodeOptions);
        if (want != null && want != current) {
          final ok = probes.where((e) => e.node.tag == want).firstOrNull?.successRate == 1;
          if (ok && await _steer(want)) {
            _log(tr('{} 已恢復，轉回所選線路', [_lineLabel(p, want)]));
          } else if (current != previousLine) {
            _log(tr('{} 連不上，暫時使用 {}', [_lineLabel(p, want), _lineLabel(p, current)]), warn: true);
          }
          selectedNode = await _line();
        }
      } else if (settings.selection == SelectionMode.auto && current != 'auto') {
        await clash.select('proxy', 'auto');
        selectedNode = 'auto';
      }

      // The lines above only show that the hub answers; with Multi Hop the
      // traffic also needs the exit.
      final exitOk = !hopping || d.condition == NetCondition.offline || await clash.delay('hop') != null;
      if (!exitOk && !_exitDown) _log(tr('多跳出口 {} 連不上，請換另一個國家或取消多跳', [hopExitLabel(p.hopExit)]), warn: true);
      if (exitOk && _exitDown) _log(tr('多跳出口已恢復'));
      _exitDown = !exitOk;

      await _handleFindings(p, d);
      if (d.condition == NetCondition.normal || d.condition == NetCondition.udpRestricted) {
        await _flushServerReport(p);
      }
    } catch (e) {
      debugPrint('evaluate failed: $e');
    } finally {
      _evaluating = false;
      notifyListeners();
    }
  }

  Future<void> _handleFindings(Profile p, Diagnosis d) async {
    final keys = d.findings.map((f) => f.key).toSet();
    _findingRounds.removeWhere((k, _) => !keys.contains(k));
    // A port that fails here may already have been rotated away (another
    // user reported it), so fetch the current ports after any finding.
    var refresh = false;
    for (final f in d.findings) {
      final rounds = (_findingRounds[f.key] ?? 0) + 1;
      _findingRounds[f.key] = rounds;
      if (rounds != 2) continue; // act once, after it was seen twice in a row
      switch (f.kind) {
        case FindingKind.server:
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_kPendingServer, DateTime.now().toIso8601String());
          // The hub may have moved to a new IP: try the subscription.
          unawaited(_maybeRefresh(force: true));
        case FindingKind.port:
        case FindingKind.protocol:
          refresh = true;
          final n = f.node!;
          final what = f.kind == FindingKind.port
              ? tr('{} 端口 {} 疑似被封', [NodeInfo.protoLabel(n.proto), n.portLabel])
              : tr('{} 協議疑似被識別封鎖', [NodeInfo.protoLabel(n.proto)]);
          if (!settings.autoReport) {
            _log(what, warn: true);
            continue;
          }
          try {
            final r = await _hub(p)
                .report(kind: f.kind.name, proto: n.proto, port: f.kind == FindingKind.port ? n.port : 0, network: networkType, detail: f.detail);
            _log(r ? tr('{}，伺服器已更換端口', [what]) : tr('{}，已通知伺服器', [what]), warn: true);
          } catch (e) {
            _log(tr('{}（回報失敗：{}）', [what, e]), warn: true);
          }
      }
    }
    if (refresh) await _maybeRefresh(force: true);
  }

  Future<void> _flushServerReport(Profile p) async {
    final prefs = await SharedPreferences.getInstance();
    final since = prefs.getString(_kPendingServer);
    if (since == null || !settings.autoReport) return;
    try {
      await _hub(p).report(kind: 'server', network: networkType, detail: 'unreachable since $since');
      await prefs.remove(_kPendingServer);
      _log(tr('已向伺服器回報先前的連接中斷'));
    } catch (_) {}
  }

  @override
  void dispose() {
    _stopLoops();
    _routerTimer?.cancel();
    _pauseTimer?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }
}

/// One automatic action shown in the activity list.
class AppEvent {
  AppEvent(this.time, this.text, {this.warn = false});
  final DateTime time;
  final String text;
  final bool warn;
}
