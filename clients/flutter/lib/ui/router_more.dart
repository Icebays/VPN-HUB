import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../router_client.dart';
import 'plat.dart';
import 'router_wifi.dart';
import 'scan_page.dart';
import 'settings_kit.dart';
import 'theme.dart';

const wanModes = {'dhcp': '自動取得 IP', 'pppoe': '寬頻撥號（PPPoE）', 'static': '固定 IP'};

/// What the internet side is doing, in a few words.
String wanText(Json w) {
  if (w['present'] != true) return '沒有 WAN 插口';
  if (w['up'] == true) return '已連接';
  if (w['link'] != true) return '網線未插好';
  return w['proto'] == 'pppoe' ? (w['error'] == 'AUTH_FAILED' ? '用戶名或密碼不對' : '正在撥號') : '正在取得 IP';
}

/// How the router reaches the internet provider.
class WanPage extends StatefulWidget {
  const WanPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<WanPage> createState() => _WanPageState();
}

class _WanPageState extends RouterFormState<WanPage> {
  final _f = {
    for (final k in ['username', 'password', 'ipaddr', 'netmask', 'gateway', 'dns', 'vlan', 'mtu', 'mac']) k: TextEditingController(),
  };
  String _proto = 'dhcp';
  bool _dns = false, _ipv6 = true;
  Json? _j;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('wan'))));
  }

  void _show(Json j) {
    if (!mounted) return;
    setState(() {
      _j = j;
      _proto = wanModes.containsKey(j['proto']) ? j['proto'] as String : 'dhcp';
      for (final k in ['username', 'ipaddr', 'netmask', 'gateway', 'mac']) {
        _f[k]!.text = j[k] as String? ?? '';
      }
      final dns = (j['dns'] as List? ?? const []).cast<String>();
      _dns = dns.isNotEmpty;
      _f['dns']!.text = dns.join(', ');
      for (final k in ['vlan', 'mtu']) {
        _f[k]!.text = (j[k] as num? ?? 0) == 0 ? '' : '${j[k]}';
      }
      _ipv6 = j['ipv6'] == true;
    });
  }

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!await confirm(context, '更改上網方式？', '互聯網會中斷一陣子。Wi-Fi 不受影響，設定不對可以再改。', '更改')) return;
    String v(String k) => _f[k]!.text.trim();
    await run(
      () async {
        final j = await widget.api.post('wan', {
          'proto': _proto,
          if (_proto == 'pppoe') ...{'username': v('username'), 'password': _f['password']!.text},
          if (_proto == 'static') ...{'ipaddr': v('ipaddr'), 'netmask': v('netmask'), 'gateway': v('gateway')},
          'dns': _dns || _proto == 'static' ? v('dns') : '',
          'vlan': int.tryParse(v('vlan')) ?? (v('vlan').isEmpty ? 0 : -1),
          'mtu': int.tryParse(v('mtu')) ?? (v('mtu').isEmpty ? 0 : -1),
          'mac': v('mac'),
          if (_j!['has_ipv6'] == true) 'ipv6': _ipv6,
        });
        _show(j);
      },
      done: '已更改，正在連接',
      close: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    const ip = TextInputType.numberWithOptions(decimal: true);
    return page(
      '寬頻',
      [
        Group(
          children: [PickRow('上網方式', options: wanModes, value: _proto, onChanged: (v) => setState(() => _proto = v))],
        ),
        if (_proto == 'pppoe')
          Group(
            title: '寬頻商提供的帳號',
            children: [
              FieldRow('用戶名', _f['username']!),
              FieldRow('密碼', _f['password']!, secret: true, hint: _j?['has_password'] == true ? '不變' : null),
            ],
          ),
        if (_proto == 'static')
          Group(
            title: '寬頻商提供的地址',
            children: [
              FieldRow('IP 地址', _f['ipaddr']!, keyboard: ip),
              FieldRow('子網掩碼', _f['netmask']!, keyboard: ip, hint: '255.255.255.0'),
              FieldRow('閘道', _f['gateway']!, keyboard: ip),
            ],
          ),
        Group(
          title: 'DNS',
          children: [
            if (_proto != 'static') SwitchRow('自訂 DNS', value: _dns, onChanged: (v) => setState(() => _dns = v)),
            if (_dns || _proto == 'static') FieldRow('DNS', _f['dns']!, hint: '1.1.1.1, 8.8.8.8'),
          ],
        ),
        Group(
          title: '其他',
          footer: '寬頻商沒有要求就不用填。',
          children: [
            FieldRow('VLAN', _f['vlan']!, keyboard: TextInputType.number, hint: '沒有'),
            FieldRow('MTU', _f['mtu']!, keyboard: TextInputType.number, hint: '自動'),
            FieldRow('MAC 地址', _f['mac']!, hint: '預設'),
            if (_j?['has_ipv6'] == true) SwitchRow('IPv6', value: _ipv6, onChanged: (v) => setState(() => _ipv6 = v)),
          ],
        ),
      ],
      loading: _j == null,
      action: '儲存',
      onAction: _save,
    );
  }
}

