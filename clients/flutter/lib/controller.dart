import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/clash_api.dart';
import 'core/vpn_core.dart';
import 'hub_client.dart';
import 'models.dart';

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
  Timer? _healthTimer;
  Timer? _refreshTimer;
  DateTime? _lastReport;
  StreamSubscription<CoreStatus>? _statusSub;

  CoreStatus get status => core.status;
  bool get connected => status == CoreStatus.connected;
  Profile? get active => profiles.where((p) => p.id == activeId).firstOrNull;
  ClashApi get clash => ClashApi(_apiSecret);

  static const _kProfiles = 'profiles';
  static const _kSettings = 'settings';
  static const _kActive = 'active';
  static const _kSecret = 'api_secret';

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
    activeId = p.getString(_kActive) ?? profiles.firstOrNull?.id;
    _apiSecret = p.getString(_kSecret) ?? _randomSecret();
    await p.setString(_kSecret, _apiSecret);
    _statusSub = core.statusStream.listen((st) {
      if (st == CoreStatus.connected) {
        _startLoops();
        unawaited(refreshDelays());
      } else if (st != CoreStatus.connecting) {
        _stopLoops();
      }
      if (st == CoreStatus.error) message = core.lastError;
      notifyListeners();
    });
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

  Future<void> saveSettings() async {
    await _save();
    notifyListeners();
    if (connected) await reconnect();
  }

  HubClient _hub(Profile p) => HubClient(p, proxyPort: connected ? settings.mixedPort : null);

  // ---- profiles ----

  Future<Profile> importLink(String link) async {
    final p = Profile.fromLink(link);
    if (p == null) throw const HubException('無法識別的鏈接，請使用面板上的 VPN-HUB 導入鏈接或訂閱鏈接');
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
    return cfg;
  }

  Future<void> connect() async {
    final p = active;
    if (p == null) {
      message = '請先導入訂閱';
      notifyListeners();
      return;
    }
    await _guard(() async {
      final cfg = await _fetchConfig(p);
      _runningConfig = cfg;
      delays.clear();
      await core.start(cfg);
    });
  }

  Future<void> disconnect() async {
    await _guard(() async {
      await core.stop();
      _runningConfig = null;
    });
  }

  Future<void> reconnect() async {
    await disconnect();
    await connect();
  }

  Future<void> toggle() => connected || status == CoreStatus.connecting ? disconnect() : connect();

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

  Future<void> selectNode(String tag) async {
    try {
      await clash.select('proxy', tag);
      selectedNode = tag;
      notifyListeners();
    } catch (e) {
      message = '切換節點失敗：$e';
      notifyListeners();
    }
  }

  Future<void> refreshDelays() async {
    final p = active;
    if (p == null || !connected) return;
    try {
      selectedNode = await clash.now('proxy');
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
    _healthTimer = Timer.periodic(const Duration(minutes: 5), (_) => _healthCheck());
    _refreshTimer = Timer.periodic(const Duration(minutes: 10), (_) => _maybeRefresh());
  }

  void _stopLoops() {
    _healthTimer?.cancel();
    _refreshTimer?.cancel();
    _healthTimer = _refreshTimer = null;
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
      if (cfg != _runningConfig) {
        debugPrint('profile changed (ports rotated), reloading core');
        _runningConfig = cfg;
        await core.start(cfg);
      }
    } catch (e) {
      debugPrint('refresh failed: $e');
    }
  }

  /// Probes every node. Nodes that fail while others work are reported to
  /// the hub (their port is probably blocked) which rotates them; if every
  /// node fails the subscription is re-fetched.
  Future<void> _healthCheck() async {
    final p = active;
    if (p == null || !connected) return;
    await refreshDelays();
    final failed = p.nodes.where((n) => delays[n.tag] == null).toList();
    final ok = p.nodes.length - failed.length;
    if (ok == 0) {
      await _maybeRefresh(force: true);
      return;
    }
    if (!settings.autoReport || failed.isEmpty) return;
    if (_lastReport != null && DateTime.now().difference(_lastReport!) < const Duration(minutes: 10)) return;
    _lastReport = DateTime.now();
    var rotated = false;
    for (final n in failed) {
      // Re-test once before blaming the port.
      if (await clash.delay(n.tag, timeoutMs: 8000) != null) continue;
      try {
        rotated |= await _hub(p).reportBlocked(n);
      } catch (e) {
        debugPrint('report failed: $e');
      }
    }
    if (rotated) await _maybeRefresh(force: true);
  }

  @override
  void dispose() {
    _stopLoops();
    _statusSub?.cancel();
    super.dispose();
  }
}
