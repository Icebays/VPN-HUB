import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controller.dart';
import '../core/hop.dart';
import '../geo.dart';
import '../i18n.dart';
import '../router_client.dart';
import 'hop_page.dart';
import 'plat.dart';
import 'router_wifi.dart';
import 'scan_page.dart';
import 'settings_kit.dart';
import 'theme.dart';

/// The kinds of VPN a router can have of its own.
Map<String, String> get vpnKinds => {
  'hub': 'VPN-HUB',
  'surfshark': 'Surfshark',
  'nordvpn': 'NordVPN',
  'wireguard': 'WireGuard',
  'openvpn': 'OpenVPN',
  'links': tr('分享連結'),
};

/// Where one goes out: "Japan Tokyo".
String vpnPlace(Object? p) {
  if (p is! Map) return '';
  final e = HopExit.fromJson(p.cast<String, dynamic>());
  return hopExitLabel(e, e.country == null ? null : World.loaded?.countryName(Spot(country: e.country)));
}

/// Picks where the router's own VPN [id] goes out. True when it changed.
Future<bool> pickVpnPlace(BuildContext context, RouterClient api, String id, {String? current, VoidCallback? trying}) => pickExit(
  context,
  title: (n) => tr('選擇地點（{}）', [n]),
  load: () async => [for (final p in await api.vpnPlaces(id)) HopExit.fromJson(p)],
  current: current,
  optional: false,
  save: (place) async {
    trying?.call();
    await api.changeVpn('vpn', {'id': id, 'place': place});
    return null;
  },
);

/// The VPNs of a router: a hub's subscription and the person's own ones,
/// one of them in use.
class RouterVpnPage extends StatefulWidget {
  const RouterVpnPage({super.key, required this.controller, required this.api, required this.status});
  final AppController controller;
  final RouterClient api;
  final Json status;

  @override
  State<RouterVpnPage> createState() => _RouterVpnPageState();
}

class _RouterVpnPageState extends RouterFormState<RouterVpnPage> {
  Json? _j;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => run(() async {
    final j = await widget.api.get('vpn');
    if (mounted) setState(() => _j = j);
  });

  /// The list again, without a word: what did not work is in it with the reason.
  Future<void> _refresh() async {
    try {
      final j = await widget.api.get('vpn');
      if (mounted) setState(() => _j = j);
    } catch (_) {}
  }

  Future<void> _change(Map<String, Object?> body, String done) async {
    if (await run(() => widget.api.changeVpn('vpn', body), done: done)) return _load();
    await _refresh();
  }

  Future<void> _remove(String id, String name, bool active) async {
    if (!await confirm(context, tr('移除「{}」？', [name]), active ? tr('它正在使用。移除之後，全屋裝置會直接上網。') : tr('之後要用就要重新加入。'), tr('移除'), danger: true)) {
      return;
    }
    if (await run(() async => _j = await widget.api.post('vpn', {'remove': id}), done: tr('已移除'))) setState(() {});
  }

  Widget _row(String id, String name, String detail, bool active, {bool places = false, String? place}) => SetRow(
    name,
    detail: detail.isEmpty ? null : detail,
    leading: Icon(Icons.check, size: 20, color: active ? Hue.accent : Colors.transparent),
    chevron: false,
    onTap: busy || active ? null : () => _change({'use': id}, tr('已改用「{}」', [name])),
    trailing: PopupMenuButton<String>(
      enabled: !busy,
      tooltip: tr('更多'),
      icon: Icon(Icons.more_vert, color: Hue.muted),
      onSelected: (v) async {
        if (v == 'remove') return _remove(id, name, active);
        final ok = await pickVpnPlace(context, widget.api, id, current: place, trying: () => setState(() => busy = true));
        if (!mounted) return;
        setState(() => busy = false);
        await (ok ? _load() : _refresh());
      },
      itemBuilder: (_) => [if (places) PopupMenuItem(value: 'place', child: Text(tr('更換地點'))), PopupMenuItem(value: 'remove', child: Text(tr('移除')))],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final j = _j, hub = j?['hub'] as String? ?? '';
    return page(tr('這部路由器的 VPN'), loading: j == null, [
      if (busy) const VpnTrying(),
      Group(
        footer: tr('每次用其中一個。新的用不到的話，路由器會還原之前那個。'),
        children: [
          if (hub.isNotEmpty) _row('hub', 'VPN-HUB', hub, j!['source'] == 'hub'),
          for (final v in jsonList(j?['list']))
            _row(
              v['id'] as String,
              v['name'] as String? ?? '',
              [
                if (vpnKinds[v['kind']] != v['name']) vpnKinds[v['kind']] ?? '',
                if (v['place'] is Map) vpnPlace(v['place']),
                if ((v['lines'] as num? ?? 0) > 1) tr('{} 條線路', [v['lines']]),
                if ((v['failed'] as String? ?? '').isNotEmpty) tr('上次連不到'),
              ].where((x) => x.isNotEmpty).join('  '),
              v['active'] == true,
              places: v['places'] == true,
              place: (v['place'] as Map?)?['id'] as String?,
            ),
          SetRow(
            tr('加入 VPN'),
            chevron: true,
            onTap: busy
                ? null
                : () async {
                    final ok = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => AddVpnPage(controller: widget.controller, api: widget.api),
                      ),
                    );
                    await (ok == true ? _load() : _refresh());
                  },
          ),
        ],
      ),
    ]);
  }
}