const serviceTargets = {'none': '跟裝置', 'proxy': '經 VPN', 'direct': '不經 VPN', 'hop': '多跳'};

/// Netflix, banks…: always or never through the VPN.
class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, required this.api, required this.multiHop});
  final RouterClient api;
  final bool multiHop;

  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends RouterFormState<ServicesPage> {
  List<Json>? _list;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('services'))));
  }

  void _show(Json j) {
    if (mounted) setState(() => _list = jsonList(j['services']));
  }

  @override
  Widget build(BuildContext context) => page('常用服務', [
    Group(
      footer: '「跟裝置」即是按每部裝置的上網方式。',
      children: [
        for (final s in _list ?? const <Json>[])
          PickRow(
            s['name'] as String,
            options: {
              for (final e in serviceTargets.entries)
                if (e.key != 'hop' || widget.multiHop || s['target'] == 'hop') e.key: e.value,
            },
            value: s['target'] as String? ?? 'none',
            onChanged: busy ? null : (v) => run(() async => _show(await widget.api.post('services', {'id': s['id'], 'target': v}))),
          ),
      ],
    ),
  ], loading: _list == null);
}

const protoNames = {'tcp udp': 'TCP + UDP', 'tcp': 'TCP', 'udp': 'UDP'};

/// Ports open from the internet.
class PortsPage extends StatefulWidget {
  const PortsPage({super.key, required this.api, required this.devices});
  final RouterClient api;
  final List<LanDevice> devices;

  @override
  State<PortsPage> createState() => _PortsPageState();
}

class _PortsPageState extends RouterFormState<PortsPage> {
  Json? _j;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('ports'))));
  }

  void _show(Json j) {
    if (mounted) setState(() => _j = j);
  }

  Future<void> _edit([Json? rule]) async {
    final j = await Navigator.of(context).push<Json>(
      MaterialPageRoute(
        builder: (_) => _PortPage(api: widget.api, devices: widget.devices, rule: rule),
      ),
    );
    if (j != null) _show(j);
  }

  @override
  Widget build(BuildContext context) {
    final rules = jsonList(_j?['ports']);
    String to(Json r) {
      final d = widget.devices.where((d) => d.ip == r['ip']).firstOrNull;
      return r['kind'] == 'open' ? '路由器' : d?.label ?? r['ip'] as String;
    }

    return page(
      '端口開放',
      [
        if (_j?['public'] == false)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text('WAN 是內網地址（${_j?['wan_ip']}），外面連不進來。請把上層路由器改為橋接，或者向寬頻商申請公網 IP。', style: TextStyle(color: Hue.amber)),
          ),
        Group(
          footer: _j?['public'] == true ? '外面用 ${_j?['wan_ip']} 加端口連接。' : null,
          children: [
            if (rules.isEmpty) const SetRow('沒有開放端口'),
            for (final r in rules)
              SetRow(
                (r['name'] as String?)?.isNotEmpty == true ? r['name'] as String : '${r['port']}',
                detail:
                    '${protoNames[r['proto']] ?? '${r['proto']}'.toUpperCase()} ${r['port']} → ${to(r)}${r['to_port'] != '' && r['to_port'] != r['port'] ? ':${r['to_port']}' : ''}',
                value: r['enabled'] == true ? null : '已關閉',
                onTap: () => _edit(r),
              ),
          ],
        ),
      ],
      loading: _j == null,
      action: '新增',
      onAction: _edit,
    );
  }
}

