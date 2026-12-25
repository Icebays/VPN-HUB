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
import '../i18n.dart';

Map<String, String> get wanModes => {'dhcp': tr('自動取得 IP'), 'pppoe': tr('寬頻撥號（PPPoE）'), 'static': tr('固定 IP')};

/// What the internet side is doing, in a few words.
String wanText(Json w) {
  if (w['present'] != true) return tr('沒有 WAN 插口');
  if (w['up'] == true) return tr('已連接');
  if (w['link'] != true) return tr('網線未插好');
  return w['proto'] == 'pppoe' ? (w['error'] == 'AUTH_FAILED' ? tr('用戶名或密碼不對') : tr('正在撥號')) : tr('正在取得 IP');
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
    if (!await confirm(context, tr('更改上網方式？'), tr('互聯網會中斷一陣子。Wi-Fi 不受影響，設定不對可以再改。'), tr('更改'))) return;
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
      done: tr('已更改，正在連接'),
      close: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    const ip = TextInputType.numberWithOptions(decimal: true);
    return page(
      tr('寬頻'),
      [
        Group(
          children: [PickRow(tr('上網方式'), options: wanModes, value: _proto, onChanged: (v) => setState(() => _proto = v))],
        ),
        if (_proto == 'pppoe')
          Group(
            title: tr('寬頻商提供的帳號'),
            children: [
              FieldRow(tr('用戶名'), _f['username']!),
              FieldRow(tr('密碼'), _f['password']!, secret: true, hint: _j?['has_password'] == true ? tr('不變') : null),
            ],
          ),
        if (_proto == 'static')
          Group(
            title: tr('寬頻商提供的地址'),
            children: [
              FieldRow(tr('IP 地址'), _f['ipaddr']!, keyboard: ip),
              FieldRow(tr('子網掩碼'), _f['netmask']!, keyboard: ip, hint: '255.255.255.0'),
              FieldRow(tr('閘道'), _f['gateway']!, keyboard: ip),
            ],
          ),
        Group(
          title: 'DNS',
          children: [
            if (_proto != 'static') SwitchRow(tr('自訂 DNS'), value: _dns, onChanged: (v) => setState(() => _dns = v)),
            if (_dns || _proto == 'static') FieldRow('DNS', _f['dns']!, hint: '1.1.1.1, 8.8.8.8'),
          ],
        ),
        Group(
          title: tr('其他'),
          footer: tr('寬頻商沒有要求就不用填。'),
          children: [
            FieldRow('VLAN', _f['vlan']!, keyboard: TextInputType.number, hint: tr('沒有')),
            FieldRow('MTU', _f['mtu']!, keyboard: TextInputType.number, hint: tr('自動')),
            FieldRow(tr('MAC 地址'), _f['mac']!, hint: tr('預設')),
            if (_j?['has_ipv6'] == true) SwitchRow('IPv6', value: _ipv6, onChanged: (v) => setState(() => _ipv6 = v)),
          ],
        ),
      ],
      loading: _j == null,
      action: tr('儲存'),
      onAction: _save,
    );
  }
}

