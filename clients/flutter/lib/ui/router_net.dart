import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../router_client.dart';
import 'router_rules.dart';
import 'router_wifi.dart';
import 'settings_kit.dart';

/// The home network: the router's own address, what it hands out (DHCP) and
/// the devices that always get the same one.
class LanPage extends StatefulWidget {
  const LanPage({super.key, required this.api, required this.devices});
  final RouterClient api;
  final List<LanDevice> devices;

  @override
  State<LanPage> createState() => _LanPageState();
}

class _LanPageState extends RouterFormState<LanPage> {
  static const _masks = ['255.255.255.0', '255.255.254.0', '255.255.252.0', '255.255.248.0', '255.255.240.0', '255.255.0.0', '255.255.255.128'];
  final _f = {
    for (final k in ['ip', 'start', 'end', 'gateway', 'dns']) k: TextEditingController(),
  };
  Json? _j;
  String _mask = _masks.first;
  bool _dhcp = true;
  int _lease = 720;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(_load));
  }

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Json get _d => (_j!['dhcp'] as Map).cast<String, dynamic>();

  /// The fields as the router has them.
  Map<String, String> get _was => {
    'ip': _j!['ip'] as String,
    for (final k in ['start', 'end', 'gateway']) k: _d[k] as String? ?? '',
    'dns': (_d['dns'] as List? ?? const []).join(', '),
  };

  Future<void> _load() async {
    final j = await widget.api.get('lan_net');
    if (!mounted) return;
    setState(() {
      _j = j;
      _mask = j['netmask'] as String;
      _dhcp = _d['enabled'] == true;
      _lease = (_d['lease'] as num).toInt();
      for (final e in _was.entries) {
        _f[e.key]!.text = e.value;
      }
    });
  }

  Future<void> _save() async {
    final was = _was, ip = _f['ip']!.text.trim(), moves = ip != was['ip'] || _mask != _j!['netmask'];
    if (moves && !await confirm(context, tr('更改內網 IP？'), tr('所有裝置會斷線約半分鐘，再重新取得地址。固定 IP 和開放的端口會一齊搬。'), tr('更改'))) return;
    if (!mounted) return;
    if (!moves && !_dhcp && _d['enabled'] == true) {
      if (!await confirm(context, tr('關閉 DHCP？'), tr('新連接的裝置不會再自動取得地址。除非有另一部路由器負責，否則不要關閉。'), tr('關閉'), danger: true)) return;
    }
    // What was left alone stays out: on a new network the router works it out.
    final dhcp = <String, Object?>{
      if (_dhcp != (_d['enabled'] == true)) 'enabled': _dhcp,
      if (_lease != _d['lease']) 'lease': _lease,
      for (final k in ['start', 'end', 'gateway', 'dns'])
        if (_f[k]!.text.trim() != was[k]) k: _f[k]!.text.trim(),
    };
    Json? j;
    final ok = await run(
      () async => j = await widget.api.post('lan_net', {
        if (moves) ...{'ip': ip, 'netmask': _mask},
        if (dhcp.isNotEmpty) 'dhcp': dhcp,
      }),
    );
    if (!ok || !mounted) return;
    if (j!['pending'] is Map) {
      if (!await keepChange(context, widget.api, (j!['pending'] as Map).cast(), address: ip) || !mounted) return;
    }
    if (await run(_load)) say(moves ? tr('內網 IP 已改為 {}', [ip]) : tr('已儲存，裝置重新連接後生效'));
  }

  Future<void> _fixed([Json? host]) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _FixedIpPage(api: widget.api, devices: widget.devices, taken: {for (final h in jsonList(_j!['hosts'])) h['mac'] as String}, host: host),
      ),
    );
    if (done == true && mounted) await run(_load);
  }

  @override
  Widget build(BuildContext context) {
    const ip = TextInputType.numberWithOptions(decimal: true);
    return page(
      tr('內網'),
      _j == null
          ? const []
          : [
              Group(
                title: tr('內網 IP'),
                footer: tr('這是路由器網頁的地址。和寬頻機用同一個網段的話就要更改，例如 192.168.8.1。'),
                children: [
                  FieldRow(tr('IP 地址'), _f['ip']!, keyboard: ip),
                  PickRow(
                    tr('子網掩碼'),
                    options: {
                      for (final m in {..._masks, _mask}) m: m,
                    },
                    value: _mask,
                    onChanged: (v) => setState(() => _mask = v),
                  ),
                  SetRow(tr('MAC 地址'), value: (_j!['mac'] as String? ?? '').toUpperCase()),
                ],
              ),
              Group(
                title: 'DHCP',
                footer: _dhcp ? tr('閘道和 DNS 留空就是用路由器。改用其他 DNS，分流會不準確。') : null,
                children: [
                  SwitchRow(tr('自動派 IP 給裝置'), value: _dhcp, onChanged: (v) => setState(() => _dhcp = v)),
                  if (_dhcp) ...[
                    FieldRow(tr('開始地址'), _f['start']!, keyboard: ip),
                    FieldRow(tr('結束地址'), _f['end']!, keyboard: ip),
                    PickRow(
                      tr('租期'),
                      options: {
                        60: tr('1 小時'),
                        120: tr('2 小時'),
                        720: tr('12 小時'),
                        1440: tr('1 日'),
                        10080: tr('7 日'),
                        if (!const {60, 120, 720, 1440, 10080}.contains(_lease)) _lease: tr('{} 分鐘', [_lease]),
                      },
                      value: _lease,
                      onChanged: (v) => setState(() => _lease = v),
                    ),
                    FieldRow(tr('閘道'), _f['gateway']!, keyboard: ip, hint: tr('路由器')),
                    FieldRow('DNS', _f['dns']!, hint: tr('路由器')),
                  ],
                ],
              ),
              Group(
                title: tr('固定 IP'),
                footer: tr('這些裝置每次都拿到同一個地址。'),
                children: [
                  for (final h in jsonList(_j!['hosts']))
                    SetRow(
                      (h['name'] as String?)?.isNotEmpty == true ? h['name'] as String : (h['mac'] as String).toUpperCase(),
                      detail: (h['mac'] as String).toUpperCase(),
                      value: h['ip'] as String,
                      onTap: busy ? null : () => _fixed(h),
                    ),
                  SetRow(tr('加入固定 IP'), onTap: busy ? null : _fixed),
                ],
              ),
            ],
      loading: _j == null,
      action: tr('儲存'),
      onAction: _save,
    );
  }
}