class _PortPage extends StatefulWidget {
  const _PortPage({required this.api, required this.devices, this.rule});
  final RouterClient api;
  final List<LanDevice> devices;
  final Json? rule;

  @override
  State<_PortPage> createState() => _PortPageState();
}

class _PortPageState extends RouterFormState<_PortPage> {
  late final Json r = widget.rule ?? const {};
  late final _name = TextEditingController(text: r['name'] as String? ?? '');
  late final _port = TextEditingController(text: r['port'] as String? ?? '');
  late final _to = TextEditingController(text: r['to_port'] == r['port'] ? '' : r['to_port'] as String? ?? '');
  late String _kind = r['kind'] as String? ?? 'forward';
  late String _proto = protoNames.containsKey(r['proto']) ? r['proto'] as String : 'tcp udp';
  late String _ip = r['ip'] as String? ?? '';
  late bool _on = r['enabled'] != false;

  @override
  void dispose() {
    _name.dispose();
    _port.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _send(Json body) async {
    Json? j;
    if (await run(() async => j = await widget.api.post('ports', body)) && mounted) Navigator.pop(context, j);
  }

  void _save() {
    if (_kind == 'forward' && _ip.isEmpty) return setState(() => error = '請選擇裝置');
    final d = widget.devices.where((d) => d.ip == _ip).firstOrNull;
    unawaited(
      _send({
        'id': ?r['id'],
        'kind': _kind,
        'name': _name.text.trim(),
        'proto': _proto,
        'port': _port.text.trim(),
        'enabled': _on,
        if (_kind == 'forward') ...{'ip': _ip, 'mac': ?d?.mac, 'to_port': _to.text.trim()},
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final known = [
      for (final d in widget.devices)
        if (d.ip.isNotEmpty) d,
    ];
    return page(
      widget.rule == null ? '新增端口' : '端口',
      [
        Group(
          children: [
            PickRow('通往', options: const {'forward': '一部裝置', 'open': '路由器本身'}, value: _kind, onChanged: (v) => setState(() => _kind = v)),
            if (_kind == 'forward')
              PickRow(
                '裝置',
                options: {
                  for (final d in known) d.ip: '${d.label}  ${d.ip}',
                  if (_ip.isNotEmpty && !known.any((d) => d.ip == _ip)) _ip: _ip,
                  if (_ip.isEmpty) '': '選擇',
                },
                value: _ip,
                onChanged: (v) => setState(() => _ip = v),
              ),
          ],
        ),
        Group(
          footer: '可以填範圍，例如 5000-5010。裝置會固定使用現在的 IP。',
          children: [
            PickRow('協議', options: protoNames, value: _proto, onChanged: (v) => setState(() => _proto = v)),
            FieldRow('外部端口', _port, keyboard: TextInputType.datetime, hint: '8080'),
            if (_kind == 'forward') FieldRow('裝置端口', _to, keyboard: TextInputType.datetime, hint: '相同'),
          ],
        ),
        Group(
          children: [
            FieldRow('名稱', _name, hint: '選填', maxLength: 20),
            SwitchRow('開啟', value: _on, onChanged: (v) => setState(() => _on = v)),
          ],
        ),
        if (widget.rule != null)
          Group(
            children: [
              SetRow('刪除', danger: true, onTap: busy ? null : () => _send({'delete': r['id']})),
            ],
          ),
      ],
      action: '儲存',
      onAction: _save,
    );
  }
}

const ddnsProviders = {'cloudflare': 'Cloudflare', 'duckdns': 'DuckDNS', 'dynv6': 'dynv6', 'noip': 'No-IP', 'dyndns2': 'DynDNS2', 'custom': '自訂網址'};

/// A domain that follows the router's address.
class DdnsPage extends StatefulWidget {
  const DdnsPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<DdnsPage> createState() => _DdnsPageState();
}

class _DdnsPageState extends RouterFormState<DdnsPage> {
  final _f = {
    for (final k in ['domain', 'zone', 'username', 'server', 'url', 'token', 'password']) k: TextEditingController(),
  };
  Json? _j;
  String _provider = 'cloudflare';
  bool _on = false, _v6 = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('ddns'))));
  }