Map<String, String> get serviceTargets => {'none': tr('跟裝置'), 'proxy': tr('經 VPN'), 'direct': tr('不經 VPN'), 'hop': tr('多跳')};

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
  Widget build(BuildContext context) => page(tr('常用服務'), [
    Group(
      footer: tr('「跟裝置」即是按每部裝置的上網方式。'),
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
      return r['kind'] == 'open' ? tr('路由器') : d?.label ?? r['ip'] as String;
    }

    return page(
      tr('端口開放'),
      [
        if (_j?['public'] == false)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(tr('WAN 是內網地址（{}），外面連不進來。請把上層路由器改為橋接，或者向寬頻商申請公網 IP。', [_j?['wan_ip']]), style: TextStyle(color: Hue.amber)),
          ),
        Group(
          footer: _j?['public'] == true ? tr('外面用 {} 加端口連接。', [_j?['wan_ip']]) : null,
          children: [
            if (rules.isEmpty) SetRow(tr('沒有開放端口')),
            for (final r in rules)
              SetRow(
                (r['name'] as String?)?.isNotEmpty == true ? r['name'] as String : '${r['port']}',
                detail:
                    '${protoNames[r['proto']] ?? '${r['proto']}'.toUpperCase()} ${r['port']} → ${to(r)}${r['to_port'] != '' && r['to_port'] != r['port'] ? ':${r['to_port']}' : ''}',
                value: r['enabled'] == true ? null : tr('已關閉'),
                onTap: () => _edit(r),
              ),
          ],
        ),
      ],
      loading: _j == null,
      action: tr('新增'),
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
    if (_kind == 'forward' && _ip.isEmpty) return setState(() => error = tr('請選擇裝置'));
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
      widget.rule == null ? tr('新增端口') : tr('端口'),
      [
        Group(
          children: [
            PickRow(tr('通往'), options: {'forward': tr('一部裝置'), 'open': tr('路由器本身')}, value: _kind, onChanged: (v) => setState(() => _kind = v)),
            if (_kind == 'forward')
              PickRow(
                tr('裝置'),
                options: {
                  for (final d in known) d.ip: '${d.label}  ${d.ip}',
                  if (_ip.isNotEmpty && !known.any((d) => d.ip == _ip)) _ip: _ip,
                  if (_ip.isEmpty) '': tr('選擇'),
                },
                value: _ip,
                onChanged: (v) => setState(() => _ip = v),
              ),
          ],
        ),
        Group(
          footer: tr('可以填範圍，例如 5000-5010。裝置會固定使用現在的 IP。'),
          children: [
            PickRow(tr('協議'), options: protoNames, value: _proto, onChanged: (v) => setState(() => _proto = v)),
            FieldRow(tr('外部端口'), _port, keyboard: TextInputType.datetime, hint: '8080'),
            if (_kind == 'forward') FieldRow(tr('裝置端口'), _to, keyboard: TextInputType.datetime, hint: tr('相同')),
          ],
        ),
        Group(
          children: [
            FieldRow(tr('名稱'), _name, hint: tr('選填'), maxLength: 20),
            SwitchRow(tr('開啟'), value: _on, onChanged: (v) => setState(() => _on = v)),
          ],
        ),
        if (widget.rule != null)
          Group(
            children: [
              SetRow(tr('刪除'), danger: true, onTap: busy ? null : () => _send({'delete': r['id']})),
            ],
          ),
      ],
      action: tr('儲存'),
      onAction: _save,
    );
  }
}

