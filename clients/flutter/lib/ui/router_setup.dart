import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';
import '../router_client.dart';
import 'plat.dart';
import 'router_more.dart';
import 'router_page.dart';
import 'router_wifi.dart';
import 'scan_page.dart';
import 'settings_kit.dart';
import 'theme.dart';
import '../i18n.dart';

/// First-time setup of a router (new, or reset): internet, Wi-Fi, its
/// password, the VPN. The same steps as the page the router shows by
/// itself on its setup Wi-Fi.
class RouterSetupPage extends StatefulWidget {
  const RouterSetupPage({super.key, required this.controller, required this.router});
  final AppController controller;
  final PairedRouter router;

  @override
  State<RouterSetupPage> createState() => _RouterSetupPageState();
}

class _RouterSetupPageState extends RouterFormState<RouterSetupPage> {
  late final RouterClient _api = widget.controller.routerClient(widget.router);
  final _f = {
    for (final k in ['username', 'password', 'ipaddr', 'netmask', 'gateway', 'dns', 'router', 'link']) k: TextEditingController(),
  };
  Json? _j;
  Timer? _poll;
  int _step = 0;
  String _proto = 'dhcp';
  List<WifiBand> _bands = const [];
  bool _together = true;
  DeviceMode _mode = DeviceMode.split;
  Profile? _profile;

  bool get _wifi => _j?['wifi'] == true;
  bool get _up => (_j?['wan'] as Map?)?['up'] == true;

  @override
  void initState() {
    super.initState();
    _f['netmask']!.text = '255.255.255.0';
    _profile = widget.controller.active;
    WidgetsBinding.instance.addPostFrameCallback((_) => run(_load));
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_step == 0 && !busy) _load().ignore();
      if (_step == 4) unawaited(_back());
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    for (final c in _f.values) {
      c.dispose();
    }
    for (final b in _bands) {
      b.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final j = await _api.get('setup');
    if (!mounted || j['setup'] != true) return;
    if (_bands.isEmpty) _bands = [for (final r in jsonList(j['radios'])) WifiBand(r)];
    setState(() => _j = j);
  }