  void _show(Json j) {
    if (!mounted) return;
    setState(() {
      _j = j;
      _provider = ddnsProviders.containsKey(j['provider']) ? j['provider'] as String : 'cloudflare';
      _on = j['enabled'] == true;
      _v6 = j['v6'] == true;
      for (final k in ['domain', 'zone', 'username', 'server', 'url']) {
        _f[k]!.text = j[k] as String? ?? '';
      }
      _f['token']!.clear();
      _f['password']!.clear();
    });
  }

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final j = _j ?? const {};
    final user = _provider == 'noip' || _provider == 'dyndns2';
    final at = (j['updated_at'] as num? ?? 0).toInt();
    final err = j['error'] as String? ?? '';
    return page(
      'DDNS',
      [
        Group(
          children: [SwitchRow('開啟', value: _on, onChanged: (v) => setState(() => _on = v))],
        ),
        Group(
          children: [
            PickRow('服務商', options: ddnsProviders, value: _provider, onChanged: (v) => setState(() => _provider = v)),
            if (_provider == 'custom')
              FieldRow('更新網址', _f['url']!, hint: 'https://…{ip}')
            else ...[
              FieldRow('網域', _f['domain']!, hint: 'home.example.com'),
              if (_provider == 'dyndns2') FieldRow('伺服器', _f['server']!),
              if (user) ...[
                FieldRow('用戶名', _f['username']!),
                FieldRow('密碼', _f['password']!, secret: true, hint: j['has_password'] == true ? '不變' : null),
              ] else
                FieldRow('Token', _f['token']!, secret: true, hint: j['has_token'] == true ? '不變' : null),
            ],
            SwitchRow('IPv6', value: _v6, onChanged: (v) => setState(() => _v6 = v)),
          ],
        ),
        if (j['enabled'] == true)
          Group(
            title: '狀態',
            children: [
              SetRow('現在的 IP', value: (j['ipv4'] as String?)?.isNotEmpty == true ? j['ipv4'] as String : '未知'),
              if (at > 0) SetRow('上次更新', value: dayClock(DateTime.fromMillisecondsSinceEpoch(at * 1000))),
              if (err.isNotEmpty) SetRow('錯誤', value: err, valueColor: Hue.coral),
            ],
          ),
      ],
      loading: _j == null,
      action: '儲存',
      onAction: () => run(() async {
        final r = await widget.api.post('ddns', {
          'provider': _provider,
          'enabled': _on,
          'ipv6': _v6,
          for (final k in ['domain', 'zone', 'username', 'server', 'url']) k: _f[k]!.text.trim(),
          for (final k in ['token', 'password'])
            if (_f[k]!.text.isNotEmpty) k: _f[k]!.text.trim(),
        });
        _show(r);
        if (_on && (r['error'] as String? ?? '').isNotEmpty) throw RouterException(r['error'] as String);
      }, done: _on ? 'DDNS 已開啟' : '已儲存'),
    );
  }
}

/// A new subscription for the router: one of this phone's, a link, or a
/// QR code. The router keeps the old one unless the new one works.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.controller, required this.api});
  final AppController controller;
  final RouterClient api;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends RouterFormState<ImportPage> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _import(FutureOr<String> from) => run(
    () async {
      final link = await from;
      if (link.trim().isEmpty) throw const RouterException('請貼上連結');
      var j = await widget.api.post('import', {'link': link.trim()});
      for (var i = 0; i < 60 && j['state'] == 'running'; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        try {
          j = await widget.api.get('import');
        } on RouterException {
          rethrow;
        } catch (_) {
          // The router's network restarts with the VPN.
        }
      }
      if (j['state'] != 'done') throw RouterException((j['error'] as String?)?.isNotEmpty == true ? j['error'] as String : '導入未完成，請稍後再看');
    },
    done: '路由器已換用新訂閱',
    close: true,
  );

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (text != null) await _import(text);
  }

  @override
  Widget build(BuildContext context) {
    final profiles = widget.controller.profiles;
    return page(
      '訂閱',
      [
        if (busy) const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0), child: Text('路由器正在下載並測試，約半分鐘。')),
        if (profiles.isNotEmpty)
          Group(
            title: '這部裝置的訂閱',
            children: [
              for (final p in profiles) SetRow(p.name, detail: Uri.tryParse(p.subUrl)?.host, onTap: busy ? null : () => _import(widget.controller.linkOf(p))),
            ],
          ),
        Group(
          title: '連結',
          footer: '新訂閱用不到的話，路由器會還原舊的。',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: _link,
                minLines: 2,
                maxLines: 5,
                autocorrect: false,
                enabled: !busy,
                decoration: const InputDecoration(
                  hintText: 'vpnhub://import?…',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
              ),
            ),
            SetRow('貼上', chevron: false, onTap: busy ? null : () async => _link.text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? ''),
            if (Plat.mobile) SetRow('掃描二維碼', onTap: busy ? null : _scan),
          ],
        ),
      ],
      action: '導入',
      onAction: () => _import(_link.text),
    );
  }
}