Map<String, String> get ddnsProviders => {
  'cloudflare': 'Cloudflare',
  'duckdns': 'DuckDNS',
  'dynv6': 'dynv6',
  'noip': 'No-IP',
  'dynu': 'Dynu',
  'dnspod': 'DNSPod',
  'aliyun': tr('阿里雲'),
  'dyndns2': 'DynDNS2',
  'custom': tr('自訂網址'),
};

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
    final ali = _provider == 'aliyun';
    final user = ali || const ['noip', 'dynu', 'dyndns2'].contains(_provider);
    final at = (j['updated_at'] as num? ?? 0).toInt();
    final err = j['error'] as String? ?? '';
    return page(
      'DDNS',
      [
        Group(
          children: [SwitchRow(tr('開啟'), value: _on, onChanged: (v) => setState(() => _on = v))],
        ),
        Group(
          children: [
            PickRow(tr('服務商'), options: ddnsProviders, value: _provider, onChanged: (v) => setState(() => _provider = v)),
            if (_provider == 'custom')
              FieldRow(tr('更新網址'), _f['url']!, hint: 'https://…{ip}')
            else ...[
              FieldRow(tr('網域'), _f['domain']!, hint: 'home.example.com'),
              if (_provider == 'dyndns2') FieldRow(tr('伺服器'), _f['server']!),
              if (user) ...[
                FieldRow(ali ? 'AccessKey ID' : tr('用戶名'), _f['username']!),
                FieldRow(ali ? 'AccessKey Secret' : tr('密碼'), _f['password']!, secret: true, hint: j['has_password'] == true ? tr('不變') : null),
              ] else ...[
                if (_provider == 'cloudflare') const CloudflareTokenLink(),
                FieldRow(_provider == 'dnspod' ? 'ID,Token' : 'Token', _f['token']!, secret: true, hint: j['has_token'] == true ? tr('不變') : null),
              ],
            ],
            SwitchRow('IPv6', value: _v6, onChanged: (v) => setState(() => _v6 = v)),
          ],
        ),
        if (j['enabled'] == true)
          Group(
            title: tr('狀態'),
            children: [
              SetRow(tr('現在的 IP'), value: (j['ipv4'] as String?)?.isNotEmpty == true ? j['ipv4'] as String : tr('未知')),
              if (at > 0) SetRow(tr('上次更新'), value: dayClock(DateTime.fromMillisecondsSinceEpoch(at * 1000))),
              if (err.isNotEmpty) SetRow(tr('錯誤'), value: err, valueColor: Hue.coral),
            ],
          ),
      ],
      loading: _j == null,
      action: tr('儲存'),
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
      }, done: _on ? tr('DDNS 已開啟') : tr('已儲存')),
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
      if (link.trim().isEmpty) throw RouterException(tr('請貼上連結'));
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
      if (j['state'] != 'done') throw RouterException((j['error'] as String?)?.isNotEmpty == true ? j['error'] as String : tr('導入未完成，請稍後再看'));
    },
    done: tr('路由器已換用新訂閱'),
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
      tr('訂閱'),
      [
        if (busy) Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0), child: Text(tr('路由器正在下載並測試，約半分鐘。'))),
        if (profiles.isNotEmpty)
          Group(
            title: tr('這部裝置的訂閱'),
            children: [
              for (final p in profiles) SetRow(p.name, detail: Uri.tryParse(p.subUrl)?.host, onTap: busy ? null : () => _import(widget.controller.linkOf(p))),
            ],
          ),
        Group(
          title: tr('連結'),
          footer: tr('新訂閱用不到的話，路由器會還原舊的。'),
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
            SetRow(tr('貼上'), chevron: false, onTap: busy ? null : () async => _link.text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? ''),
            if (Plat.mobile) SetRow(tr('掃描二維碼'), onTap: busy ? null : _scan),
          ],
        ),
      ],
      action: tr('導入'),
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
    tr('路由器密碼'),
    [
      Group(children: [FieldRow(tr('現在的密碼'), _old, secret: true)]),
      Group(footer: tr('最少 6 個字。登入路由器網頁和 SSH 也是用這個密碼。'), children: [FieldRow(tr('新密碼'), _new, secret: true), FieldRow(tr('再輸入一次'), _again, secret: true)]),
    ],
    action: tr('更改'),
    onAction: () => run(
      () async {
        if (_new.text.length < 6) throw RouterException(tr('新密碼最少 6 個字'));
        if (_new.text != _again.text) throw RouterException(tr('兩次輸入的密碼不同'));
        await widget.api.post('password', {'password': _old.text, 'new': _new.text});
      },
      done: tr('路由器密碼已更改'),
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
    if (_pw.text.isEmpty) return setState(() => error = tr('請輸入路由器密碼'));
    if (!await confirm(context, tr('重設「{}」？', [widget.router.name]), tr('所有設定會清除，不能復原。'), tr('重設'), danger: true)) return;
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
        tr('重設路由器'),
        [
          Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text(tr('路由器正在重新啟動，約一分鐘。'))),
          if (ssid.isNotEmpty)
            Group(
              title: tr('之後連接這個 Wi-Fi，再打開 App 設定'),
              children: [
                SetRow(tr('名稱'), value: ssid),
                SetRow(
                  tr('密碼'),
                  value: d['key'] as String? ?? '',
                  trailing: Icon(Icons.copy, size: 18, color: Hue.muted),
                  onTap: () => Clipboard.setData(ClipboardData(text: d['key'] as String? ?? '')),
                ),
              ],
            )
          else
            Group(children: [SetRow(tr('之後用網線連接 LAN 插口，再打開 App 設定'))]),
        ],
        action: tr('完成'),
        onAction: () => Navigator.of(context).popUntil((r) => r.isFirst),
      );
    }
    return page(tr('重設路由器'), [
      Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text(tr('路由器會返回首次設定。Wi-Fi、寬頻帳號、端口、裝置規則、訂閱、密碼和所有配對都會清除，已安裝的套件會保留。'))),
      Group(children: [FieldRow(tr('路由器密碼'), _pw, secret: true)]),
      Group(children: [SetRow(tr('重設所有設定'), danger: true, onTap: busy ? null : _reset)]),
    ]);
  }
}