class _FixedIpPage extends StatefulWidget {
  const _FixedIpPage({required this.api, required this.devices, required this.taken, this.host});
  final RouterClient api;
  final List<LanDevice> devices;
  final Set<String> taken;
  final Json? host;

  @override
  State<_FixedIpPage> createState() => _FixedIpPageState();
}

class _FixedIpPageState extends RouterFormState<_FixedIpPage> {
  late final _free = [
    for (final d in widget.devices)
      if (!widget.taken.contains(d.mac)) d,
  ];
  late String _mac = widget.host?['mac'] as String? ?? _free.firstOrNull?.mac ?? '';
  late final _other = TextEditingController();
  late final _ip = TextEditingController(text: widget.host?['ip'] as String? ?? _free.firstOrNull?.ip ?? '');

  @override
  void dispose() {
    _other.dispose();
    _ip.dispose();
    super.dispose();
  }

  Future<void> _send(String ip) => run(() async {
    await widget.api.post('device_net', {'mac': _mac.isEmpty ? _other.text.trim() : _mac, 'fixed_ip': ip});
  }, close: true);

  @override
  Widget build(BuildContext context) => page(
    widget.host == null ? tr('加入固定 IP') : tr('固定 IP'),
    [
      Group(
        children: [
          if (widget.host != null)
            SetRow(tr('裝置'), value: (widget.host!['name'] as String?)?.isNotEmpty == true ? widget.host!['name'] as String : _mac.toUpperCase())
          else
            PickRow(
              tr('裝置'),
              options: {for (final d in _free) d.mac: d.label, '': tr('其他裝置')},
              value: _mac,
              onChanged: (v) => setState(() {
                _mac = v;
                _ip.text = _free.where((d) => d.mac == v).firstOrNull?.ip ?? '';
              }),
            ),
          if (_mac.isEmpty) FieldRow(tr('MAC 地址'), _other, hint: 'AA:BB:CC:DD:EE:FF'),
          FieldRow(tr('IP 地址'), _ip, keyboard: const TextInputType.numberWithOptions(decimal: true)),
        ],
      ),
      if (widget.host != null) Group(children: [SetRow(tr('刪除'), danger: true, onTap: busy ? null : () => _send(''))]),
    ],
    action: tr('儲存'),
    onAction: () => _ip.text.trim().isEmpty ? setState(() => error = tr('請填寫 IP 地址')) : _send(_ip.text.trim()),
  );
}