/// The router's own (LuCI, SSH) password.
class PasswordPage extends StatefulWidget {
  const PasswordPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends RouterFormState<PasswordPage> {
  final _old = TextEditingController(), _new = TextEditingController(), _again = TextEditingController();

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => page(
    '路由器密碼',
    [
      Group(children: [FieldRow('現在的密碼', _old, secret: true)]),
      Group(footer: '最少 6 個字。登入路由器網頁和 SSH 也是用這個密碼。', children: [FieldRow('新密碼', _new, secret: true), FieldRow('再輸入一次', _again, secret: true)]),
    ],
    action: '更改',
    onAction: () => run(
      () async {
        if (_new.text.length < 6) throw const RouterException('新密碼最少 6 個字');
        if (_new.text != _again.text) throw const RouterException('兩次輸入的密碼不同');
        await widget.api.post('password', {'password': _old.text, 'new': _new.text});
      },
      done: '路由器密碼已更改',
      close: true,
    ),
  );
}

/// Back to the first-time setup; asks for the password.
class ResetPage extends StatefulWidget {
  const ResetPage({super.key, required this.controller, required this.router});
  final AppController controller;
  final PairedRouter router;

  @override
  State<ResetPage> createState() => _ResetPageState();
}

class _ResetPageState extends RouterFormState<ResetPage> {
  final _pw = TextEditingController();
  Json? _done;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (_pw.text.isEmpty) return setState(() => error = '請輸入路由器密碼');
    if (!await confirm(context, '重設「${widget.router.name}」？', '所有設定會清除，不能復原。', '重設', danger: true)) return;
    await run(() async {
      final j = await widget.controller.routerClient(widget.router).post('reset', {'password': _pw.text});
      await widget.controller.dropRouter(widget.router);
      if (mounted) setState(() => _done = j);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _done;
    if (d != null) {
      final ssid = d['ssid'] as String? ?? '';
      return page(
        '重設路由器',
        [
          const Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text('路由器正在重新啟動，約一分鐘。')),
          if (ssid.isNotEmpty)
            Group(
              title: '之後連接這個 Wi-Fi，再打開 App 設定',
              children: [
                SetRow('名稱', value: ssid),
                SetRow(
                  '密碼',
                  value: d['key'] as String? ?? '',
                  trailing: Icon(Icons.copy, size: 18, color: Hue.muted),
                  onTap: () => Clipboard.setData(ClipboardData(text: d['key'] as String? ?? '')),
                ),
              ],
            )
          else
            const Group(children: [SetRow('之後用網線連接 LAN 插口，再打開 App 設定')]),
        ],
        action: '完成',
        onAction: () => Navigator.of(context).popUntil((r) => r.isFirst),
      );
    }
    return page('重設路由器', [
      const Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text('路由器會返回首次設定。Wi-Fi、寬頻帳號、端口、裝置規則、訂閱、密碼和所有配對都會清除，已安裝的套件會保留。')),
      Group(children: [FieldRow('路由器密碼', _pw, secret: true)]),
      Group(children: [SetRow('重設所有設定', danger: true, onTap: busy ? null : _reset)]),
    ]);
  }
}

const noticeKinds = {'router': '路由器離線', 'wan': '寬頻斷線', 'vpn': 'VPN 斷線', 'device': '有新裝置連入'};
const pushServices = {'': '關閉', 'bark': 'Bark', 'ntfy': 'ntfy', 'telegram': 'Telegram'};