Map<String, String> get noticeKinds => {'router': tr('路由器離線'), 'wan': tr('寬頻斷線'), 'vpn': tr('VPN 斷線'), 'device': tr('有新裝置連入')};
Map<String, String> get pushServices => {'': tr('關閉'), 'bark': 'Bark', 'ntfy': 'ntfy', 'telegram': 'Telegram'};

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
    final kept = p['set'] == true && p['service'] == _service ? tr('不變') : null;
    return page(
      tr('通知'),
      [
        Group(
          title: tr('推送到手機'),
          footer: switch (_service) {
            'bark' => tr('在 Bark App 複製你的推送網址。'),
            'ntfy' => tr('在 ntfy App 訂閱一個自己改的主題名稱，再填在這裏。名稱要難猜。'),
            'telegram' => tr('用 @BotFather 建立機械人取得 Token，並先向它發一個訊息。'),
            _ => tr('不在家時也收得到。'),
          },
          children: [
            PickRow(tr('服務'), options: pushServices, value: _service, onChanged: (v) => setState(() => _service = v)),
            if (_service == 'bark') FieldRow(tr('網址'), _target, hint: kept ?? 'https://api.day.app/…'),
            if (_service == 'ntfy') FieldRow(tr('主題'), _target, hint: kept ?? 'my-home-8f3k2'),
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
          title: tr('記錄'),
          trailing: list.isEmpty
              ? null
              : TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          await widget.api.post('notices', {'clear': true});
                          _show(await widget.api.get('notices'));
                        }),
                  child: Text(tr('清除')),
                ),
          children: [
            if (list.isEmpty) SetRow(tr('沒有通知')),
            for (final n in list)
              SetRow(
                n['title'] as String? ?? '',
                detail: '${dayClock(DateTime.fromMillisecondsSinceEpoch((n['time'] as num).toInt() * 1000))}  ${n['text'] ?? ''}',
              ),
          ],
        ),
      ],
      loading: _j == null,
      action: tr('儲存'),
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
        done: _service.isEmpty ? tr('已關閉推送') : tr('已發出一個測試通知'),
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
            SetRow(tr('還原到「{}」', [widget.router.name]), chevron: false, onTap: () => Navigator.pop(ctx, 'restore')),
            SetRow(tr('刪除備份'), danger: true, onTap: () => Navigator.pop(ctx, 'delete')),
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
    if (!await confirm(context, tr('還原這個備份？'), tr('Wi-Fi、裝置、規則和端口會換成備份時的設定。'), tr('還原'))) return;
    Json? r;
    if (!await run(() async => r = await widget.controller.restoreRouter(widget.router, id)) || !mounted) return;
    if (r!['pending'] is Map) await keepChange(context, widget.controller.routerClient(widget.router), (r!['pending'] as Map).cast());
    if (!mounted) return;
    final skipped = (r!['skipped_ports'] as num? ?? 0).toInt();
    say(skipped == 0 ? tr('已還原') : tr('已還原，{} 個端口不適用於這個網絡，已略過', [skipped]));
  }

  @override
  Widget build(BuildContext context) => page(tr('備份'), [
    Group(
      footer: tr('備份存在這部裝置，包括 Wi-Fi、裝置、規則、端口、DDNS 和訪客 Wi-Fi。每部路由器最多保留 10 個。'),
      children: [
        SetRow(
          tr('立即備份'),
          chevron: false,
          onTap: busy
              ? null
              : () => run(() async {
                  await widget.controller.backupRouter(widget.router);
                  await _load();
                }, done: tr('已備份')),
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

Map<String, String> get _fixNames => {
  'wan': tr('重新連接寬頻'),
  'dns': tr('改用公共 DNS'),
  'service': tr('重新啟動 VPN'),
  'update': tr('更新訂閱'),
  'vpn_off': tr('暫時關閉 VPN'),
  'vpn_on': tr('開啟 VPN'),
  'reboot': tr('重新啟動路由器'),
};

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
    if (what == 'reboot' && !await confirm(context, tr('重新啟動路由器？'), tr('網絡會中斷約一分鐘。'), tr('重新啟動'))) return;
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
      tr('診斷網絡'),
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: v == null
              ? Text(busy ? tr('正在檢查…') : tr('未能完成檢查'), style: t.titleLarge)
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
      action: tr('再檢查'),
      onAction: _start,
    );
  }
}