/// Every port to one device (DMZ), and ports devices open by themselves
/// (UPnP): below the port rules.
class DmzUpnp extends StatefulWidget {
  const DmzUpnp({super.key, required this.api, required this.devices, required this.dmz, required this.run});
  final RouterClient api;
  final List<LanDevice> devices;

  /// Null on a router that is a server: its ports are its own.
  final Json? dmz;
  final Future<bool> Function(Future<void> Function() f) run;

  @override
  State<DmzUpnp> createState() => _DmzUpnpState();
}

class _DmzUpnpState extends State<DmzUpnp> {
  late String _ip = widget.dmz?['enabled'] == true ? widget.dmz!['ip'] as String : '';
  Json? _u;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _show(Json u) {
    if (!mounted) return;
    setState(() => _u = u);
    _wait?.cancel();
    if (u['install'] == 'running') _wait = Timer(const Duration(seconds: 3), _load);
  }

  /// A router before 3.8 has none.
  Future<void> _load() async {
    try {
      _show(await widget.api.get('upnp'));
    } catch (_) {
      if (_u != null && mounted) _wait = Timer(const Duration(seconds: 3), _load);
    }
  }

  Future<void> _dmz(String ip) async {
    if (ip.isNotEmpty && !await confirm(context, tr('開啟 DMZ？'), tr('外面可以連到這部裝置的每一個端口。裝置自己要有防火牆。'), tr('開啟'))) return;
    final mac = widget.devices.where((d) => d.ip == ip).firstOrNull?.mac;
    if (await widget.run(() => widget.api.post('dmz', {'enabled': ip.isNotEmpty, 'ip': ip, 'mac': ?mac})) && mounted) setState(() => _ip = ip);
  }

  @override
  Widget build(BuildContext context) {
    final u = _u, busy = u?['install'] == 'running';
    String who(String ip) => widget.devices.where((d) => d.ip == ip).firstOrNull?.label ?? ip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.dmz != null)
          Group(
            title: 'DMZ',
            footer: tr('其他所有端口都交給這部裝置。遊戲機連線有問題時可以試，用完就關閉。'),
            children: [
              PickRow(
                tr('裝置'),
                options: {
                  '': tr('關閉'),
                  for (final d in widget.devices)
                    if (d.ip.isNotEmpty) d.ip: '${d.label}  ${d.ip}',
                  if (_ip.isNotEmpty) _ip: '${who(_ip)}  $_ip',
                },
                value: _ip,
                onChanged: _dmz,
              ),
            ],
          ),
        if (u != null)
          Group(
            title: 'UPnP',
            footer: u['install'] == 'failed' ? trAny(u['error'] as String) : tr('遊戲機和下載軟件可以自己開放需要的端口。'),
            children: [
              SwitchRow(
                tr('開啟'),
                detail: busy
                    ? tr('正在安裝')
                    : u['installed'] == true
                    ? null
                    : tr('第一次開啟要下載一個小程式'),
                value: u['enabled'] == true || busy,
                onChanged: busy ? null : (v) => unawaited(widget.run(() async => _show(await widget.api.post('upnp', {'enabled': v})))),
              ),
              for (final p in jsonList(u['ports']))
                SetRow(who(p['ip'] as String), detail: p['name'] as String?, value: '${'${p['proto']}'.toUpperCase()} ${p['port']}'),
            ],
          ),
      ],
    );
  }
}