  /// Set up, and this device is on the router's new network.
  Future<void> _back() async {
    await widget.controller.scanRouter();
    final r = widget.controller.lanRouter;
    if (!mounted || r?.id != widget.router.id || r!.setup) return;
    _poll?.cancel();
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RouterPage(controller: widget.controller, router: widget.router),
      ),
    );
  }

  String _v(String k) => _f[k]!.text.trim();

  /// The names the router will show, one for each when they differ.
  List<WifiBand> get _names {
    final on = _bands.where((b) => b.enabled).toList();
    return _together ? _bands.take(1).toList() : on;
  }

  String? _wifiError() {
    if (!_bands.any((b) => b.enabled)) return tr('要最少開啟一個 Wi-Fi 頻段');
    for (final b in _names) {
      if (b.ssid.text.trim().isEmpty) return tr('請輸入 Wi-Fi 名稱');
      if (utf8.encode(b.ssid.text.trim()).length > 32) return tr('名稱太長，最多 32 個英文字母或 10 個中文字');
      if (!RegExp(r'^[ -~]{8,63}$').hasMatch(b.key.text)) return tr('密碼要 8 至 63 個英文字母、數字或符號');
    }
    return null;
  }

  void _go(int step) => setState(() {
    error = null;
    _step = step == 1 && !_wifi ? (step > _step ? 2 : 0) : step;
  });

  Future<void> _next() async {
    switch (_step) {
      case 0:
        _go(1);
      case 1:
        if (_wifiError() case final e?) return setState(() => error = e);
        _go(2);
      case 2:
        final keep = _f['router']!.text.isEmpty && _j?['password_set'] == true;
        if (!keep && !RegExp(r'^[ -~]{6,100}$').hasMatch(_f['router']!.text)) return setState(() => error = tr('密碼要最少 6 個英文字母、數字或符號'));
        _go(3);
      case 3:
        await run(() async {
          final p = _profile;
          await _api.post('setup_finish', {
            if (_wifi) 'radios': WifiBands.toJson(_bands, _together),
            'password': _f['router']!.text,
            'link': _j?['configured'] == true ? '' : (p != null ? await widget.controller.linkOf(p) : _v('link')),
            'default_mode': _mode.name,
            'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
          });
          if (mounted) setState(() => _step = 4);
        });
      default:
        Navigator.pop(context);
    }
  }

  Future<void> _connect() => run(
    () => _api.post('setup_wan', {
      'proto': _proto,
      for (final k in ['username', 'ipaddr', 'netmask', 'gateway', 'dns']) k: _v(k),
      'password': _f['password']!.text,
    }),
    done: tr('正在連接'),
  );

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (text != null) setState(() => _f['link']!.text = text);
  }

  @override
  Widget build(BuildContext context) {
    final titles = [tr('連接寬頻'), tr('設定 Wi-Fi'), tr('路由器密碼'), tr('加入 VPN'), tr('設定完成')];
    return PopScope(
      canPop: _step == 0 || _step == 4,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) _go(_step - 1);
      },
      child: page(
        titles[_step],
        [
          switch (_step) {
            0 => _wan(),
            1 => WifiBands(bands: _bands, together: _together, onTogether: (v) => setState(() => _together = v), footer: tr('密碼最少 8 個字。')),
            2 => Group(
              footer: _j?['password_set'] == true ? tr('已經有密碼。留空就保留現在的密碼。') : tr('用來登入路由器和重設設定，不是 Wi-Fi 密碼。最少 6 個字。'),
              children: [FieldRow(tr('路由器密碼'), _f['router']!)],
            ),
            3 => _vpn(),
            _ => _done(),
          },
        ],
        loading: _j == null,
        action: switch (_step) {
          0 => _up ? tr('下一步') : tr('略過'),
          3 => tr('完成設定'),
          4 => tr('關閉'),
          _ => tr('下一步'),
        },
        onAction: busy ? null : _next,
      ),
    );
  }

  Widget _wan() {
    final w = (_j?['wan'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    return Column(
      children: [
        Group(
          children: [
            SetRow(tr('狀態'), value: wanText(w), valueColor: _up ? Hue.ok : Hue.amber),
            if (_up) SetRow('IP', value: '${w['ip']}'),
          ],
        ),
        if (!_up && w['present'] == true)
          Group(
            footer: tr('不肯定的話選自動。寬頻商給了你用戶名和密碼，就選 PPPoE。'),
            children: [
              PickRow(tr('上網方式'), options: wanModes, value: _proto, onChanged: (v) => setState(() => _proto = v)),
              if (_proto == 'pppoe') ...[FieldRow(tr('用戶名'), _f['username']!), FieldRow(tr('密碼'), _f['password']!)],
              if (_proto == 'static') ...[
                FieldRow(tr('IP 地址'), _f['ipaddr']!),
                FieldRow(tr('子網掩碼'), _f['netmask']!),
                FieldRow(tr('閘道'), _f['gateway']!),
                FieldRow('DNS', _f['dns']!, hint: tr('選填')),
              ],
              SetRow(tr('連接'), chevron: false, onTap: busy ? null : _connect),
            ],
          ),
      ],
    );
  }

  Widget _vpn() {
    final profiles = widget.controller.profiles;
    return Column(
      children: [
        if (_j?['configured'] != true)
          Group(
            title: tr('訂閱'),
            footer: tr('未有連結可以留空，之後再加。'),
            children: [
              if (profiles.isNotEmpty)
                PickRow<String>(
                  tr('使用'),
                  options: {for (final p in profiles) p.id: p.name, '': tr('其他連結')},
                  value: _profile?.id ?? '',
                  onChanged: (v) => setState(() => _profile = profiles.where((p) => p.id == v).firstOrNull),
                ),
              if (_profile == null) ...[FieldRow(tr('連結'), _f['link']!, hint: 'vpnhub://import?…'), if (Plat.mobile) SetRow(tr('掃描二維碼'), onTap: _scan)],
            ],
          ),
        Group(
          title: tr('裝置的上網方式'),
          footer: tr('之後可以逐部更改。'),
          children: [
            for (final (m, help) in [(DeviceMode.split, tr('國內網站直連，其他經 VPN')), (DeviceMode.global, tr('全部經 VPN')), (DeviceMode.direct, tr('不經 VPN'))])
              SetRow(
                m.label,
                detail: help,
                chevron: false,
                trailing: Icon(Icons.check, color: _mode == m ? Hue.accent : Colors.transparent),
                onTap: () => setState(() => _mode = m),
              ),
          ],
        ),
      ],
    );
  }

  Widget _done() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text(_wifi ? tr('路由器正在換上新的 Wi-Fi，約 20 秒。到系統設定連接它，再返回這裏。') : tr('路由器正在套用設定，約 20 秒。'))),
      if (_wifi)
        for (final b in _names)
          Group(
            title: _together ? null : b.name,
            children: [
              SetRow(tr('名稱'), value: b.ssid.text.trim()),
              SetRow(tr('密碼'), value: b.key.text),
            ],
          ),
    ],
  );
}
