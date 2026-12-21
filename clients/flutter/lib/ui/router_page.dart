import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';
import '../router_client.dart';
import 'router_rules.dart';
import 'scan_page.dart';
import 'plat.dart';
import 'glass.dart';
import 'hop_page.dart';
import 'theme.dart';

/// Pairs this device with a router once: by the router's admin password
/// or by scanning the QR code from LuCI (Services > VPN-HUB client).
Future<PairedRouter?> showPairDialog(BuildContext context, AppController c, RouterInfo r) {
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
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage(title: '掃描路由器配對二維碼')));
    if (text == null) return;
    await _run(() => widget.controller.pairRouterLink(text));
  }

  @override
  Widget build(BuildContext context) {
    final mobile = Plat.mobile;
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text('配對「${widget.router.name}」'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('只需配對一次。之後可以在 App 查看線路、切換節點和修改路由器設定。', style: t.bodyMedium?.copyWith(color: Hue.muted, height: 1.5)),
            const SizedBox(height: 16),
            TextField(
              controller: _pw,
              obscureText: true,
              enabled: !_busy,
              autofocus: !mobile,
              decoration: const InputDecoration(labelText: '路由器管理密碼', helperText: '登入 LuCI 用的 root 密碼'),
              onSubmitted: (_) => _run(() => widget.controller.pairRouter(widget.router.host, password: _pw.text)),
            ),
            if (mobile) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('改為掃描二維碼')),
              const SizedBox(height: 6),
              Text('二維碼在路由器 LuCI「服務 → VPN-HUB 客戶端 → 顯示配對二維碼」。', style: t.bodySmall),
            ],
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: t.bodyMedium?.copyWith(color: Hue.coral))],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: _busy ? null : () => _run(() => widget.controller.pairRouter(widget.router.host, password: _pw.text)),
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('配對'),
        ),
      ],
    );
  }
}

/// Controls a paired router: status, nodes, settings.
class RouterPage extends StatefulWidget {
  const RouterPage({super.key, required this.controller, required this.router});
  final AppController controller;
  final PairedRouter router;

  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  late final RouterClient _api = RouterClient(widget.router);
  Map<String, dynamic>? _s;
  String? _error;

  /// LAN devices and custom domain rules; null until loaded (or when the
  /// router's VPN-HUB is too old to have them).
  List<LanDevice>? _devices;
  DomainRules _rules = const DomainRules();

  /// This phone's own LAN addresses, to mark it in the device list.
  Set<String> _myIps = const {};
  bool _working = false;
  Timer? _poll;

  /// Multi Hop of the router's hub user ({enabled, exit, exits}); the
  /// router asks the hub, so this loads once, not every poll.
  Map<String, dynamic>? _hop;
  String? _hopError;