/// What happened on the router, and where to be told when away.
class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends RouterFormState<NoticesPage> {
  final _target = TextEditingController(), _chat = TextEditingController();
  Json? _j;
  String _service = '';
  Set<String> _kinds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('notices'))));
  }

  void _show(Json j) {
    if (!mounted) return;
    final p = (j['push'] as Map).cast<String, dynamic>();
    setState(() {
      _j = j;
      _service = p['service'] as String? ?? '';
      _chat.text = p['chat'] as String? ?? '';
      _kinds = {...(p['kinds'] as List? ?? const []).cast<String>()};
      _target.clear();
    });
  }

  @override
  void dispose() {
    _target.dispose();
    _chat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = (_j?['push'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final list = jsonList(_j?['notices']);
    final kept = p['set'] == true && p['service'] == _service ? '不變' : null;
    return page(
      '通知',
      [
        Group(
          title: '推送到手機',
          footer: switch (_service) {
            'bark' => '在 Bark App 複製你的推送網址。',
            'ntfy' => '在 ntfy App 訂閱一個自己改的主題名稱，再填在這裏。名稱要難猜。',
            'telegram' => '用 @BotFather 建立機械人取得 Token，並先向它發一個訊息。',
            _ => '不在家時也收得到。',
          },
          children: [
            PickRow('服務', options: pushServices, value: _service, onChanged: (v) => setState(() => _service = v)),
            if (_service == 'bark') FieldRow('網址', _target, hint: kept ?? 'https://api.day.app/…'),
            if (_service == 'ntfy') FieldRow('主題', _target, hint: kept ?? 'my-home-8f3k2'),
            if (_service == 'telegram') ...[FieldRow('Token', _target, hint: kept ?? '123456:ABC…'), FieldRow('Chat ID', _chat, hint: '123456789')],
          ],
        ),
        if (_service.isNotEmpty)
          Group(
            children: [
              for (final k in noticeKinds.entries)
                SwitchRow(k.value, value: _kinds.contains(k.key), onChanged: (v) => setState(() => v ? _kinds.add(k.key) : _kinds.remove(k.key))),
            ],
          ),
        Group(
          title: '記錄',
          trailing: list.isEmpty
              ? null
              : TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          await widget.api.post('notices', {'clear': true});
                          _show(await widget.api.get('notices'));
                        }),
                  child: const Text('清除'),
                ),
          children: [
            if (list.isEmpty) const SetRow('沒有通知'),
            for (final n in list)
              SetRow(
                n['title'] as String? ?? '',
                detail: '${dayClock(DateTime.fromMillisecondsSinceEpoch((n['time'] as num).toInt() * 1000))}  ${n['text'] ?? ''}',
              ),
          ],
        ),
      ],
      loading: _j == null,
      action: '儲存',
      onAction: () => run(
        () async => _show(
          await widget.api.post('notices', {
            'service': _service,
            if (_target.text.trim().isNotEmpty) 'target': _target.text.trim(),
            if (_service == 'telegram') 'chat': _chat.text.trim(),
            'kinds': [..._kinds],
            'test': _service.isNotEmpty,
          }),
        ),
        done: _service.isEmpty ? '已關閉推送' : '已發出一個測試通知',
      ),
    );
  }
}