/// Static routes, to a network behind another router at home.
class RoutesPage extends StatefulWidget {
  const RoutesPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends RouterFormState<RoutesPage> {
  Json? _j;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => run(() async {
        final j = await widget.api.get('routes');
        if (mounted) setState(() => _j = j);
      }),
    );
  }

  Future<void> _edit([Json? r]) async {
    final j = await Navigator.of(context).push<Json>(
      MaterialPageRoute(
        builder: (_) => _RoutePage(api: widget.api, route: r),
      ),
    );
    if (j != null && mounted) setState(() => _j = j);
  }

  @override
  Widget build(BuildContext context) {
    final routes = jsonList(_j?['routes']);
    return page(
      tr('靜態路由'),
      [
        Group(
          footer: tr('屋企有另一部路由器，後面還有一個網絡，就在這裏設定怎樣去。去這些網絡不會經 VPN。'),
          children: [
            if (routes.isEmpty) SetRow(tr('沒有靜態路由')),
            for (final r in routes)
              SetRow(
                r['target'] as String,
                detail: tr('經 {}', [(r['gateway'] as String).isEmpty ? r['via'] : r['gateway']]),
                value: r['enabled'] == true ? null : tr('已關閉'),
                onTap: r['managed'] == true ? () => _edit(r) : null,
              ),
          ],
        ),
        Group(
          title: tr('路由表'),
          children: [
            for (final r in jsonList(_j?['table']))
              SetRow(
                r['target'] == 'default' ? tr('所有其他地址') : r['target'] as String,
                detail: (r['gateway'] as String).isEmpty ? tr('直接連接') : r['gateway'] as String,
                value: r['dev'] as String,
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

class _RoutePage extends StatefulWidget {
  const _RoutePage({required this.api, this.route});
  final RouterClient api;
  final Json? route;

  @override
  State<_RoutePage> createState() => _RoutePageState();
}

class _RoutePageState extends RouterFormState<_RoutePage> {
  late final _target = TextEditingController(text: widget.route?['target'] as String? ?? '');
  late final _gateway = TextEditingController(text: widget.route?['gateway'] as String? ?? '');
  late bool _on = widget.route?['enabled'] != false;

  @override
  void dispose() {
    _target.dispose();
    _gateway.dispose();
    super.dispose();
  }

  Future<void> _send(Json body) async {
    Json? j;
    if (await run(() async => j = await widget.api.post('routes', body)) && mounted) Navigator.pop(context, j);
  }

  @override
  Widget build(BuildContext context) => page(
    widget.route == null ? tr('新增路由') : tr('路由'),
    [
      Group(
        footer: tr('閘道是另一部路由器在這個網絡的 IP。'),
        children: [
          FieldRow(tr('目的網絡'), _target, keyboard: TextInputType.datetime, hint: '10.0.5.0/24'),
          FieldRow(tr('閘道'), _gateway, keyboard: const TextInputType.numberWithOptions(decimal: true), hint: '192.168.1.2'),
          SwitchRow(tr('開啟'), value: _on, onChanged: (v) => setState(() => _on = v)),
        ],
      ),
      if (widget.route != null)
        Group(
          children: [
            SetRow(tr('刪除'), danger: true, onTap: busy ? null : () => _send({'delete': widget.route!['id']})),
          ],
        ),
    ],
    action: tr('儲存'),
    onAction: () => _send({'id': ?widget.route?['id'], 'target': _target.text.trim(), 'gateway': _gateway.text.trim(), 'enabled': _on}),
  );
}

/// Time zones by their IANA name, as the router lists them.
Map<String, String> get zoneNames => {
  'Asia/Hong_Kong': tr('香港'),
  'Asia/Shanghai': tr('北京、上海'),
  'Asia/Taipei': tr('台北'),
  'Asia/Macau': tr('澳門'),
  'Asia/Singapore': tr('新加坡'),
  'Asia/Kuala_Lumpur': tr('吉隆坡'),
  'Asia/Tokyo': tr('東京'),
  'Asia/Seoul': tr('首爾'),
  'Asia/Bangkok': tr('曼谷'),
  'Europe/London': tr('倫敦'),
  'Europe/Paris': tr('巴黎'),
  'Europe/Berlin': tr('柏林'),
  'America/New_York': tr('紐約'),
  'America/Los_Angeles': tr('洛杉磯'),
  'America/Toronto': tr('多倫多'),
  'America/Vancouver': tr('溫哥華'),
  'Australia/Sydney': tr('悉尼'),
};

/// The clock, a restart at night, and the lights.
class ClockPage extends StatefulWidget {
  const ClockPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends RouterFormState<ClockPage> {
  Json? _j;
  final _name = TextEditingController();
  String _zone = 'UTC', _time = '04:30';
  bool _ntp = true, _reboot = false, _leds = true;
  Set<int> _days = {1};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run(() async => _show(await widget.api.get('sys'))));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _show(Json j) {
    if (!mounted) return;
    final r = (j['reboot'] as Map).cast<String, dynamic>();
    setState(() {
      _j = j;
      _name.text = j['name'] as String;
      _zone = (j['zone'] as String).replaceAll(' ', '_');
      _ntp = j['ntp'] == true;
      _reboot = r['enabled'] == true;
      _time = r['time'] as String;
      final days = {for (final d in r['days'] as List) (d as num).toInt()};
      if (days.isNotEmpty) _days = days;
      _leds = (j['leds'] as Map)['on'] == true;
    });
  }

  Future<void> _save() async {
    if (_reboot && _days.isEmpty) return setState(() => error = tr('請最少選一日'));
    final zones = (_j!['zones'] as List).cast<String>();
    await run(
      () async => _show(
        await widget.api.post('sys', {
          if (_name.text.trim() != _j!['name']) 'name': _name.text.trim(),
          if (zones.contains(_zone)) 'zone': _zone,
          'ntp': _ntp,
          'reboot': {
            'enabled': _reboot,
            'time': _time,
            'days': [..._days]..sort(),
          },
          if ((_j!['leds'] as Map)['supported'] == true) 'leds': _leds,
        }),
      ),
      done: tr('已儲存'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    return page(
      tr('時間和定時重啟'),
      j == null
          ? const []
          : [
              Group(
                title: tr('時間'),
                footer: tr('定時重啟、裝置定時斷網和用量都跟這個時間。'),
                children: [
                  SetRow(tr('路由器時間'), value: (j['time'] as String).substring(0, 16)),
                  PickRow(
                    tr('時區'),
                    options: {
                      for (final z in {_zone, ...(j['zones'] as List).cast<String>()}) z: zoneNames[z] ?? z,
                    },
                    value: _zone,
                    onChanged: (v) => setState(() => _zone = v),
                  ),
                  SwitchRow(tr('自動對時'), value: _ntp, onChanged: (v) => setState(() => _ntp = v)),
                  SetRow(
                    tr('用這部裝置的時間'),
                    chevron: false,
                    onTap: busy
                        ? null
                        : () => run(() async => _show(await widget.api.post('sys', {'now': DateTime.now().millisecondsSinceEpoch ~/ 1000})), done: tr('時間已更新')),
                  ),
                ],
              ),
              Group(
                footer: tr('每星期重新啟動一次可以清理記憶體。期間斷網約兩分鐘。'),
                children: [
                  SwitchRow(tr('定時重新啟動'), value: _reboot, onChanged: (v) => setState(() => _reboot = v)),
                  if (_reboot) ...[
                    SetRow(
                      tr('時間'),
                      value: _time,
                      onTap: () async {
                        final v = await pickClock(context, _time);
                        if (v != null && mounted) setState(() => _time = v);
                      },
                    ),
                    DaysRow(days: _days, onTap: (i) => setState(() => _days.contains(i) ? _days.remove(i) : _days.add(i))),
                  ],
                ],
              ),
              Group(
                title: tr('路由器'),
                footer: tr('名稱只可以用英文字母、數字和連字號。'),
                children: [
                  FieldRow(tr('名稱'), _name, maxLength: 63),
                  if ((j['leds'] as Map)['supported'] == true) SwitchRow(tr('指示燈'), value: _leds, onChanged: (v) => setState(() => _leds = v)),
                ],
              ),
            ],
      loading: j == null,
      action: tr('儲存'),
      onAction: _save,
    );
  }
}

/// The router's own log, newest first.
class LogPage extends StatefulWidget {
  const LogPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends RouterFormState<LogPage> {
  List<String>? _lines;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => run(() async {
        final j = await widget.api.get('log');
        if (mounted) setState(() => _lines = (j['lines'] as List).cast<String>());
      }),
    );
  }

  @override
  Widget build(BuildContext context) => page(
    tr('系統日誌'),
    [const SizedBox(height: 16), SelectableText(_lines?.join('\n') ?? '', style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.5))],
    loading: _lines == null,
    action: tr('複製'),
    onAction: () {
      unawaited(Clipboard.setData(ClipboardData(text: _lines!.join('\n'))));
      say(tr('已複製'));
    },
  );
}