/// Said while the router tries another VPN.
class VpnTrying extends StatelessWidget {
  const VpnTrying({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Row(
      children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 12),
        Expanded(child: Text(tr('路由器正在連接並測試，最多約一分鐘。'))),
      ],
    ),
  );
}

/// Which kind of VPN to add. Pops with true once one works.
class AddVpnPage extends StatelessWidget {
  const AddVpnPage({super.key, required this.controller, required this.api});
  final AppController controller;
  final RouterClient api;

  @override
  Widget build(BuildContext context) {
    Widget row(String kind, String title, String detail) => SetRow(
      title,
      detail: detail,
      onTap: () async {
        final ok = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => _VpnForm(kind: kind, title: title, controller: controller, api: api),
          ),
        );
        if (ok == true && context.mounted) Navigator.of(context).pop(true);
      },
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('加入 VPN'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 32),
            children: [
              Group(
                footer: tr('加入之後，全屋裝置就可以經 VPN 上網。可以加多過一個，每次用其中一個。'),
                children: [
                  row('hub', 'VPN-HUB', tr('管理員給你的連結或二維碼')),
                  row('surfshark', 'Surfshark', tr('全部地點都可以選')),
                  row('nordvpn', 'NordVPN', tr('全部城市都可以選')),
                  row('file', tr('WireGuard 或 OpenVPN 檔案'), tr('任何服務商的 .conf 或 .ovpn')),
                  row('links', tr('分享連結或訂閱網址'), 'Shadowsocks, VLESS, VMess, Trojan, Hysteria2, TUIC, AnyTLS'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VpnForm extends StatefulWidget {
  const _VpnForm({required this.kind, required this.title, required this.controller, required this.api});
  final String kind, title;
  final AppController controller;
  final RouterClient api;

  @override
  State<_VpnForm> createState() => _VpnFormState();
}

class _VpnFormState extends RouterFormState<_VpnForm> {
  final _text = TextEditingController(), _name = TextEditingController(), _user = TextEditingController(), _password = TextEditingController();

  /// The OpenVPN file asks for a login.
  bool _login = false;

  /// Where to go out, of Surfshark and NordVPN; null: the router picks.
  HopExit? _place;
  List<HopExit>? _places;
  bool get _hasPlaces => _kind == 'surfshark' || _kind == 'nordvpn';

  Future<void> _pickPlace() async {
    await pickExit(
      context,
      title: (n) => tr('選擇地點（{}）', [n]),
      load: () async => _places ??= [for (final p in await widget.api.vpnPlaces(_kind)) HopExit.fromJson(p)],
      current: _place?.id,
      none: tr('自動選擇'),
      quiet: true,
      save: (id) async {
        _place = _places?.where((p) => p.id == id).firstOrNull;
        return null;
      },
    );
    if (mounted) setState(() {});
  }

  String get _kind => widget.kind;

  @override
  void dispose() {
    for (final c in [_text, _name, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send(String op, FutureOr<Map<String, Object?>> body) => run(
    () async {
      try {
        await widget.api.changeVpn(op, await body);
      } on RouterException catch (e) {
        if (e.code == 'login' && mounted) setState(() => _login = true);
        rethrow;
      }
    },
    done: tr('已連接'),
    close: true,
  );

  void _add() {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(
        () => error = switch (_kind) {
          'surfshark' => tr('請貼上私鑰'),
          'nordvpn' => tr('請貼上 access token'),
          'file' => tr('請選擇檔案或者貼上內容'),
          _ => tr('請貼上連結'),
        },
      );
      return;
    }
    if (_kind == 'hub') {
      _send('import', {'link': text});
      return;
    }
    _send('vpn', {
      'add': {
        'kind': _kind,
        'text': text,
        'name': _name.text.trim(),
        'place': ?_place?.id,
        if (_login) 'username': _user.text.trim(),
        if (_login) 'password': _password.text,
      },
    });
  }

  void _filled() => setState(() => _login = _kind == 'file' && RegExp(r'^\s*auth-user-pass', multiLine: true).hasMatch(_text.text));

  Future<void> _paste() async {
    _text.text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    _filled();
  }

  Future<void> _file() async {
    final f = await openFile();
    if (f == null) return;
    try {
      if (await f.length() > 100000) throw const FormatException();
      _text.text = await f.readAsString();
      if (_name.text.isEmpty) _name.text = f.name.replaceFirst(RegExp(r'\.[a-z]+$', caseSensitive: false), '');
      if (mounted) _filled();
    } catch (_) {
      if (mounted) setState(() => error = tr('這個檔案不是 WireGuard 或 OpenVPN 設定'));
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (text == null) return;
    _text.text = text;
    _filled();
    if (_kind != 'file') _add();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, profiles = widget.controller.profiles;
    final site = switch (_kind) {
      'surfshark' => ('https://my.surfshark.com/', tr('在 Surfshark 網站的「手動設定」選 WireGuard，產生一組金鑰，把私鑰貼到這裡。'), tr('打開 Surfshark 網站')),
      'nordvpn' => ('https://my.nordaccount.com/', tr('在 Nord Account 的 NordVPN 選「手動設定」，產生一個 access token，貼到這裡。'), tr('打開 Nord Account')),
      _ => null,
    };
    return page(
      widget.title,
      [
        if (busy) const VpnTrying(),
        if (_kind == 'hub' && profiles.isNotEmpty)
          Group(
            title: tr('這部裝置的訂閱'),
            children: [
              for (final p in profiles)
                SetRow(
                  p.name,
                  detail: Uri.tryParse(p.subUrl)?.host,
                  onTap: busy ? null : () => _send('import', widget.controller.linkOf(p).then((l) => {'link': l})),
                ),
            ],
          ),
        if (site != null)
          Group(
            footer: site.$2,
            children: [SetRow(site.$3, onTap: () => launchUrl(Uri.parse(site.$1), mode: LaunchMode.externalApplication))],
          ),
        Group(
          title: switch (_kind) {
            'surfshark' => tr('私鑰（Private key）'),
            'nordvpn' => 'Access token',
            'file' => tr('檔案內容'),
            _ => tr('連結'),
          },
          footer: switch (_kind) {
            'hub' => null,
            'links' => tr('每行一條，也可以是一個訂閱網址'),
            _ => tr('只會存放在這部路由器'),
          },
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: _text,
                minLines: _kind == 'file' || _kind == 'links' ? 4 : 1,
                maxLines: 8,
                autocorrect: false,
                enableSuggestions: false,
                enabled: !busy,
                style: t.bodyLarge,
                onChanged: (_) => _kind == 'file' ? _filled() : null,
                decoration: InputDecoration(
                  hintText: switch (_kind) {
                    'hub' => 'vpnhub://import?…',
                    'file' => '[Interface]…',
                    'links' => 'vless://…',
                    _ => null,
                  },
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
              ),
            ),
            if (_kind == 'file') SetRow(tr('選擇檔案'), chevron: false, onTap: busy ? null : _file),
            SetRow(tr('貼上'), chevron: false, onTap: busy ? null : _paste),
            if (Plat.mobile && _kind != 'nordvpn') SetRow(tr('掃描二維碼'), chevron: false, onTap: busy ? null : _scan),
          ],
        ),
        if (_hasPlaces)
          Group(
            footer: tr('之後隨時可以更換'),
            children: [
              SetRow(
                tr('地點'),
                value: _place == null
                    ? tr('自動選擇（最近的）')
                    : hopExitLabel(_place, _place!.country == null ? null : World.loaded?.countryName(Spot(country: _place!.country))),
                onTap: busy ? null : _pickPlace,
              ),
            ],
          ),
        if (_login)
          Group(
            footer: tr('這個 OpenVPN 檔案要用戶名和密碼'),
            children: [
              FieldRow(tr('用戶名'), _user, enabled: !busy),
              FieldRow(tr('密碼'), _password, secret: true, enabled: !busy),
            ],
          ),
        if (_kind == 'file' || _kind == 'links')
          Group(
            children: [FieldRow(tr('名稱'), _name, hint: tr('可以不填'), maxLength: 40, enabled: !busy)],
          ),
      ],
      action: tr('加入'),
      onAction: _add,
    );
  }
}
