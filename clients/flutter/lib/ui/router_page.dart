import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controller.dart';
import '../geo.dart';
import '../models.dart';
import '../router_client.dart';
import 'router_map.dart';
import 'router_mode.dart';
import 'router_more.dart';
import 'router_net.dart';
import 'router_rules.dart';
import 'router_setup.dart';
import 'router_vpn.dart';
import 'router_wifi.dart';
import 'scan_page.dart';
import 'plat.dart';
import 'hop_page.dart';
import 'settings_kit.dart';
import 'theme.dart';
import '../i18n.dart';

/// Pairs this device with a router once: by the router's admin password
/// or by scanning the QR code from LuCI (Services > VPN-HUB client).
/// A router in its first-time setup needs neither.
Future<PairedRouter?> showPairDialog(BuildContext context, AppController c, RouterInfo r) async {
  if (r.setup) {
    try {
      return await c.pairRouter(r.host, claim: true);
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return null;
    }
  }
  return showDialog<PairedRouter>(
    context: context,
    builder: (_) => _PairDialog(controller: c, router: r),
  );
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.controller, required this.router});
  final AppController controller;
  final RouterInfo router;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _run(Future<PairedRouter> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await f();
      if (mounted) Navigator.of(context).pop(r);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => ScanPage(title: tr('掃描路由器配對二維碼'))));
    if (text == null) return;
    await _run(() => widget.controller.pairRouterLink(text));
  }

  @override
  Widget build(BuildContext context) {
    final mobile = Plat.mobile;
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(tr('配對「{}」', [widget.router.name])),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('只需配對一次。之後可以在 App 查看線路、切換節點和修改路由器設定。'), style: t.bodyMedium?.copyWith(color: Hue.muted, height: 1.5)),
            const SizedBox(height: 16),
            TextField(
              controller: _pw,
              obscureText: true,
              enabled: !_busy,
              autofocus: !mobile,
              decoration: InputDecoration(labelText: tr('路由器管理密碼'), helperText: tr('登入 LuCI 用的 root 密碼')),
              onSubmitted: (_) => _run(() => widget.controller.pairRouter(widget.router.host, password: _pw.text)),
            ),
            if (mobile) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner), label: Text(tr('改為掃描二維碼'))),
              const SizedBox(height: 6),
              Text(tr('二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。'), style: t.bodySmall),
            ],
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: t.bodyMedium?.copyWith(color: Hue.coral))],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: Text(tr('取消'))),
        FilledButton(
          onPressed: _busy ? null : () => _run(() => widget.controller.pairRouter(widget.router.host, password: _pw.text)),
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('配對')),
        ),
      ],
    );
  }
}

/// Where a paired router's row leads: its page, or its first-time setup.
Widget routerPage(AppController c, PairedRouter r) =>
    c.lanRouter?.id == r.id && c.lanRouter!.setup ? RouterSetupPage(controller: c, router: r) : RouterPage(controller: c, router: r);

/// A paired router: 總覽 (how it is), 一般 (what people change) and 進階.
class RouterPage extends StatefulWidget {
  const RouterPage({super.key, required this.controller, required this.router, this.tab = 0, this.spot = MapSpot.router});
  final AppController controller;
  final PairedRouter router;
  final int tab;

  /// What the overview shows first.
  final MapSpot spot;

  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  late final RouterClient _api = widget.controller.routerClient(widget.router);
  late int _tab = widget.tab;
  late MapSpot _spot = widget.spot;
  Json? _s, _sys, _mode;
  String? _error;

  /// The router's VPN-HUB is from before this page (no `system`).
  bool _old = false;
  List<LanDevice> _devices = const [];
  DomainRules _rules = const DomainRules();
  DeviceMode? _defaultMode;

  /// This device's own LAN addresses, to mark it in the list.
  Set<String> _myIps = const {};
  bool _working = false;
  Timer? _poll;

  /// The hub (Multi Hop) and GitHub (versions) can be slow: once, not in
  /// every poll.
  Json? _hop, _up;
  String? _hopError, _upError;
  bool _inSetup = false;