/// Copies of the settings on this device.
class BackupsPage extends StatefulWidget {
  const BackupsPage({super.key, required this.controller, required this.router});
  final AppController controller;
  final PairedRouter router;

  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends RouterFormState<BackupsPage> {
  List<Map<String, Object?>>? _list;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(_load));
  }

  Future<void> _load() async {
    final l = await widget.controller.routerBackups.list();
    if (mounted) setState(() => _list = l);
  }

  Future<void> _open(Map<String, Object?> b) async {
    final id = b['id']! as String;
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SetRow('還原到「${widget.router.name}」', chevron: false, onTap: () => Navigator.pop(ctx, 'restore')),
            SetRow('刪除備份', danger: true, onTap: () => Navigator.pop(ctx, 'delete')),
          ],
        ),
      ),
    );
    if (what == 'delete') {
      await run(() async {
        await widget.controller.routerBackups.remove(id);
        await _load();
      });
    }
    if (what != 'restore' || !mounted) return;
    if (!await confirm(context, '還原這個備份？', 'Wi-Fi、裝置、規則和端口會換成備份時的設定。', '還原')) return;
    Json? r;
    if (!await run(() async => r = await widget.controller.restoreRouter(widget.router, id)) || !mounted) return;
    if (r!['pending'] is Map) await keepChange(context, widget.controller.routerClient(widget.router), (r!['pending'] as Map).cast());
    if (!mounted) return;
    final skipped = (r!['skipped_ports'] as num? ?? 0).toInt();
    say(skipped == 0 ? '已還原' : '已還原，$skipped 個端口不適用於這個網絡，已略過');
  }

  @override
  Widget build(BuildContext context) => page('備份', [
    Group(
      footer: '備份存在這部裝置，包括 Wi-Fi、裝置、規則、端口、DDNS 和訪客 Wi-Fi。每部路由器最多保留 10 個。',
      children: [
        SetRow(
          '立即備份',
          chevron: false,
          onTap: busy
              ? null
              : () => run(() async {
                  await widget.controller.backupRouter(widget.router);
                  await _load();
                }, done: '已備份'),
        ),
      ],
    ),
    if (_list?.isNotEmpty ?? false)
      Group(
        children: [
          for (final b in _list!)
            SetRow(
              b['name'] as String? ?? 'OpenWrt',
              value: dayClock(DateTime.fromMillisecondsSinceEpoch(b['time']! as int)),
              onTap: busy ? null : () => _open(b),
            ),
        ],
      ),
  ], loading: _list == null);
}

const _fixNames = {'wan': '重新連接寬頻', 'dns': '改用公共 DNS', 'service': '重新啟動 VPN', 'update': '更新訂閱', 'vpn_off': '暫時關閉 VPN', 'vpn_on': '開啟 VPN', 'reboot': '重新啟動路由器'};

/// Finds where the internet stops, and offers to fix it.
class DiagnosePage extends StatefulWidget {
  const DiagnosePage({super.key, required this.api});
  final RouterClient api;

  @override
  State<DiagnosePage> createState() => _DiagnosePageState();
}

class _DiagnosePageState extends RouterFormState<DiagnosePage> {
  Json? _j;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() => run(() async {
    var j = await widget.api.post('diagnose');
    while (mounted && j['state'] == 'running') {
      setState(() => _j = j);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      j = await widget.api.get('diagnose');
    }
    if (mounted) setState(() => _j = j);
  });

  Future<void> _fix(String what) async {
    if (what == 'reboot' && !await confirm(context, '重新啟動路由器？', '網絡會中斷約一分鐘。', '重新啟動')) return;
    if (!await run(() => widget.api.post('fix', {'what': what}))) return;
    if (what == 'reboot') {
      if (mounted) Navigator.pop(context);
      return;
    }
    if (mounted) setState(() => _j = null);
    await Future<void>.delayed(const Duration(seconds: 8));
    if (mounted) await _start();
  }

  @override
  Widget build(BuildContext context) {
    final steps = jsonList(_j?['steps']);
    final v = (_j?['verdict'] as Map?)?.cast<String, dynamic>();
    final t = Theme.of(context).textTheme;
    return page(
      '診斷網絡',
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: v == null
              ? Text(busy ? '正在檢查…' : '未能完成檢查', style: t.titleLarge)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v['title'] as String, style: t.titleLarge?.copyWith(color: v['ok'] == true ? Hue.ok : Hue.coral)),
                    const SizedBox(height: 6),
                    Text(v['text'] as String),
                  ],
                ),
        ),
        if (v != null && (v['fixes'] as List).isNotEmpty)
          Group(children: [for (final f in (v['fixes'] as List).cast<String>()) SetRow(_fixNames[f] ?? f, chevron: false, onTap: busy ? null : () => _fix(f))]),
        if (steps.isNotEmpty)
          Group(
            children: [
              for (final s in steps)
                SetRow(
                  s['name'] as String,
                  value: s['detail'] as String? ?? '',
                  leading: Icon(s['ok'] == true ? Icons.check : Icons.close, size: 20, color: s['ok'] == true ? Hue.ok : Hue.coral),
                ),
            ],
          ),
      ],
      action: '再檢查',
      onAction: _start,
    );
  }
}
