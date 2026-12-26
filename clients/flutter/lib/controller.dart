import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:io';

import 'app_version.dart';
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
  String? get autoNode => selectedNode == 'auto' ? null : selectedNode;
  String? _home; // the line to be on: the core may have had to leave it
  DateTime? _lastFull;
  final _random = Random();
  String? message;
  bool busy = false;

  late String _apiSecret;
  String? _runningConfig;
  @visibleForTesting
  set running(String cfg) => _runningConfig = cfg;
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
  static const _kUpdateUntil = 'update_until';
  static const _kUpdateSeen = 'update_seen';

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
    final uu = p.getInt(_kUpdateUntil);
    _updateUntil = uu == null ? null : DateTime.fromMillisecondsSinceEpoch(uu);
    _updateSeen = p.getString(_kUpdateSeen);
    final m = p.getString(_kMe);
    if (m != null) me = Spot.fromJson(jsonDecode(m) as Map<String, dynamic>);
    _statusSub = core.statusStream.listen((st) {
      if (st == CoreStatus.connected) {
        connectedSince ??= DateTime.now();
        if (message != null && message == core.lastError) message = null; // it came back
        if (paused) {
          // Android resumed by itself (timer, notification, left the router).
          _log(tr('VPN 已恢復'));
          _clearPause();
        }
        _startLoops();
        // First make sure the core runs on the line wanted, then look.
        unawaited(_applyNode().then((_) => evaluate(full: _eager, brisk: false)));
        unawaited(_locateServer());
        unawaited(_noteDeaths());
        unawaited(_checkVersion());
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
    unawaited(_dropUpdate());
    notifyListeners();
  }

  // ---- this app's own version ----

  /// This app's version; tests set another.
  String version = appVersion;

  DateTime? _updateUntil;
  String? _updateSeen;
  Timer? _updateTimer;

  bool get _tooOld => olderThan(version, active?.appMin);
  bool get _mayUpdate => _updateUntil?.isAfter(DateTime.now()) ?? false;

  /// The half hour to update is given once a day.
  bool get _mayAllow => _updateUntil == null || DateTime.now().difference(_updateUntil!) > const Duration(hours: 24);

  /// The reminder to update, if any. Of a new version it is shown until
  /// closed; one that is too old to connect always.
  AppUpdate? get appUpdate {
    final p = active;
    if (p == null) return null;
    if (_tooOld) {
      return AppUpdate(
        current: version,
        wanted: p.appMin!,
        tooOld: true,
        url: p.appUrl,
        until: _mayUpdate ? _updateUntil : null,
        mayConnect: _mayAllow,
        direct: p.appDirect,
      );
    }
    if (!olderThan(version, p.appLatest) || p.appUrl == null || _updateSeen == p.appLatest) return null;
    return AppUpdate(current: version, wanted: p.appLatest!, tooOld: false, url: p.appUrl, direct: p.appDirect);
  }

  Future<void> closeUpdate() async {
    _updateSeen = active?.appLatest;
    notifyListeners();
    final v = _updateSeen;
    if (v != null) await (await SharedPreferences.getInstance()).setString(_kUpdateSeen, v);
  }

  /// How far the download of the update is, 0 to 1; null: none going on.
  double? updateProgress;

  /// Where downloaded updates go; tests set another.
  Future<Directory> Function() updateDir = () async => Directory('${(await getTemporaryDirectory()).path}/update');

  /// Has the system install it; tests set another.
  Future<void> Function(String path) installApp = ChannelCore.install;

  /// Android: downloads the update through the host (no need to reach
  /// GitHub) and has the system install it.
  Future<void> downloadUpdate() async {
    final p = active, want = p?.appLatest;
    if (p == null || want == null || updateProgress != null) return;
    updateProgress = 0;
    message = null;
    notifyListeners();
    try {
      final dir = await updateDir();
      final apk = File('${dir.path}/VPN-HUB-$want.apk');
      await dir.create(recursive: true);
      // Older ones are of no use any more.
      await for (final f in dir.list()) {
        if (!f.path.startsWith(apk.path)) await f.delete(recursive: true);
      }
      // Asked again soon: the same file; later a fresh one, in case the
      // system would not take it.
      final fresh = await apk.exists() && DateTime.now().difference(await apk.lastModified()) < const Duration(minutes: 30);
      if (!fresh) {
        await _hub(p).downloadApp(want, apk, (done) {
          if ((done * 100).floor() == (updateProgress! * 100).floor()) return;
          updateProgress = done;
          notifyListeners();
        });
      }
      await installApp(apk.path);
    } catch (e) {
      message = e is PlatformException ? tr('下載失敗：{}', [e.message ?? e.code]) : '$e';
    } finally {
      updateProgress = null;
      notifyListeners();
    }
  }

  /// Once updated, the file is of no use any more.
  Future<void> _dropUpdate() async {
    if (!Platform.isAndroid || olderThan(version, active?.appLatest)) return;
    try {
      final dir = await updateDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Connects for half an hour although this version is too old: where the
  /// download is blocked, the VPN is the only way to the update.
  Future<void> connectToUpdate() async {
    if (_mayAllow) await _allowUpdate();
    await connect(user: true);
  }

  Future<void> _allowUpdate() async {
    _updateUntil = DateTime.now().add(const Duration(minutes: 30));
    notifyListeners();
    await (await SharedPreferences.getInstance()).setInt(_kUpdateUntil, _updateUntil!.millisecondsSinceEpoch);
  }

  /// Connected with a version that is too old: leaves half an hour for the
  /// update, then disconnects.
  Future<void> _checkVersion() async {
    _updateTimer?.cancel();
    if (!connected) return;
    if (!_tooOld) {
      if (_updateUntil != null) {
        _updateUntil = null;
        await (await SharedPreferences.getInstance()).remove(_kUpdateUntil);
      }
      return;
    }
    if (_mayAllow) {
      await _allowUpdate();
      _log(tr('App 版本太舊，{} 會斷開，請更新', [_hm(_updateUntil!)]), warn: true);
    }
    if (!_mayUpdate) {
      _log(tr('App 版本太舊，已斷開'), warn: true);
      await disconnect();
      return;
    }
    _updateTimer = Timer(_updateUntil!.difference(DateTime.now()) + const Duration(seconds: 1), () => unawaited(_checkVersion()));
  }

  /// iPhone: tells what the tunnel noted when it last ended on its own.
  Future<void> _noteDeaths() async {
    final text = await ChannelCore.deaths();
    if (text == null) return;
    for (final line in deathNotes(text)) {
      _log(line, warn: true);
    }
    notifyListeners();
  }

  /// [json]: see TunnelDiary in PacketTunnelProvider.swift.
  @visibleForTesting
  static List<String> deathNotes(String json) {
    try {
      return [
        for (final d in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
          () {
            final at = DateTime.fromMillisecondsSinceEpoch((d['at'] as num).toInt());
            final head = tr('VPN 在 {} 左右意外停止，已自動重新連接', ['${at.month}/${at.day} ${_hm(at)}']);
            final crash = d['crash'] as String? ?? '';
            final why = crash.isNotEmpty
                ? tr('核心錯誤：{}', [crash])
                : (d['reason'] as num).toInt() == 17
                ? tr('iPhone 系統停止了 VPN')
                : tr('原因不明');
            return tr('{}。{}；運行了 {} 分鐘，記憶體 {} MB（最高 {} MB）。', [head, why, d['minutes'], d['mem'], d['peak']]);
          }(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Countries whose networks look for VPN protocols and block them.
  static const _restrictedCountries = {'CN', 'IR', 'RU', 'BY', 'TM', 'KP', 'MM'};

  bool get _inRestrictedCountry => _restrictedCountries.contains(me?.country?.toUpperCase());
  bool get _noUdp => connected && diagnosis?.condition == NetCondition.udpRestricted;

  /// This network interferes with VPNs: by where it is, or it was seen to
  /// block UDP.
  bool get restricted => _inRestrictedCountry || _noUdp;

  /// The protocols made for such networks; others are easy to recognise.
  static const _disguised = {'vless-reality', 'hysteria2', 'shadowsocks'};

  /// [n] may not work on this network. It can still be picked.
  bool unfit(NodeInfo n) => (_inRestrictedCountry && !_disguised.contains(n.proto)) || (_noUdp && n.isUdp);

  /// [nodes] for a list: on a restricted network, those that may not work
  /// come last.
  List<NodeInfo> listed(List<NodeInfo> nodes) => [...nodes.where((n) => !unfit(n)), ...nodes.where(unfit)];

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
  /// of that protocol, then the rest by preference, the hardest to spot
  /// first. WireGuard and OpenVPN greet the hub as soon as the core has
  /// them, in a way that is easy to recognise: only the one picked by hand
  /// is there at all.
  List<String> _pickOrder(Profile p) {
    final want = _wantedNode(p, _nodeOptions, smart: true);
    final proto = want == null ? null : p.nodeByTag(want)?.proto;
    int rank(String t) {
      final pr = p.nodeByTag(t)?.proto;
      if (t == want) return -2;
      if (proto != null && pr == proto) return -1;
      return protoBias(pr, settings.preference);
    }

    bool tunnel(String t) => p.nodeByTag(t)?.isTunnel ?? false;
    final all = [
      for (final t in _nodeOptions)
        if (t != 'auto' && t != 'direct') t,
    ];
    final quiet = all.where((t) => !tunnel(t) || (t == want && settings.selection == SelectionMode.manual)).toList();
    final lines = quiet.isEmpty ? all.take(1).toList() : quiet;
    final at = {for (final (i, t) in lines.indexed) t: i};
    return lines..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : at[a]! - at[b]!);
  }

  /// Puts the lines into the profile the quiet way: `line` holds them, the
  /// one to run on first, and `proxy` is the core's own "keep" outbound
  /// (clients/mobile-core/keep), which carries the traffic over that line
  /// and moves to the next one when it stops answering, also while the app
  /// is suspended. The hub's own groups test every protocol twice a minute,
  /// which gives the hub away on a network that watches for it.
  @visibleForTesting
  String withNode(String cfg, Profile p) {
    try {
      final j = jsonDecode(cfg) as Map<String, dynamic>;
      final outs = j['outbounds'] as List;
      Map<String, dynamic>? find(String tag, String type) =>
          outs.whereType<Map<String, dynamic>>().where((o) => o['tag'] == tag && o['type'] == type).firstOrNull;
      final sel = find('proxy', 'selector');
      if (sel == null) return cfg;
      _nodeOptions = [for (final o in (sel['outbounds'] as List? ?? const [])) '$o'];
      final lines = _pickOrder(p);
      if (lines.isEmpty) return cfg;
      final auto = find('auto', 'urltest');

      void keep(String tag, String over, List<String> tags, Object? url) {
        outs
          ..removeWhere((o) => o is Map && o['tag'] == tag)
          ..insertAll(0, [
            {'type': 'keep', 'tag': tag, 'outbound': over, 'default': tags.first, 'url': url ?? ClashApi.testUrl},
            {'type': 'selector', 'tag': over, 'outbounds': tags, 'interrupt_exist_connections': false},
          ]);
      }

      keep('proxy', _group, lines, auto?['url']);
      outs.removeWhere((o) => o is Map && o['tag'] == 'auto');
      final hop = find('hop', 'urltest');
      if (hop != null) {
        // The same order as the plain lines.
        final tags = [for (final t in hop['outbounds'] as List) '$t'];
        int at(String t) {
          final i = lines.indexWhere((l) => t == '$_hopPrefix$l');
          return i < 0 ? lines.length : i;
        }

        final was = {for (final (i, t) in tags.indexed) t: i};
        tags.sort((a, b) => at(a) != at(b) ? at(a) - at(b) : was[a]! - was[b]!);
        if (tags.isNotEmpty) keep('hop', _hopGroup, tags, hop['url']);
      }

      final ends = (j['endpoints'] as List?)?.where((e) => e is! Map || !_nodeOptions.contains(e['tag']) || lines.contains(e['tag'])).toList();
      if (ends != null) {
        j['endpoints'] = ends;
        for (final e in ends.whereType<Map>()) {
          if (e['type'] != 'wireguard') continue;
          for (final peer in ((e['peers'] as List?) ?? const []).whereType<Map>()) {
            peer['persistent_keepalive_interval'] ??= 25;
          }
        }
      }
      // The rule lists are fetched while the core starts, when a WireGuard
      // or OpenVPN line is not up yet; going through it, the start failed.
      final plain = lines.where((t) => !(p.nodeByTag(t)?.isTunnel ?? false)).firstOrNull;
      for (final c in ((j['http_clients'] as List?) ?? const []).whereType<Map>()) {
        if (c['detour'] == 'proxy' || c['detour'] == 'auto') c['detour'] = plain == null || plain == lines.first ? 'proxy' : plain;
      }
      return const JsonEncoder.withIndent('  ').convert(j);
    } catch (_) {
      return cfg;
    }
  }

  /// The selector [withNode] adds: the lines the core has.
  static const _group = 'line';

  /// The same for Multi Hop: each line's twin that goes on to the exit.
  static const _hopGroup = 'hop-line';
  static const _hopPrefix = '\u591a\u8df3 '; // HopTag in gen/client.go

  /// The line the core is on. With everything hopping that is the one its
  /// twin is on (WireGuard and OpenVPN have none).
  Future<String?> _line() async {
    final t = await clash.now(_group);
    if (!hopping || settings.hopMode == HopMode.only || (active?.nodeByTag(t ?? '')?.isTunnel ?? false)) return t;
    try {
      final h = await clash.now(_hopGroup);
      return h != null && h.startsWith(_hopPrefix) ? h.substring(_hopPrefix.length) : t;
    } catch (_) {
      return t;
    }
  }

  /// The lines the core has, from the running profile.
  Set<String> get _running {
    try {
      final j = jsonDecode(_runningConfig ?? '') as Map<String, dynamic>;
      final g = (j['outbounds'] as List).whereType<Map>().firstWhere((o) => o['tag'] == _group);
      return {for (final t in g['outbounds'] as List) '$t'};
    } catch (_) {
      return const {};
    }
  }

  /// The line smart selection goes for until one turns out to be better.
  /// It is tried again after a connection or a change of network that
  /// started on another one.
  String? _firstChoice(Profile p) {
    if (settings.selection != SelectionMode.smart) return null;
    int bias(String t) => protoBias(p.nodeByTag(t)?.proto, settings.preference);
    return _running.fold<String?>(null, (a, b) => a == null || bias(b) < bias(a) ? b : a);
  }

  /// Moves the core to [tag]. [cut]: also ends the connections still on
  /// the line before, when that one is dead.
  Future<bool> _steer(String tag, {bool cut = false}) async {
    if (await _line() == tag) return true;
    try {
      await clash.select(_group, tag);
    } catch (_) {
      return false; // not in the running profile
    }
    if (hopping) {
      try {
        await clash.select(_hopGroup, '$_hopPrefix$tag');
      } catch (_) {}
    }
    if (cut) await clash.closeConnections();
    return true;
  }

  String _lineLabel(Profile p, String? tag) {
    final n = tag == null ? null : p.nodeByTag(tag);
    return n == null ? (tag ?? tr('其他線路')) : '${NodeInfo.protoLabel(n.proto)} ${n.portLabel}';
  }

  /// Once the core is up: makes sure it is on the wanted line, retrying
  /// while the core's controller starts. Nothing is tested here.
  Future<void> _applyNode() async {
    final p = active;
    if (p == null) return;
    final want = settings.selection == SelectionMode.manual ? _wantedNode(p, _nodeOptions) : null;
    final since = DateTime.now();
    for (var i = 0; i < 12 && DateTime.now().difference(since) < const Duration(seconds: 12); i++) {
      if (!connected) return;
      try {
        if (await _line() != null && (want == null || await _steer(want, cut: true))) {
          selectedNode = await _line();
          _home = want ?? _firstChoice(p) ?? selectedNode;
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
    _log(tr('未能切換到所選線路，請再揀一次'), warn: true);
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
      if (_tooOld && !_mayUpdate) return; // [appUpdate] says it
      _runningConfig = cfg;
      delays.clear();
      diagnosis = null; // the last connection's; this one is not tested yet
      _exitDown = false;
      _home = _lastFull = null;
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

  RouterClient routerClient(PairedRouter r) => RouterClient(r, onChanged: () => unawaited(_saveRouters()));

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
  /// reconnects on it so nothing stays on the old line.
  Future<void> selectNode(String tag) async {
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

  /// The list of lines is on the screen: tests them, unless that was done
  /// a moment ago.
  Future<void> linesShown() async {
    final t = _lastFull;
    if (t != null && DateTime.now().difference(t) < const Duration(minutes: 5)) return;
    await evaluate();
  }

  // ---- anti-blocking loop ----

  void _startLoops() {
    _stopLoops();
    _lookAgain();
    _netTimer = Timer.periodic(const Duration(seconds: 10), (_) => _watchNetwork());
    _refreshTimer = Timer.periodic(const Duration(minutes: 10), (_) => _maybeRefresh());
    unawaited(_watchNetwork());
  }

  /// Looks at the line in use once in a while, at no fixed pace; [soon]
  /// when something is to be confirmed. The core finds a dead line by
  /// itself: this is for the number on the screen and for reports.
  void _lookAgain({bool soon = false}) {
    _evalTimer?.cancel();
    final s = soon ? 45 + _random.nextInt(45) : 240 + _random.nextInt(300);
    _evalTimer = Timer(Duration(seconds: s), () => evaluate(full: false));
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
      await _checkVersion();
      if (!connected) return;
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
        if (o is! Map) continue;
        if (o['type'] == 'keep') o.remove('default');
        if (o['tag'] == _group || o['tag'] == _hopGroup) o['outbounds'] = [...o['outbounds'] as List]..sort();
      }
      return jsonEncode(j);
    }

    try {
      return plain(a) == plain(b);
    } catch (_) {
      return false;
    }
  }

  /// Shows it when the core has moved to another line by itself, and finds
  /// out what happened to the one before.
  Future<void> _watchLine() async {
    final p = active;
    if (p == null || !connected || _evaluating || _home == null) return;
    try {
      final now = await _line();
      if (now == null || now == selectedNode || _evaluating || !connected) return;
      _log(tr('{} 連不上，暫時使用 {}', [_lineLabel(p, selectedNode), _lineLabel(p, now)]), warn: true);
      selectedNode = now;
      notifyListeners();
      await evaluate(brisk: false);
    } catch (_) {}
  }

  /// Re-evaluates soon after the device changes network (Wi-Fi <-> 4G,
  /// new hotspot...), since the best protocol depends on the network.
  Future<void> _watchNetwork() async {
    unawaited(_watchLine());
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
    final p = active;
    if (p != null) _home = _firstChoice(p) ?? _home;
    _log(tr('網絡已變更（{}），重新評估線路', [_netLabel(type)]));
    notifyListeners();
    _netDebounce?.cancel();
    _netDebounce = Timer(const Duration(seconds: 3), () {
      unawaited(locateMe(force: true)); // perhaps in another country now
      unawaited(evaluate(full: _eager, brisk: false));
    });
  }

  static String _netLabel(String t) => {'wifi': 'Wi-Fi', 'cellular': tr('流動數據'), 'ethernet': tr('有線網絡')}[t] ?? tr('其他網絡');

  /// Whether the device itself can reach the internet (mainland sites).
  ///
  /// Done with a plain HTTP request rather than the core's delay test:
  /// sing-box replaces `http://` test URLs with its default
  /// (www.gstatic.com), which is blocked in mainland China, so a delay
  /// test through `direct` would always report "offline" there.
  @visibleForTesting
  Future<bool> probeLocal() async {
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

  /// Up to three tests of a line; two that fail are enough.
  Future<NodeProbe> _probeNode(NodeInfo n) async {
    final samples = <int?>[];
    for (var i = 0; i < 3 && connected; i++) {
      samples.add(await clash.delay(n.tag, url: probeUrl, timeoutMs: 5000));
      if (i == 1 && samples.every((e) => e == null)) break;
    }
    return NodeProbe(n, samples);
  }

  /// The lowest delay is only known by testing every line, so that is done
  /// on connecting and on a new network when the user asked for it.
  bool get _eager => settings.selection == SelectionMode.auto || (settings.selection == SelectionMode.smart && settings.preference == Preference.speed);

  /// Whether the line in use answers, and the one chosen when the core had
  /// to leave it. False: every line has to be looked at.
  Future<bool> _glance(Profile p) async {
    final now = await _line();
    if (now == null) return false;
    var ms = await clash.delay(now, url: probeUrl, timeoutMs: 5000);
    ms ??= await clash.delay(now, url: probeUrl, timeoutMs: 5000);
    if (ms == null) return false;
    delays[now] = ms;
    // Blocked ports are reported when seen twice.
    if (_findingRounds.values.any((r) => r == 1)) return false;
    selectedNode = now;
    final home = _home;
    if (home != null && home != now) {
      final back = await clash.delay(home, url: probeUrl, timeoutMs: 5000);
      delays[home] = back;
      if (back != null && await _steer(home)) {
        selectedNode = home;
        _log(tr('{} 已恢復，轉回所選線路', [_lineLabel(p, home)]));
      }
    }
    final d = diagnosis;
    if (d == null || (d.condition != NetCondition.normal && d.condition != NetCondition.udpRestricted)) {
      diagnosis = Diagnosis(condition: NetCondition.normal, findings: const [], scores: const {}, best: selectedNode);
    }
    lastEvaluated = DateTime.now();
    return true;
  }

  /// Looks at the lines. Not [full]: only the one in use, and no other as
  /// long as it answers. Full (the user asked, or the line in use is
  /// dead): one line after another, then
  ///  * picks the best node for the current network (smart mode),
  ///  * reports ports / protocols that look blocked (after two rounds),
  ///  * remembers a probable server IP block and reports it once the hub
  ///    is reachable again.
  ///
  /// [brisk]: three lines at a time, for someone who waits for it.
  Future<void> evaluate({bool full = true, bool? brisk}) async {
    final p = active;
    if (p == null || !connected || _evaluating || p.nodes.isEmpty) return;
    _evaluating = true;
    notifyListeners();
    try {
      if (!full && await _glance(p)) {
        await _checkExit(p, offline: false);
        await _flushServerReport(p);
        return;
      }
      final localOk = await probeLocal();
      final running = _running;
      String? current;
      try {
        current = await _line();
      } catch (_) {}
      // A tunnel only counts when it was picked by hand.
      final all = p.nodes.where((n) => running.contains(n.tag)).toList();
      final plain = all.where((n) => !n.isTunnel || settings.selection == SelectionMode.manual).toList();
      final nodes = (plain.isEmpty ? all : plain)..sort((a, b) => (a.tag == current ? 0 : 1) - (b.tag == current ? 0 : 1));
      final probes = <NodeProbe>[];
      final todo = localOk ? nodes : nodes.take(1).toList();
      final atOnce = brisk ?? full ? 3 : 1;
      for (var i = 0; i < todo.length; i += atOnce) {
        if (i > 0) await Future<void>.delayed(Duration(milliseconds: 200 + _random.nextInt(600)));
        if (!connected) return;
        await Future.wait([
          for (final n in todo.skip(i).take(atOnce))
            _probeNode(n).then((pr) {
              probes.add(pr);
              delays[n.tag] = pr.median;
              notifyListeners();
            }),
        ]);
      }
      if (!connected || probes.isEmpty) return;
      _lastFull = DateTime.now();
      try {
        current = await _line();
      } catch (_) {}
      final d = diagnose(probes: probes, localOk: localOk, current: current, preference: settings.preference);
      final previous = diagnosis?.condition;
      diagnosis = d;
      lastEvaluated = DateTime.now();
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
      if (d.condition == NetCondition.normal || d.condition == NetCondition.udpRestricted) {
        bool works(String? t) => probes.any((e) => e.node.tag == t && e.reachable);
        final want = settings.selection == SelectionMode.manual ? _wantedNode(p, _nodeOptions) : null;
        final String? to;
        switch (settings.selection) {
          case SelectionMode.smart:
            to = d.best;
          case SelectionMode.auto:
            to = lowestDelay(probes, current);
          case SelectionMode.manual:
            // Another line only while the one picked does not answer.
            to = want == null || works(want) ? want : (works(current) ? current : d.best);
        }
        if (to != null && to != current && await _steer(to, cut: !works(current))) {
          selectedNode = to;
          if (want == null) {
            _log(tr('智能選擇：{}', [_lineLabel(p, to)]));
          } else if (to == want) {
            _log(tr('{} 已恢復，轉回所選線路', [_lineLabel(p, want)]));
          } else {
            _log(tr('{} 連不上，暫時使用 {}', [_lineLabel(p, want), _lineLabel(p, to)]), warn: true);
          }
        }
        _home = want ?? to ?? current;
      }

      await _checkExit(p, offline: d.condition == NetCondition.offline);
      await _handleFindings(p, d);
      if (d.condition == NetCondition.normal || d.condition == NetCondition.udpRestricted) {
        await _flushServerReport(p);
      }
    } catch (e) {
      debugPrint('evaluate failed: $e');
    } finally {
      _evaluating = false;
      if (connected) _lookAgain(soon: _findingRounds.values.any((r) => r == 1));
      notifyListeners();
    }
  }

  /// The lines only show that the hub answers; with Multi Hop the traffic
  /// also needs the exit.
  Future<void> _checkExit(Profile p, {required bool offline}) async {
    final ok = !hopping || offline || await clash.delay('hop') != null;
    if (!ok && !_exitDown) _log(tr('多跳出口 {} 連不上，請換另一個國家或取消多跳', [hopExitLabel(p.hopExit)]), warn: true);
    if (ok && _exitDown) _log(tr('多跳出口已恢復'));
    _exitDown = !ok;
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
    _updateTimer?.cancel();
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