  /// The router's VPN-HUB version and the latest release.
  Map<String, dynamic>? _up;
  String? _upError;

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
    _loadUpgrade();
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
      if (mounted) setState(() => _hopError = e is RouterException && e.status == 404 ? '路由器的 VPN-HUB 版本太舊，請先更新' : '$e');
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
        }
        _up = j;
        _upError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _upError = e is RouterException && e.status == 404 ? 'old' : '$e');
    }
  }

  static List<HopExit> _exits(Map<String, dynamic>? j) => [
    for (final e in (j?['exits'] as List?) ?? const []) HopExit.fromJson((e as Map).cast<String, dynamic>()),
  ];

  static HopExit? _exitOf(Map<String, dynamic>? j) => j?['exit'] is Map ? HopExit.fromJson((j!['exit'] as Map).cast<String, dynamic>()) : null;

  Future<void> _pickExit() async {
    final changed = await pickExit(
      context,
      load: () async {
        final j = await _api.hop();
        if (mounted) setState(() => _hop = j);
        return _exits(j);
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

  Future<void> _upgrade() async {
    final latest = _up?['latest'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('更新路由器到 $latest？'),
        content: const Text('路由器會下載新版本並重新安裝 VPN-HUB，設定和配對都會保留。期間網絡會中斷約一分鐘。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('稍後')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('更新')),
        ],
      ),
    );
    if (ok != true) return;
    await _do(() async {
      final j = await _api.upgrade();
      if (mounted) setState(() => _up = {...?_up, ...j});
    }, '路由器正在更新');
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (s, lan) = await (_api.status(), _api.lan().then<(List<LanDevice>, DomainRules)?>((v) => v, onError: (_) => null)).wait;
      if (mounted) {
        setState(() {
          _s = s;
          _error = null;
          if (lan != null) {
            _devices = lan.$1;
            _rules = lan.$2;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is RouterException ? e.message : '連不上路由器（${widget.router.host}）。請確認已連上它的 Wi-Fi。');
    }
  }

  Future<void> _do(Future<void> Function() f, String done) async {
    setState(() => _working = true);
    try {
      await f();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _set(String key, Object value, String done) => _do(() => _api.settings({key: value}), done);

  Future<void> _editDevice(LanDevice d) async {
    final r = await showDeviceSheet(context, d, bypassCn: _s?['bypass_cn'] != false, mine: _myIps.contains(d.ip), multiHop: _rules.multiHop);
    if (r == null) return;
    final (mode, name) = r;
    final renamed = name != (d.name.isNotEmpty ? d.name : d.hostname);
    if (mode == d.mode && !renamed) return;
    final who = name.isNotEmpty ? name : d.label;
    await _do(() => _api.setDevice(d.mac, mode, name: renamed ? name : null), mode == d.mode ? '已改名為「$who」' : '「$who」改為${mode.label}，路由器正在套用');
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
      '$d ${switch (to) {
        DomainTarget.proxy => '一定經 VPN',
        DomainTarget.hop => '經多跳出口',
        DomainTarget.direct => '一定不經 VPN',
      }}',
    );
  }

  Future<void> _removeDomain(String d) => _saveRules(_rules.without(d), '已刪除 $d');

  Future<void> _forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消配對？'),
        content: const Text('這部裝置將不能再控制路由器，需要重新配對。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('保留')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('取消配對')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.controller.forgetRouter(widget.router);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(widget.router.name)),
      body: RefreshIndicator(
        color: Hue.accent,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            if (_error != null)
              Card(
                child: ListTile(
                  leading: Icon(Icons.wifi_off, color: Hue.coral),
                  title: Text(_error!),
                ),
              ),
            if (s == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (s != null) ..._body(context, s, t),
            const SizedBox(height: 24),
            Center(
              child: TextButton.icon(
                onPressed: _forget,
                icon: Icon(Icons.link_off, color: Hue.coral),
                label: Text('取消配對', style: TextStyle(color: Hue.coral)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, Map<String, dynamic> s, TextTheme t) {
    final st = (s['state'] as Map<String, dynamic>?) ?? const {};
    final nodes = ((st['nodes'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final running = s['running'] == true;
    final enabled = s['enabled'] != false;
    final cur = s['current'] as String? ?? '';
    final selection = s['selection'] as String? ?? 'smart';
    final cond = st['condition'] as String? ?? 'unknown';
    final (condText, condColor) = switch (cond) {
      'normal' => ('正常', Hue.ok),
      'udpRestricted' => ('UDP 受限', Hue.amber),
      'serverUnreachable' => ('伺服器無法連接', Hue.coral),
      'offline' => ('路由器沒有網絡', Hue.coral),
      _ => ('未偵測', Hue.muted),
    };
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.router, color: running ? Hue.ok : Hue.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      running
                          ? '整個網絡已經翻牆'
                          : enabled
                          ? '路由器 VPN 沒有運行'
                          : '路由器 VPN 已停用',
                      style: t.titleMedium,
                    ),
                  ),
                  GlassSwitch(value: enabled, onChanged: _working ? null : (v) => _set('enabled', v, v ? '已啟用' : '已停用')),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Tag('網絡$condText', color: condColor),
                  if (cur.isNotEmpty) Tag(cur, color: Hue.text),
                  Tag('伺服器 ${s['hub'] ?? ''}'),
                ],
              ),
            ],
          ),
        ),
      ),
      SectionTitle(
        '線路',
        trailing: TextButton.icon(
          onPressed: _working ? null : () => _do(_api.check, '路由器正在偵測，約 15 秒'),
          icon: const Icon(Icons.radar, size: 18),
          label: const Text('立即偵測'),
        ),
      ),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (nodes.isEmpty) const ListTile(title: Text('尚未偵測')),
            for (final (i, n) in nodes.indexed) ...[
              if (i > 0) const Divider(indent: 16, endIndent: 16),
              ListTile(
                onTap: !running || n['tag'] == cur || _working ? null : () => _do(() => _api.select(n['tag'] as String), '已切換（手動模式）'),
                title: Text(NodeInfo.protoLabel(n['proto'] as String? ?? '')),
                subtitle: Text('${(n['network'] as String? ?? '').toUpperCase()} ${n['port']}'),
                trailing: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (n['tag'] == cur) Tag('使用中', color: Hue.accent),
                    if (selection == 'smart' && n['tag'] == st['best']) Tag('最佳', color: Hue.accent),
                    if (n['suspect'] == true) Tag('疑似被封', color: Hue.coral),
                    Text(
                      (n['delay'] as num? ?? -1) < 0 ? '逾時' : '${n['delay']} ms',
                      style: t.bodyMedium?.copyWith(color: (n['delay'] as num? ?? -1) < 0 ? Hue.coral : Hue.text),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      if (_devices case final devices?) ..._lan(context, devices, t),
      ..._hopSection(t),
      const SectionTitle('路由器設定'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('線路選擇', style: t.bodyLarge),
              const SizedBox(height: 8),
              GlassSegments(
                labels: const ['智能', '最低延遲', '手動'],
                index: math.max(0, const ['smart', 'auto', 'manual'].indexOf(selection)),
                onChanged: (i) {
                  if (_working) return;
                  final v = const ['smart', 'auto', 'manual'][i];
                  v == 'manual'
                      ? ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('在上面的線路列表點選節點即可手動選擇')))
                      : _do(() => _api.select(v), v == 'smart' ? '已改為智能選擇' : '已改為最低延遲');
                },
              ),
              const SizedBox(height: 14),
              Text('智能選擇偏好', style: t.bodyLarge),
              const SizedBox(height: 8),
              GlassSegments(
                labels: const ['平衡', '速度優先', '隱蔽優先'],
                index: math.max(0, const ['balanced', 'speed', 'stealth'].indexOf(s['preference'] as String? ?? 'balanced')),
                onChanged: (i) {
                  if (!_working) _set('preference', const ['balanced', 'speed', 'stealth'][i], '已更新偏好');
                },
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: Column(
          children: [
            GlassSwitchTile(
              value: s['bypass_cn'] != false,
              onChanged: _working ? null : (v) => _set('bypass_cn', v, '已更新，路由器正在重新連接'),
              title: const Text('國內網站直連'),
              subtitle: const Text('中國大陸網站和 IP 不經過代理'),
            ),
            GlassSwitchTile(
              value: s['auto_report'] != false,
              onChanged: _working ? null : (v) => _set('auto_report', v, '已更新'),
              title: const Text('自動回報封鎖'),
              subtitle: const Text('端口或協議連續兩次失敗時通知伺服器更換端口'),
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('更新訂閱'),
              subtitle: const Text('從伺服器重新下載路由器的設定'),
              onTap: _working ? null : () => _do(_api.update, '路由器正在更新訂閱'),
            ),
          ],
        ),
      ),
      ..._upgradeSection(t),
    ];
  }

  List<Widget> _hopSection(TextTheme t) {
    final h = _hop;
    final exit = _exitOf(h);
    final Widget tile;
    if (h == null) {
      tile = ListTile(
        leading: const Icon(Icons.public),
        title: const Text('多跳出口'),
        subtitle: Text(_hopError ?? '正在向伺服器查詢…'),
        trailing: _hopError == null ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        onTap: _hopError == null ? null : _loadHop,
      );
    } else if (h['enabled'] != true) {
      tile = const ListTile(leading: Icon(Icons.public_off), title: Text('多跳未開啟'), subtitle: Text('管理員未為這部路由器的用戶開啟多跳。管理員可以在「管理 → 伺服器 → 用戶」打開。'));
    } else {
      tile = ListTile(
        leading: const Icon(Icons.public),
        title: const Text('多跳出口'),
        subtitle: Text(
          exit == null
              ? '未選擇。選好出口後，把裝置設為「多跳」或加入「經多跳出口」的網域。'
              : exit.error != null
              ? '${hopExitLabel(exit)}：${exit.error}'
              : '${hopExitLabel(exit)} · ${exit.providerLabel}${exit.ready ? '' : ' · 準備中'}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _working ? null : _pickExit,
      );
    }
    return [const SectionTitle('多跳'), Card(clipBehavior: Clip.antiAlias, child: tile)];
  }

  List<Widget> _upgradeSection(TextTheme t) {
    final u = _up;
    final installing = u?['state'] == 'installing';
    final String text;
    if (_upError == 'old') {
      text = '這部路由器的 VPN-HUB 未支援一鍵更新。請在路由器的 SSH 再執行一次安裝指令，之後就可以在 App 更新。';
    } else if (u == null) {
      text = _upError ?? '正在檢查更新…';
    } else if (installing) {
      text = '正在更新${u['latest'] != null ? '到 ${u['latest']}' : ''}，約一分鐘…';
    } else {
      final cur = (u['current'] as String?)?.isNotEmpty == true ? u['current'] : '未知';
      final err = (u['error'] as String?)?.isNotEmpty == true ? '。上次更新失敗：${u['error']}' : '';
      text = u['available'] == true ? '目前 $cur，有新版本 ${u['latest']}$err' : '目前 $cur${(u['latest'] as String?)?.isNotEmpty == true ? '（已是最新）' : ''}$err';
    }
    return [
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading: installing ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.system_update_alt),
          title: const Text('路由器版本'),
          subtitle: Text(text),
          trailing: u?['available'] == true && !installing
              ? FilledButton(onPressed: _working ? null : _upgrade, child: const Text('更新'))
              : u != null && !installing
              ? IconButton(tooltip: '檢查更新', onPressed: _working ? null : _loadUpgrade, icon: const Icon(Icons.refresh))
              : null,
        ),
      ),
    ];
  }

  List<Widget> _lan(BuildContext context, List<LanDevice> devices, TextTheme t) {
    final sorted = [...devices]
      ..sort((a, b) {
        final on = (b.online ? 1 : 0) - (a.online ? 1 : 0);
        return on != 0 ? on : a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });
    final online = devices.where((d) => d.online).length;
    Widget chips(List<String> list) => list.isEmpty
        ? Text('未有規則', style: t.bodyMedium?.copyWith(color: Hue.muted))
        : Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final d in list) InputChip(label: Text(d), onDeleted: _working ? null : () => _removeDomain(d), deleteButtonTooltipMessage: '刪除')],
          );
    return [
      SectionTitle(
        '裝置',
        trailing: Text('$online 部在線', style: t.bodyMedium?.copyWith(color: Hue.muted)),
      ),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (sorted.isEmpty) const ListTile(title: Text('未見到任何裝置')),
            for (final (i, d) in sorted.indexed) ...[
              if (i > 0) const Divider(indent: 16, endIndent: 16),
              ListTile(
                onTap: _working ? null : () => _editDevice(d),
                leading: Icon(d.online ? Icons.devices : Icons.devices_other, color: d.online ? Hue.text : Hue.muted),
                title: Row(
                  children: [
                    Flexible(child: Text(d.label, overflow: TextOverflow.ellipsis)),
                    if (_myIps.contains(d.ip)) ...[const SizedBox(width: 8), Tag('這部裝置', color: Hue.accent)],
                  ],
                ),
                subtitle: Text(d.online ? d.ip : '離線'),
                trailing: Tag(d.mode.label, color: modeColor(d.mode)),
              ),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(
          '點選裝置可設定：全局（全部經 VPN）、分流（跟路由器規則）、直連（不用 VPN）${_rules.multiHop ? '或多跳（經主機再到出口國家）' : ''}。',
          style: t.bodySmall?.copyWith(color: Hue.muted, height: 1.5),
        ),
      ),
      SectionTitle(
        '網域規則',
        trailing: TextButton.icon(onPressed: _working ? null : _addDomain, icon: const Icon(Icons.add, size: 18), label: const Text('新增')),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('一定經 VPN', style: t.titleSmall),
              const SizedBox(height: 10),
              chips(_rules.proxy),
              const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1)),
              Text('一定不經 VPN', style: t.titleSmall),
              const SizedBox(height: 10),
              chips(_rules.direct),
              if (_rules.multiHop || _rules.hop.isNotEmpty) ...[
                const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1)),
                Text('經多跳出口', style: t.titleSmall),
                const SizedBox(height: 10),
                chips(_rules.hop),
              ],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text('規則對所有分流和全局裝置生效；設為直連的裝置一律不經 VPN。', style: t.bodySmall?.copyWith(color: Hue.muted, height: 1.5)),
      ),
    ];
  }
}