  @override
  void initState() {
    super.initState();
    _load();
    NetworkInterface.list(type: InternetAddressType.IPv4).then((l) {
      final ips = {for (final i in l) ...i.addresses.map((a) => a.address)};
      if (mounted) setState(() => _myIps = ips);
    }, onError: (_) {});
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      _load();
      if (_up?['state'] == 'installing') _loadUpgrade(offline: true);
    });
    _loadHop();
    // The names of the countries.
    World.load().then((_) => mounted ? setState(() {}) : null, onError: (_) {});
    _loadUpgrade();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await _api.status();
      final lan = await _api.lan().then<(List<LanDevice>, DomainRules, DeviceMode?)?>((v) => v, onError: (_) => null);
      Json? sys;
      try {
        if (!_old) sys = await _api.get('system');
      } on RouterException catch (e) {
        if (e.status == 404) _old = true;
      }
      final mode = RouterClient.isServer(s) ? await _api.get('mode').then<Json?>((v) => v, onError: (_) => _mode) : null;
      if (!mounted) return;
      setState(() {
        _s = s;
        _mode = mode;
        _sys = sys ?? _sys;
        _error = null;
        if (lan != null) {
          _devices = lan.$1;
          _rules = lan.$2;
          _defaultMode = lan.$3;
        }
      });
      unawaited(_setup());
    } catch (e) {
      if (mounted) setState(() => _error = e is RouterException ? e.message : tr('連不上路由器（{}）。請確認已連上它的 Wi-Fi。', [widget.router.host]));
    }
  }

  /// The router is in its first-time setup: go through it.
  Future<void> _setup() async {
    if (_inSetup || widget.controller.lanRouter?.id != widget.router.id || widget.controller.lanRouter?.setup != true) return;
    _inSetup = true;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RouterSetupPage(controller: widget.controller, router: widget.router),
      ),
    );
  }

  Future<void> _loadHop() async {
    try {
      final j = await _api.hop();
      if (mounted) {
        setState(() {
          _hop = j;
          _hopError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _hopError = '$e');
    }
  }

  Future<void> _loadUpgrade({bool offline = false}) async {
    try {
      final j = offline ? await _api.upgradeState() : await _api.upgradeStatus();
      if (!mounted) return;
      setState(() {
        if (offline && _up != null) {
          // Keep the latest release found before; done when it is installed.
          final latest = _up!['latest'] as String?;
          j['latest'] = latest;
          j['available'] = latest != null && latest.isNotEmpty && j['current'] != latest;
          if (j['state'] != 'installing') _old = false;
        }
        _up = j;
        _upError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _upError = e is RouterException && e.status == 404 ? 'old' : '$e');
    }
  }

  static HopExit? _exitOf(Json? j) => j?['exit'] is Map ? HopExit.fromJson((j!['exit'] as Map).cast<String, dynamic>()) : null;

  Future<void> _pickExit() async {
    final changed = await pickExit(
      context,
      load: () async {
        final j = await _api.hop();
        if (mounted) setState(() => _hop = j);
        return [for (final e in jsonList(j['exits'])) HopExit.fromJson(e)];
      },
      current: _exitOf(_hop)?.id,
      save: (id) async {
        final j = await _api.setHop(id);
        if (mounted) setState(() => _hop = j);
        return _exitOf(j);
      },
    );
    if (changed) {
      await Future<void>.delayed(const Duration(seconds: 3));
      await _load();
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _do(Future<void> Function() f, String done) async {
    setState(() => _working = true);
    try {
      await f();
      if (mounted) _say(done);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await _load();
    } catch (e) {
      if (mounted) _say('$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _set(String key, Object value, String done) => _do(() => _api.settings({key: value}), done);

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await _load();
  }

  Future<void> _upgrade() async {
    final latest = _up?['latest'];
    if (!await confirm(context, tr('更新路由器到 {}？', [latest]), tr('設定和配對會保留，網絡會中斷約一分鐘。'), tr('更新'))) return;
    await _do(() async {
      final j = await _api.upgrade();
      if (mounted) setState(() => _up = {...?_up, ...j});
    }, tr('路由器正在更新'));
  }

  Future<void> _editDevice(LanDevice d) async {
    final r = await showDeviceSheet(
      context,
      d,
      bypassCn: _s?['bypass_cn'] != false,
      abroad: RouterClient.abroad(_s),
      vpn: RouterClient.hasVpn(_s),
      mine: _myIps.contains(d.ip),
      multiHop: _rules.multiHop,
      net: !_old && _sys != null,
    );
    if (r == null) return;
    final renamed = r.name != (d.name.isNotEmpty ? d.name : d.hostname);
    final moved = r.mode != d.mode;
    if (!moved && !renamed && r.net == null) return;
    final who = r.name.isNotEmpty ? r.name : d.label;
    await _do(() async {
      if (moved || renamed) await _api.setDevice(d.mac, r.mode, name: renamed ? r.name : null);
      if (r.net != null) await _api.post('device_net', {'mac': d.mac, 'tz_offset': DateTime.now().timeZoneOffset.inMinutes, ...r.net!});
    }, moved ? tr('「{}」改為{}', [who, r.mode.label]) : tr('已更改「{}」', [who]));
  }

  Future<void> _saveRules(DomainRules r, String done) => _do(() async {
    final saved = await _api.setDomains(r);
    if (mounted) setState(() => _rules = saved);
  }, done);

  Future<void> _addDomain() async {
    final r = await showAddDomainDialog(context, multiHop: _rules.multiHop);
    if (r == null) return;
    final (d, to) = r;
    final rest = _rules.without(d);
    await _saveRules(
      DomainRules(
        proxy: [...rest.proxy, if (to == DomainTarget.proxy) d],
        direct: [...rest.direct, if (to == DomainTarget.direct) d],
        hop: [...rest.hop, if (to == DomainTarget.hop) d],
        multiHop: rest.multiHop,
      ),
      tr('已加入 {}', [d]),
    );
  }

  /// Its own VPN, when that is the one in use.
  Json? get _own => _s?['source'] == 'own' ? (_s?['vpn'] as Map?)?.cast<String, dynamic>() : null;

  Future<void> _addVpn() => _open(AddVpnPage(controller: widget.controller, api: _api));
  Future<void> _vpns() => _open(RouterVpnPage(controller: widget.controller, api: _api, status: _s!));

  Future<void> _place() async {
    final v = _own!;
    await pickVpnPlace(
      context,
      _api,
      v['id'] as String,
      current: (v['place'] as Map?)?['id'] as String?,
      trying: () {
        setState(() => _working = true);
        _say(tr('路由器正在連接並測試，最多約一分鐘。'));
      },
    );
    if (!mounted) return;
    setState(() => _working = false);
    await _load();
  }

  Future<void> _reboot() async {
    if (!await confirm(context, tr('重新啟動路由器？'), tr('網絡會中斷約一分鐘。'), tr('重新啟動'))) return;
    await _do(() => _api.post('reboot'), tr('路由器正在重新啟動'));
  }

  Future<void> _forget() async {
    if (!await confirm(context, tr('取消配對？'), tr('這部裝置將不能再控制路由器，需要重新配對。'), tr('取消配對'), danger: true)) return;
    await widget.controller.forgetRouter(widget.router);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.router.name),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text(tr('總覽'))),
                ButtonSegment(value: 1, label: Text(tr('一般'))),
                ButtonSegment(value: 2, label: Text(tr('進階'))),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        color: Hue.accent,
        onRefresh: _load,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.paddingOf(context).bottom + 32),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                    child: Text(_error!, style: TextStyle(color: Hue.coral)),
                  ),
                if (s == null && _error == null)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_old) Group(footer: tr('更新後才可以在 App 設定 Wi-Fi、寬頻、端口等。'), children: [_version()]),
                if (s != null)
                  ...switch (_tab) {
                    0 => _overview(s),
                    1 => _general(s),
                    _ => _advanced(s),
                  },
                if (_tab == 2)
                  Group(
                    children: [
                      if (!_old && s != null)
                        SetRow(
                          tr('重設路由器'),
                          danger: true,
                          onTap: () => _open(ResetPage(controller: widget.controller, router: widget.router)),
                        ),
                      SetRow(tr('取消配對'), danger: true, onTap: _forget),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- 總覽 ----

  (String, Color) _condition(Json s) {
    if (s['enabled'] == false) return (tr('已關閉'), Hue.muted);
    if (s['trying'] == true) return (tr('測試中'), Hue.amber);
    if (s['running'] != true) return (tr('沒有運行'), Hue.coral);
    return switch ((s['state'] as Map?)?['condition']) {
      'normal' => (tr('正常'), Hue.ok),
      'udpRestricted' => (tr('UDP 受限'), Hue.amber),
      'serverUnreachable' => (tr('主機連不到'), Hue.coral),
      'offline' => (tr('沒有網絡'), Hue.coral),
      _ => (tr('運行中'), Hue.ok),
    };
  }

  String _line(Json s) {
    final cur = s['current'] as String? ?? '';
    final n = jsonList((s['state'] as Map?)?['nodes']).where((n) => n['tag'] == cur).firstOrNull;
    if (n == null) return cur.isEmpty ? tr('未連接') : cur;
    final ms = n['delay'] as num? ?? -1;
    return '${NodeInfo.protoLabel(n['proto'] as String? ?? '')}${ms < 0 ? '' : '  $ms ms'}';
  }

  List<Widget> _overview(Json s) {
    final sys = _sys, vpn = RouterClient.hasVpn(s);
    final (text, colour) = _condition(s);
    final w = (sys?['wan'] as Map?)?.cast<String, dynamic>();
    final pending = (sys?['pending'] as Map?)?.cast<String, dynamic>();
    final online = _devices.where((d) => d.online).length;
    return [
      if (pending != null)
        Group(
          children: [
            SetRow(
              tr('新的 Wi-Fi 設定未確認'),
              detail: tr('不確認的話，路由器會自動還原。'),
              onTap: () async {
                await keepChange(context, _api, pending);
                await _load();
              },
            ),
          ],
        ),
      if (sys != null && w != null) ...[
        RouterMap(
          picked: _spot,
          onPick: (v) => setState(() => _spot = v),
          devices: tr('{} 部在線', [online]),
          router: vpn
              ? 'VPN $text'
              : RouterClient.isServer(s)
              ? tr('伺服器')
              : tr('已開機 {}', [spanText(sys['uptime'] as num? ?? 0)]),
          internet: wanText(w),
          online: w['up'] == true,
          trouble: vpn && colour == Hue.coral,
        ),
        ...switch (_spot) {
          MapSpot.devices => _aroundRouter(),
          MapSpot.router => _routerNow(s, sys, vpn),
          MapSpot.internet => _internet(sys, w),
        },
      ] else
        ..._vpnNow(s, vpn),
    ];
  }

  List<Widget> _aroundRouter() {
    final (_, rest) = DeviceOrbit.split(_devices);
    final t = Theme.of(context).textTheme;
    if (_devices.isEmpty) {
      return [
        Group(children: [SetRow(tr('未見到任何裝置'))]),
      ];
    }
    return [
      const SizedBox(height: 18),
      DeviceOrbit(devices: _devices, onTap: _working ? null : _editDevice),
      const OrbitLegend(),
      if (rest.isNotEmpty) Group(title: tr('其他裝置'), children: [for (final d in rest) _device(d, t)]),
    ];
  }

  /// The VPN, or the one way to add one.
  List<Widget> _vpnNow(Json s, bool vpn) {
    if (RouterClient.isServer(s)) return serverNow(_mode);
    if (!vpn) {
      return [
        Group(
          footer: tr('加入之後，全屋裝置就可以經 VPN 上網。'),
          children: [SetRow(tr('加入 VPN'), chevron: true, onTap: _addVpn)],
        ),
      ];
    }
    final (text, colour) = _condition(s);
    final v = _own;
    return [
      Group(
        children: [
          SwitchRow('VPN', value: s['enabled'] != false, onChanged: _working ? null : (v) => _set('enabled', v, v ? tr('已啟用') : tr('已停用'))),
          SetRow(tr('狀態'), value: text, valueColor: colour),
          if (v?['places'] == true)
            SetRow(tr('地點'), value: vpnPlace(v?['place']), onTap: _working ? null : _place)
          else
            SetRow(tr('線路'), value: _line(s), onTap: () => setState(() => _tab = 1)),
          if ((s['hub'] as String? ?? '').isNotEmpty)
            SetRow(v == null ? tr('主機') : 'VPN', value: s['hub'] as String, onTap: _old || _sys == null ? null : _vpns),
        ],
      ),
    ];
  }

  List<Widget> _routerNow(Json s, Json sys, bool vpn) {
    final notice = (sys['notice'] as Map?)?.cast<String, dynamic>();
    return [
      ..._vpnNow(s, vpn),
      Group(
        children: [
          if (sys['wifi'] == true)
            SetRow(
              tr('Wi-Fi 二維碼'),
              value: (sys['ssids'] as List?)?.firstOrNull as String?,
              onTap: () => _open(WifiQrPage(api: _api)),
            ),
          SetRow(
            tr('通知'),
            value: notice?['title'] as String?,
            onTap: () => _open(NoticesPage(api: _api)),
          ),
        ],
      ),
      Group(
        title: tr('路由器'),
        children: [
          if ((sys['model'] as String? ?? '').isNotEmpty) SetRow(tr('型號'), value: sys['model'] as String),
          SetRow(tr('系統'), value: (sys['firmware'] as String? ?? '').split(' ').take(2).join(' ')),
          SetRow(tr('開機時間'), value: spanText(sys['uptime'] as num? ?? 0)),
        ],
      ),
    ];
  }

  List<Widget> _internet(Json sys, Json w) {
    final used = (sys['today'] as List?) ?? const [0, 0];
    return [
      Group(
        title: tr('寬頻'),
        children: [
          SetRow(
            tr('狀態'),
            value: wanText(w),
            valueColor: w['up'] == true ? Hue.ok : Hue.coral,
            onTap: () => _open(WanPage(api: _api)),
          ),
          if (w['up'] == true) SetRow('IP', value: '${w['ip']}${w['public'] == true ? '' : tr('（內網）')}'),
          if (w['up'] == true) SetRow(tr('連接時間'), value: spanText(w['uptime'] as num? ?? 0)),
        ],
      ),
      Group(
        title: tr('今日'),
        children: [
          SetRow(tr('下載'), value: bytesText(used[1] as num)),
          SetRow(tr('上載'), value: bytesText(used[0] as num)),
        ],
      ),
      Group(
        children: [SetRow(tr('診斷網絡'), onTap: () => _open(DiagnosePage(api: _api)))],
      ),
    ];
  }

  // ---- 一般 ----

  List<Widget> _general(Json s) {
    final t = Theme.of(context).textTheme;
    final st = (s['state'] as Map?)?.cast<String, dynamic>() ?? const {};
    final nodes = jsonList(st['nodes']);
    final running = s['running'] == true;
    final cur = s['current'] as String? ?? '';
    final selection = s['selection'] as String? ?? 'smart';
    final sys = _sys, vpn = RouterClient.hasVpn(s), own = _own != null;
    final sorted = [..._devices]
      ..sort((a, b) {
        final on = (b.online ? 1 : 0) - (a.online ? 1 : 0);
        return on != 0 ? on : a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });
    return [
      if (sys?['wifi'] == true)
        Group(
          children: [
            SetRow(
              'Wi-Fi',
              value: (sys!['ssids'] as List).isEmpty ? tr('已關閉') : (sys['ssids'] as List).join('、'),
              onTap: () => _open(WifiPage(api: _api)),
            ),
            SetRow(tr('訪客 Wi-Fi'), onTap: () => _open(GuestPage(api: _api))),
          ],
        ),
      Group(
        title: tr('裝置'),
        children: [
          if (sorted.isEmpty) SetRow(tr('未見到任何裝置')),
          for (final d in sorted) _device(d, t),
          if (vpn && _defaultMode != null)
            PickRow<DeviceMode>(
              tr('新裝置'),
              options: {
                for (final m in [DeviceMode.split, DeviceMode.global, DeviceMode.direct]) m: m.label,
              },
              value: _defaultMode!,
              onChanged: _working ? null : (m) => _do(() => _api.post('default_mode', {'mode': m.name}), tr('新裝置會用{}', [m.label])),
            ),
        ],
      ),
      if (vpn) ...[
        Group(
          title: tr('線路'),
          trailing: TextButton(onPressed: _working ? null : () => _do(_api.check, tr('路由器正在偵測，約 15 秒')), child: Text(tr('偵測'))),
          children: [
            PickRow<String>(
              tr('選擇方式'),
              options: {'smart': tr('智能'), 'auto': tr('最低延遲'), 'manual': tr('手動')},
              value: selection,
              onChanged: _working
                  ? null
                  : (v) => v == 'manual' ? _say(tr('在下面點選一條線路就是手動')) : _do(() => _api.select(v), v == 'smart' ? tr('已改為智能選擇') : tr('已改為最低延遲')),
            ),
            for (final n in nodes)
              SetRow(
                own ? n['tag'] as String : NodeInfo.protoLabel(n['proto'] as String? ?? ''),
                detail:
                    '${own ? '${NodeInfo.protoLabel(n['proto'] as String? ?? '')} ' : ''}${(n['network'] as String? ?? '').toUpperCase()} ${n['port']}${n['suspect'] == true ? tr('  疑似被封') : ''}',
                value: (n['delay'] as num? ?? -1) < 0 ? tr('逾時') : '${n['delay']} ms',
                valueColor: (n['delay'] as num? ?? -1) < 0 ? Hue.coral : null,
                leading: Icon(Icons.check, size: 20, color: n['tag'] == cur ? Hue.accent : Colors.transparent),
                chevron: false,
                onTap: !running || n['tag'] == cur || _working ? null : () => _do(() => _api.select(n['tag'] as String), tr('已切換（手動模式）')),
              ),
          ],
        ),
        Group(
          children: [
            if (!own) _hopRow(),
            if (sys != null)
              SetRow(
                tr('常用服務'),
                onTap: () => _open(ServicesPage(api: _api, multiHop: _rules.multiHop)),
              ),
          ],
        ),
        Group(
          title: tr('網域規則'),
          trailing: TextButton(onPressed: _working ? null : _addDomain, child: Text(tr('新增'))),
          footer: tr('設為直連的裝置不受規則影響。'),
          children: [
            if (_rules.proxy.isEmpty && _rules.direct.isEmpty && _rules.hop.isEmpty) SetRow(tr('沒有規則')),
            for (final (list, to) in [(_rules.proxy, tr('經 VPN')), (_rules.direct, tr('不經 VPN')), (_rules.hop, tr('多跳'))])
              for (final d in list)
                SetRow(
                  d,
                  value: to,
                  trailing: IconButton(
                    tooltip: tr('刪除'),
                    onPressed: _working ? null : () => _saveRules(_rules.without(d), tr('已刪除 {}', [d])),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ),
          ],
        ),
      ],
    ];
  }

  Widget _device(LanDevice d, TextTheme t) {
    final (_, down) = d.usage('today');
    final state = d.blocked ? (d.paused ? tr('已暫停') : tr('定時斷網')) : (RouterClient.hasVpn(_s) ? d.mode.label : null);
    return SetRow(
      d.label,
      detail: [
        if (_myIps.contains(d.ip)) tr('這部裝置'),
        if (d.online) d.ip else tr('離線'),
        if (down > 0) tr('今日 {}', [bytesText(down)]),
      ].join('  '),
      value: state,
      valueColor: d.blocked ? Hue.coral : null,
      onTap: _working ? null : () => _editDevice(d),
    );
  }

  Widget _hopRow() {
    final h = _hop;
    final exit = _exitOf(h);
    if (h == null) return SetRow(tr('多跳出口'), value: _hopError == null ? '…' : tr('讀取失敗'), onTap: _hopError == null ? null : _loadHop);
    if (h['enabled'] != true) return SetRow(tr('多跳出口'), value: tr('管理員未開啟'));
    return SetRow(tr('多跳出口'), value: exit == null ? tr('未選擇') : hopExitLabel(exit), detail: exit?.error, onTap: _working ? null : _pickExit);
  }

  // ---- 進階 ----

  Widget _version() {
    final u = _up;
    if (_upError == 'old') return SetRow(tr('路由器版本'), detail: tr('這個版本不支援一鍵更新。請用 SSH 再執行一次安裝指令。'));
    final cur = (u?['current'] as String?)?.isNotEmpty == true ? u!['current'] as String : tr('未知');
    if (u == null) return SetRow(tr('路由器版本'), value: _upError == null ? '…' : tr('讀取失敗'), onTap: _upError == null ? null : _loadUpgrade);
    if (u['state'] == 'installing') return SetRow(tr('路由器版本'), value: tr('正在更新，約一分鐘'));
    final err = u['error'] as String? ?? '';
    return SetRow(
      tr('路由器版本'),
      detail: err.isEmpty ? null : tr('上次更新失敗：{}', [err]),
      value: u['available'] == true ? tr('{}，可更新到 {}', [cur, u['latest']]) : cur,
      onTap: _working ? null : (u['available'] == true ? _upgrade : () => _do(_loadUpgrade, tr('已是最新版本'))),
    );
  }

  List<Widget> _advanced(Json s) {
    final sys = _sys, abroad = RouterClient.abroad(s);
    final w = (sys?['wan'] as Map?)?.cast<String, dynamic>();
    return [
      Group(
        title: tr('網絡'),
        children: [
          if (sys != null) ...[
            SetRow(
              tr('寬頻'),
              value: wanModes[w?['proto']],
              onTap: () => _open(WanPage(api: _api)),
            ),
            SetRow(
              tr('內網'),
              value: sys['lan_ip'] as String?,
              onTap: () => _open(LanPage(api: _api, devices: _devices)),
            ),
            SetRow(
              tr('端口開放'),
              onTap: () => _open(PortsPage(api: _api, devices: _devices, server: RouterClient.isServer(s))),
            ),
            SetRow('DDNS', onTap: () => _open(DdnsPage(api: _api))),
            SetRow(tr('靜態路由'), onTap: () => _open(RoutesPage(api: _api))),
          ],
          SetRow(
            tr('路由器網頁'),
            value: widget.router.host,
            onTap: () => launchUrl(Uri.parse('http://${widget.router.host}/'), mode: LaunchMode.externalApplication),
          ),
        ],
      ),
      if (RouterClient.hasVpn(s))
        Group(
          title: 'VPN',
          children: [
            if (sys != null) SetRow(tr('這部路由器的 VPN'), value: s['hub'] as String?, onTap: _vpns),
            if (_own == null || _own!['kind'] == 'links') SetRow(tr('更新訂閱'), chevron: false, onTap: _working ? null : () => _do(_api.update, tr('路由器正在更新訂閱'))),
            PickRow<String>(
              tr('智能選擇偏好'),
              options: {'balanced': tr('平衡'), 'speed': tr('速度優先'), 'stealth': tr('隱蔽優先')},
              value: s['preference'] as String? ?? 'balanced',
              onChanged: _working ? null : (v) => _set('preference', v, tr('已更新偏好')),
            ),
            Opacity(
              opacity: abroad ? .5 : 1,
              child: SwitchRow(
                tr('國內網站直連'),
                detail: abroad ? tr('你不處於中國境內') : null,
                value: !abroad && s['bypass_cn'] != false,
                onChanged: _working || abroad ? null : (v) => _set('bypass_cn', v, tr('已更新，路由器正在重新連接')),
              ),
            ),
            if (_own == null)
              SwitchRow(
                tr('自動回報封鎖'),
                detail: tr('線路連續失敗時通知主機換端口'),
                value: s['auto_report'] != false,
                onChanged: _working ? null : (v) => _set('auto_report', v, tr('已更新')),
              ),
          ],
        ),
      Group(
        title: tr('系統'),
        children: [
          if (s['mode'] != null)
            SetRow(
              tr('這部路由器用作'),
              value: modeName(s['mode']),
              onTap: () => _open(RouterModePage(api: _api)),
            ),
          if (sys != null) ...[
            SetRow(tr('通知'), onTap: () => _open(NoticesPage(api: _api))),
            SetRow(
              tr('備份'),
              onTap: () => _open(BackupsPage(controller: widget.controller, router: widget.router)),
            ),
            SetRow(tr('路由器密碼'), onTap: () => _open(PasswordPage(api: _api))),
            SetRow(tr('時間和定時重啟'), onTap: () => _open(ClockPage(api: _api))),
            SetRow(tr('系統日誌'), onTap: () => _open(LogPage(api: _api))),
          ],
          if (!_old) _version(),
          if (sys != null) SetRow(tr('重新啟動'), chevron: false, onTap: _working ? null : _reboot),
        ],
      ),
    ];
  }
}
