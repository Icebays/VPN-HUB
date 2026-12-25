import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../server_admin.dart';
import '../core/hop.dart';
import '../core/nfc.dart';
import 'glass.dart';
import 'hop_page.dart';
import 'nfc_sheet.dart';
import 'passkey_flow.dart';
import 'router_page.dart';
import 'settings_kit.dart' show CloudflareTokenLink, FieldRow, Group, PickRow, SetRow;
import 'theme.dart';
import '../i18n.dart';

/// The 管理 tab: VPN-HUB servers (signed in with the panel's admin
/// account) and paired VPN-HUB routers.
class ManagePage extends StatelessWidget {
  const ManagePage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final lan = controller.lanRouter;
        final unpaired = lan != null && controller.currentRouter == null;
        return ListView(
          padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.paddingOf(context).bottom + 28),
          children: [
            PageTitle(tr('管理')),
            SectionTitle(tr('伺服器')),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final s in controller.servers)
                    ListTile(
                      leading: Icon(Icons.dns, color: s.token.isEmpty || s.expired ? Hue.amber : Hue.accent),
                      title: Text(s.name),
                      subtitle: Text(s.token.isEmpty || s.expired ? tr('登入已過期，按這裏重新登入') : '${s.username} · ${Uri.parse(s.url).host}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ServerPage(controller: controller, server: s),
                        ),
                      ),
                    ),
                  ListTile(
                    leading: Icon(Icons.add_circle, color: Hue.accent),
                    title: Text(tr('新增伺服器')),
                    onTap: () => showSignIn(context, controller),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(tr('用管理面板的用戶名和密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），在 App 查看狀態、管理用戶、換端口、更新和更改密碼。'), style: t.bodySmall?.copyWith(height: 1.5)),
            ),
            SectionTitle(tr('路由器')),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final r in controller.routers)
                    ListTile(
                      leading: Icon(Icons.router, color: Hue.ok),
                      title: Text(r.name),
                      subtitle: Text(tr('{} · 已配對', [r.host])),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => routerPage(controller, r))),
                    ),
                  if (controller.routers.isEmpty)
                    ListTile(
                      leading: Icon(Icons.router_outlined, color: Hue.muted),
                      title: Text(tr('未有配對路由器')),
                      subtitle: Text(tr('VPN-HUB 路由器要先和這部裝置配對，才可以在 App 查看線路、切換節點和設定每部裝置的上網方式。只需配對一次。')),
                      isThreeLine: true,
                    ),
                  if (unpaired)
                    ListTile(
                      leading: Icon(Icons.link, color: Hue.accent),
                      title: Text(lan.setup ? tr('設定新路由器') : tr('配對「{}」', [lan.name])),
                      subtitle: Text(lan.setup ? (lan.model.isEmpty ? lan.host : lan.model) : tr('已在這個網絡找到（{}），用路由器管理密碼配對', [lan.host])),
                      onTap: () async {
                        final r = await showPairDialog(context, controller, lan);
                        if (r != null && lan.setup && context.mounted) {
                          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => routerPage(controller, r)));
                        }
                      },
                    )
                  else if (controller.routers.isEmpty)
                    ListTile(
                      leading: Icon(Icons.wifi, color: Hue.muted),
                      subtitle: Text(tr('連上 VPN-HUB 路由器的 Wi-Fi 後，這裡和連接頁會出現配對按鈕。')),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Signs in to a server; [server]: again, to one already added.
Future<AdminServer?> showSignIn(BuildContext context, AppController c, {AdminServer? server}) => showDialog<AdminServer>(
  context: context,
  builder: (_) => _SignInDialog(controller: c, server: server),
);

class _SignInDialog extends StatefulWidget {
  const _SignInDialog({required this.controller, this.server});
  final AppController controller;
  final AdminServer? server;

  @override
  State<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<_SignInDialog> {
  late final _url = TextEditingController(text: widget.server?.url ?? '');
  late final _user = TextEditingController(text: widget.server?.username ?? 'admin');
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit({String? trust}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.controller.signIn(_url.text, _user.text, _pw.text, trust: trust);
      if (mounted) Navigator.of(context).pop(s);
      return;
    } on AdminException catch (e) {
      if (e.code == 'passkey' && mounted) {
        try {
          final s = await finishWithPasskey(context, widget.controller, e);
          if (s != null && mounted) Navigator.of(context).pop(s);
          if (s != null) return;
        } on AdminException catch (e2) {
          if (mounted) setState(() => _error = e2.message);
        }
      } else if (e.code == 'untrusted' && e.fingerprint != null && mounted) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('信任這部伺服器的憑證？')),
            content: SelectableText(tr('這部伺服器用自簽憑證。請確認以下指紋和安裝時顯示的「Panel cert … SHA-256」相同：\n\n{}', [e.fingerprint])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('信任並登入'))),
            ],
          ),
        );
        if (ok == true) return _submit(trust: e.fingerprint);
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.server == null ? tr('新增伺服器') : tr('重新登入')),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _url,
                enabled: widget.server == null,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(labelText: tr('面板網址'), hintText: 'https://203.0.113.10:8443/xxxx/'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _user,
                autocorrect: false,
                decoration: InputDecoration(labelText: tr('用戶名')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pw,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('密碼')),
                onSubmitted: (_) => _busy ? null : _submit(),
              ),
              const SizedBox(height: 12),
              Text(tr('安裝伺服器時畫面顯示的「Admin panel」網址、用戶名和密碼。App 不會保存密碼，只保存 90 日有效的登入憑證。'), style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5)),
              if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: TextStyle(color: Hue.coral))],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(tr('取消'))),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('登入')),
        ),
      ],
    );
  }
}

String _bytes(num? n) {
  var v = (n ?? 0).toDouble();
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v < 10 && i > 0 ? v.toStringAsFixed(1) : v.round()} ${units[i]}';
}

DateTime? _time(Object? s) {
  if (s is! String || s.startsWith('0001')) return null;
  return DateTime.tryParse(s)?.toLocal();
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('剛剛');
  if (d.inHours < 1) return tr('{} 分鐘前', [d.inMinutes]);
  if (d.inDays < 1) return tr('{} 小時前', [d.inHours]);
  return tr('{} 日前', [d.inDays]);
}

String _protoName(Object? p) => switch (p) {
  'vless-reality' => 'VLESS-Reality',
  'vmess-ws' => 'VMess-WS',
  'shadowsocks' => 'Shadowsocks',
  'hysteria2' => 'Hysteria2',
  'wireguard' => 'WireGuard',
  'openvpn' => 'OpenVPN',
  _ => '$p',
};

/// Shared by the server's pages: calls with error handling.
mixin _Calls<T extends StatefulWidget> on State<T> {
  AppController get c;
  AdminServer get server;
  bool expired = false;

  Future<Object?> api(String method, String path, [Object? body]) async {
    try {
      return await c.serverCall(server, method, path, body);
    } on AdminException catch (e) {
      if (e.code == 'expired' && mounted) setState(() => expired = true);
      rethrow;
    }
  }

  /// Runs [f]; shows [done] or the error.
  Future<bool> act(Future<void> Function() f, [String? done]) async {
    try {
      await f();
      if (done != null) _say(done);
      return true;
    } catch (e) {
      _say('$e', error: true);
      return false;
    }
  }

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? Hue.coral : null));
  }

  Future<bool> confirm(String title, String body, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ) ==
      true;
}

class ServerPage extends StatefulWidget {
  const ServerPage({super.key, required this.controller, required this.server});
  final AppController controller;
  final AdminServer server;

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> with _Calls<ServerPage> {
  @override
  AppController get c => widget.controller;
  @override
  AdminServer get server => widget.server;

  Map<String, dynamic>? _status;
  List<Map<String, dynamic>> _users = [];
  Map<String, dynamic>? _settings;
  Map<String, dynamic>? _update;
  String? _updateNote;

  /// The version to update to, when it is not the newest.
  String? _version;
  String? _error;
  bool _working = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    expired = server.token.isEmpty || server.expired;
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (expired) return;
    try {
      final r = await Future.wait([api('GET', '/api/status'), api('GET', '/api/users'), if (!quiet || _settings == null) api('GET', '/api/settings')]);
      if (!mounted) return;
      setState(() {
        _status = r[0] as Map<String, dynamic>?;
        _users = ((r[1] as List?) ?? const []).cast<Map<String, dynamic>>();
        if (r.length > 2) _settings = r[2] as Map<String, dynamic>?;
        _error = null;
      });
    } catch (e) {
      if (mounted && !expired && (!quiet || _status == null)) setState(() => _error = '$e');
      return;
    }
    if (quiet) return;
    try {
      final u = await api('GET', '/api/update');
      if (mounted) setState(() => _update = u as Map<String, dynamic>?);
    } catch (e) {
      if (mounted) setState(() => _updateNote = '$e');
    }
  }

  Future<void> _signIn() async {
    final s = await showSignIn(context, c, server: server);
    if (s == null || !mounted) return;
    // The sign-in replaced the stored server: continue on the new one.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ServerPage(controller: c, server: s),
      ),
    );
  }

  Future<void> _put(String section, String key, Object value) async {
    final s = _settings;
    if (s == null) return;
    final next = {
      ...s,
      section: {...(s[section] as Map<String, dynamic>? ?? const {}), key: value},
    };
    await _putAll(next);
  }

  Future<void> _putAll(Map<String, dynamic> next) async {
    setState(() => _working = true);
    await act(() async {
      await api('PUT', '/api/settings', next);
      await _load();
    }, tr('已套用'));
    if (mounted) setState(() => _working = false);
  }

  Future<void> _rotate(String proto) async {
    setState(() => _working = true);
    await act(() async {
      await api('POST', '/api/rotate', {'proto': proto});
      await _load();
    }, proto.isEmpty ? tr('已為所有協議換上新端口') : tr('已為 {} 換上新端口', [_protoName(proto)]));
    if (mounted) setState(() => _working = false);
  }

  Future<void> _updateAction(String when) async {
    if (when == 'now' && !await confirm(_version == null ? tr('現在更新伺服器？') : tr('現在更新伺服器到 {}？', [_version]), tr('服務會中斷幾秒，已連接的用戶會自動重連。'), tr('立即更新'))) return;
    await act(
      () async {
        final u = await api(
          'POST',
          when == 'check' ? '/api/update/check' : '/api/update/apply',
          when == 'check' ? const {} : {'when': when, 'version': ?_version},
        );
        if (mounted) setState(() => _update = u as Map<String, dynamic>?);
      },
      switch (when) {
        'now' => tr('正在更新，伺服器會自動重新啟動'),
        'tonight' => tr('已排程，將在維護時段安裝'),
        'cancel' => tr('已取消排程'),
        _ => null,
      },
    );
  }

  Future<void> _forget() async {
    if (!await confirm(tr('從這部裝置移除「{}」？', [server.name]), tr('只會刪除這部裝置的登入資料，不會改動伺服器。'), tr('移除'))) return;
    await c.forgetServer(server);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = _status;
    return Scaffold(
      appBar: AppBar(title: Text((s?['name'] as String?) ?? server.name)),
      body: RefreshIndicator(
        color: Hue.accent,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            if (expired)
              Card(
                child: ListTile(
                  leading: Icon(Icons.lock, color: Hue.amber),
                  title: Text(tr('登入已過期或管理員密碼已更改')),
                  trailing: FilledButton(onPressed: _signIn, child: Text(tr('重新登入'))),
                ),
              )
            else if (_error != null)
              Card(
                child: ListTile(
                  leading: Icon(Icons.wifi_off, color: Hue.coral),
                  title: Text(_error!),
                  trailing: TextButton(onPressed: _load, child: Text(tr('再試'))),
                ),
              ),
            if (s == null && _error == null && !expired)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (s != null) ..._body(s, t),
            const SizedBox(height: 24),
            Center(
              child: TextButton.icon(
                onPressed: _forget,
                icon: Icon(Icons.delete_outline, color: Hue.coral),
                label: Text(tr('從這部裝置移除'), style: TextStyle(color: Hue.coral)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(Map<String, dynamic> s, TextTheme t) {
    final running = (s['sing_box'] as Map?)?['running'] != false;
    final online = _users.where((u) => (u['live'] as Map?)?['online'] == true).toList();
    final up = online.fold<num>(0, (a, u) => a + (((u['live'] as Map)['up_bps'] as num?) ?? 0));
    final down = online.fold<num>(0, (a, u) => a + (((u['live'] as Map)['down_bps'] as num?) ?? 0));
    final next = _time(s['next_rotation']);
    final protos = ((s['protocols'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final direct = s['direct_mode'] == true;
    final rot = (_settings?['rotation'] as Map<String, dynamic>?) ?? const {};
    final alerts = <(String, String, bool)>[
      if (!running) (tr('sing-box 沒有運行'), ((s['sing_box'] as Map?)?['last_error'] as String?) ?? tr('代理服務已停止，用戶暫時無法連接。'), true),
      if ((s['firewall_error'] as String?)?.isNotEmpty == true) (tr('防火牆規則套用失敗'), s['firewall_error'] as String, true),
      for (final a in (((s['health'] as Map?)?['alerts'] as List?) ?? const []).cast<Map<String, dynamic>>())
        switch (a['kind']) {
          'server' => (tr('伺服器 IP 可能被封鎖'), tr('{} 位用戶回報完全無法連接。如持續發生，請更換伺服器 IP。', [a['users']]), true),
          'protocol' => (tr('{} 可能被識別', [_protoName(a['proto'])]), tr('{} 位用戶回報這個協議的所有端口都無法連接，已自動換端口。', [a['users']]), false),
          _ => (tr('{} 有端口被封', [_protoName(a['proto'])]), tr('{} 位用戶回報，已換上新端口。', [a['users']]), false),
        },
    ];
    final u = _update;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(running ? Icons.verified_user : Icons.gpp_bad, color: running ? Hue.ok : Hue.coral),
                  const SizedBox(width: 10),
                  Expanded(child: Text(running ? tr('運行中') : tr('代理服務已停止'), style: t.titleMedium)),
                  Text('${s['version'] ?? ''}', style: t.bodySmall),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Tag('${s['public_host'] ?? ''}'),
                  Tag(tr('{} 位用戶，{} 位在線', [_users.length, online.length]), color: Hue.text),
                  if (online.isNotEmpty) Tag('↑ ${_bytes(up)}/s ↓ ${_bytes(down)}/s', color: Hue.ok),
                  if (!direct && next != null) Tag(tr('{} 分鐘後換端口', [next.difference(DateTime.now()).inMinutes.clamp(0, 99999)])),
                ],
              ),
            ],
          ),
        ),
      ),
      if (alerts.isNotEmpty) ...[
        SectionTitle(tr('提示')),
        Card(
          child: Column(
            children: [
              for (final (title, detail, danger) in alerts)
                ListTile(
                  leading: Icon(danger ? Icons.error : Icons.warning_amber, color: danger ? Hue.coral : Hue.amber),
                  title: Text(title),
                  subtitle: Text(detail),
                ),
            ],
          ),
        ),
      ],
      SectionTitle(
        tr('用戶'),
        trailing: TextButton.icon(onPressed: _addUser, icon: const Icon(Icons.person_add_alt, size: 18), label: Text(tr('新增'))),
      ),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final u in _users)
              ListTile(
                leading: Icon(
                  Icons.circle,
                  size: 12,
                  color: u['enabled'] == false
                      ? Hue.muted.withValues(alpha: .4)
                      : (u['live'] as Map?)?['online'] == true
                      ? Hue.ok
                      : Hue.muted.withValues(alpha: .3),
                ),
                minLeadingWidth: 12,
                title: Text('${u['name']}'),
                subtitle: Text(_userLine(u)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context)
                    .push(
                      MaterialPageRoute<void>(
                        builder: (_) => UserPage(controller: c, server: server, userId: '${u['id']}'),
                      ),
                    )
                    .then((_) => _load(quiet: true)),
              ),
            if (_users.isEmpty) ListTile(title: Text(tr('還沒有用戶'))),
          ],
        ),
      ),
      SectionTitle(
        tr('端口和協議'),
        trailing: direct
            ? null
            : TextButton.icon(onPressed: _working ? null : () => _rotate(''), icon: const Icon(Icons.sync, size: 18), label: Text(tr('全部換端口'))),
      ),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final p in protos)
              ListTile(
                title: Text('${p['name'] ?? _protoName(p['proto'])}'),
                subtitle: Text(
                  p['enabled'] == false
                      ? tr('已停用')
                      : tr('端口 {}', [
                          ((p['current'] as List?) ?? const [])
                              .cast<Map<String, dynamic>>()
                              .map((r) => r['start'] == r['end'] ? '${r['start']}' : '${r['start']}–${r['end']}')
                              .join('、'),
                        ]),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (p['enabled'] != false && !direct)
                      IconButton(tooltip: tr('立即換端口'), onPressed: _working ? null : () => _rotate('${p['proto']}'), icon: const Icon(Icons.sync)),
                    GlassSwitch(
                      value: p['enabled'] != false,
                      onChanged: _working || _settings == null
                          ? null
                          : (v) {
                              final key = '${p['proto']}'.replaceAll('-', '_');
                              final ps = (_settings!['protocols'] as Map<String, dynamic>? ?? const {});
                              _putAll({
                                ..._settings!,
                                'protocols': {
                                  ...ps,
                                  key: {...(ps[key] as Map<String, dynamic>? ?? const {}), 'enabled': v},
                                },
                              });
                            },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (!direct && _settings != null) ...[
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              GlassSwitchTile(
                value: rot['enabled'] != false,
                onChanged: (v) => _put('rotation', 'enabled', v),
                title: Text(tr('定時自動換端口')),
                subtitle: Text(tr('間隔 {}', [rot['interval'] ?? ''])),
              ),
              ListTile(
                title: Text(tr('換端口間隔')),
                trailing: DropdownButton<String>(
                  value: const ['1h0m0s', '3h0m0s', '6h0m0s', '12h0m0s', '24h0m0s', '48h0m0s'].contains(rot['interval']) ? rot['interval'] as String : null,
                  hint: Text('${rot['interval'] ?? ''}'),
                  items: [
                    DropdownMenuItem(value: '1h0m0s', child: Text(tr('1 小時'))),
                    DropdownMenuItem(value: '3h0m0s', child: Text(tr('3 小時'))),
                    DropdownMenuItem(value: '6h0m0s', child: Text(tr('6 小時'))),
                    DropdownMenuItem(value: '12h0m0s', child: Text(tr('12 小時'))),
                    DropdownMenuItem(value: '24h0m0s', child: Text(tr('1 日'))),
                    DropdownMenuItem(value: '48h0m0s', child: Text(tr('2 日'))),
                  ],
                  onChanged: _working ? null : (v) => v == null ? null : _put('rotation', 'interval', v),
                ),
              ),
              GlassSwitchTile(
                value: rot['auto_rotate_on_report'] != false,
                onChanged: (v) => _put('rotation', 'auto_rotate_on_report', v),
                title: Text(tr('收到封鎖回報時立即換')),
              ),
              ListTile(
                title: Text(tr('端口範圍')),
                subtitle: Text(tr('{}–{}，每個協議同時開 {} 個', [rot['port_min'], rot['port_max'], rot['ports_per_protocol']])),
                trailing: const Icon(Icons.edit_outlined),
                onTap: _editRange,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading: Icon(Icons.report_outlined, color: Hue.amber),
          title: Text(tr('封鎖回報')),
          subtitle: Text(tr('24 小時內 {} 次', [(s['health'] as Map?)?['reports_24h'] ?? 0])),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _ReportsPage(controller: c, server: server),
            ),
          ),
        ),
      ),
      SectionTitle(tr('軟件更新')),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (u == null)
                Text(_updateNote ?? tr('讀取中…'), style: t.bodySmall)
              else ...[
                Text(_updateHead(u), style: t.titleSmall),
                const SizedBox(height: 4),
                Text(tr('目前版本 {}', [u['current'] ?? '']), style: t.bodySmall),
                if (u['can_apply'] == false && u['kind'] != 'none' && u['reason'] != null) Text('${u['reason']}', style: t.bodySmall),
                if ((u['error'] as String?)?.isNotEmpty == true) Text('${u['error']}', style: TextStyle(color: Hue.coral)),
                ..._versions(u, t),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (u['kind'] != null && u['kind'] != 'none' && u['can_apply'] == true && u['state'] != 'installing' && u['state'] != 'restarting') ...[
                      FilledButton(onPressed: () => _updateAction('now'), child: Text(tr('立即更新'))),
                      if (u['scheduled_at'] != null && _time(u['scheduled_at']) != null)
                        OutlinedButton(onPressed: () => _updateAction('cancel'), child: Text(tr('取消排程')))
                      else if ((_picked(u)?['kind'] ?? u['kind']) == 'major')
                        OutlinedButton(onPressed: () => _updateAction('tonight'), child: Text(tr('在維護時段更新'))),
                    ],
                    OutlinedButton(onPressed: () => _updateAction('check'), child: Text(tr('檢查更新'))),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      SectionTitle(tr('管理員')),
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.key),
              title: Text(tr('更改管理員密碼')),
              subtitle: Text(tr('登入帳號：{}', [server.username])),
              trailing: const Icon(Icons.chevron_right),
              onTap: _changePassword,
            ),
            ListTile(
              leading: const Icon(Icons.fingerprint),
              title: Text(tr('通行密鑰（二步驗證）')),
              subtitle: Text(tr('登入時在密碼之後用通行密鑰確認')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _PasskeysPage(controller: c, server: server),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.https_outlined),
              title: Text(tr('TLS 證書')),
              subtitle: Text(tr('免費申請 Let\'s Encrypt 證書')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CertificatePage(controller: c, server: server),
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  String _userLine(Map<String, dynamic> u) {
    if (u['enabled'] == false) return tr('已停用');
    if (u['active'] == false) return tr('已過期');
    final live = (u['live'] as Map?) ?? const {};
    if (live['online'] == true) {
      return tr('在線 · {} · ↓ {}/s', [((live['protocols'] as List?) ?? const []).join('、'), _bytes(live['down_bps'] as num?)]);
    }
    final seen = _time(u['last_seen']);
    final total = ((live['upload'] ?? u['upload'] ?? 0) as num) + ((live['download'] ?? u['download'] ?? 0) as num);
    return tr('共 {}{}', [
      _bytes(total),
      seen == null ? '' : tr(' · 最後連線 {}', [_ago(seen)]),
    ]);
  }

  static List<Map<String, dynamic>> _newer(Map<String, dynamic> u) => ((u['versions'] as List?) ?? const []).cast<Map<String, dynamic>>();

  /// The version the buttons are about: picked, scheduled, or the newest.
  Map<String, dynamic>? _picked(Map<String, dynamic> u) {
    final all = _newer(u), want = _version ?? (u['scheduled_at'] == null ? null : u['target']);
    return all.where((v) => v['tag'] == want).firstOrNull ?? all.firstOrNull;
  }

  /// Which version, when there is a choice. There is no way back to an old one.
  List<Widget> _versions(Map<String, dynamic> u, TextTheme t) {
    final all = _newer(u), v = _picked(u);
    final busy = u['state'] == 'installing' || u['state'] == 'restarting';
    if (v == null || busy) return const [];
    return [
      if (all.length > 1) ...[
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: Text(tr('要安裝的版本'))),
            DropdownButton<String>(
              value: v['tag'] as String,
              items: [
                for (final x in all) DropdownMenuItem(value: x['tag'] as String, child: Text(x == all.first ? tr('{}（最新）', [x['tag']]) : '${x['tag']}')),
              ],
              onChanged: (tag) => setState(() => _version = tag == all.first['tag'] ? null : tag),
            ),
          ],
        ),
        Text(tr('只可以更新到較新的版本，不可以裝回舊版。'), style: t.bodySmall),
      ],
      if (u['skip'] != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(tr('{} 不會自動安裝，之後的新版本才會。', [u['latest']]), style: t.bodySmall),
        ),
      if ((v['url'] as String?)?.isNotEmpty == true)
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => launchUrl(Uri.parse(v['url'] as String), mode: LaunchMode.externalApplication),
          child: Text(tr('{} 有甚麼新東西', [v['tag']])),
        ),
    ];
  }

  String _updateHead(Map<String, dynamic> u) {
    if (u['state'] == 'installing') return tr('正在下載並安裝 {}…', [u['target'] ?? u['latest']]);
    if (u['state'] == 'restarting') return tr('已安裝 {}，正在重新啟動…', [u['target'] ?? u['latest']]);
    final kind = u['kind'];
    if (kind == null || kind == 'none') return u['latest'] == null ? tr('按「檢查更新」查看新版本') : tr('已是最新版本');
    return tr('{} {}可用', [u['latest'], kind == 'hotfix' ? tr('修正版') : tr('功能更新')]);
  }

  Future<void> _addUser() async {
    final name = TextEditingController(), note = TextEditingController();
    var days = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(tr('新增用戶')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('名稱'), hintText: tr('例如 alice')),
              ),
              TextField(
                controller: note,
                decoration: InputDecoration(labelText: tr('備註（可選）')),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: days,
                decoration: InputDecoration(labelText: tr('有效期')),
                items: [
                  DropdownMenuItem(value: 0, child: Text(tr('不限'))),
                  DropdownMenuItem(value: 30, child: Text(tr('30 日'))),
                  DropdownMenuItem(value: 90, child: Text(tr('90 日'))),
                  DropdownMenuItem(value: 365, child: Text(tr('1 年'))),
                ],
                onChanged: (v) => set(() => days = v ?? 0),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('新增'))),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    name.dispose();
    final noteText = note.text;
    note.dispose();
    if (ok != true || n.isEmpty) return;
    await act(() async {
      await api('POST', '/api/users', {'name': n, 'note': noteText, 'days': days});
      await _load(quiet: true);
    }, tr('已新增用戶「{}」', [n]));
  }

  Future<void> _editRange() async {
    final rot = (_settings?['rotation'] as Map<String, dynamic>?) ?? const {};
    final lo = TextEditingController(text: '${rot['port_min'] ?? ''}');
    final hi = TextEditingController(text: '${rot['port_max'] ?? ''}');
    final per = TextEditingController(text: '${rot['ports_per_protocol'] ?? 1}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('端口範圍')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: lo,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('起點')),
            ),
            TextField(
              controller: hi,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('終點')),
            ),
            TextField(
              controller: per,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('每個協議同時開放的端口數')),
            ),
            const SizedBox(height: 8),
            Text(tr('端口範圍要在伺服器防火牆和雲端安全組放行。'), style: Theme.of(ctx).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('套用'))),
        ],
      ),
    );
    final a = int.tryParse(lo.text), b = int.tryParse(hi.text), n = int.tryParse(per.text);
    lo.dispose();
    hi.dispose();
    per.dispose();
    if (ok != true || _settings == null) return;
    if (a == null || b == null || n == null || a < 1024 || b > 65535 || b <= a || n < 1) {
      _say(tr('端口範圍要在 1024–65535 之間，終點大過起點'), error: true);
      return;
    }
    await _putAll({
      ..._settings!,
      'rotation': {...rot, 'port_min': a, 'port_max': b, 'ports_per_protocol': n},
    });
  }

  Future<void> _changePassword() async {
    final old = TextEditingController(), pw = TextEditingController(), again = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('更改管理員密碼')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: old,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('目前的密碼')),
            ),
            TextField(
              controller: pw,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('新密碼（最少 8 個字元）')),
            ),
            TextField(
              controller: again,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('再輸入新密碼')),
            ),
            const SizedBox(height: 8),
            Text(tr('網頁面板和其他已登入的裝置要用新密碼重新登入。'), style: Theme.of(ctx).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('更改'))),
        ],
      ),
    );
    final o = old.text, n = pw.text, n2 = again.text;
    old.dispose();
    pw.dispose();
    again.dispose();
    if (ok != true) return;
    if (n.length < 8 || n != n2) {
      _say(n.length < 8 ? tr('新密碼最少 8 個字元') : tr('兩次輸入的新密碼不同'), error: true);
      return;
    }
    final done = await act(() => api('POST', '/api/password', {'old': o, 'new': n}));
    if (!done) return;
    // The old sign-in ended with the old password.
    try {
      final s = await c.signIn(server.url, server.username, n);
      _say(tr('已更改管理員密碼'));
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ServerPage(controller: c, server: s),
          ),
        );
      }
    } catch (_) {
      _say(tr('已更改管理員密碼，請重新登入'));
    }
  }
}

class UserPage extends StatefulWidget {
  const UserPage({super.key, required this.controller, required this.server, required this.userId});
  final AppController controller;
  final AdminServer server;
  final String userId;

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> with _Calls<UserPage> {
  @override
  AppController get c => widget.controller;
  @override
  AdminServer get server => widget.server;

  Map<String, dynamic>? _user;
  Uint8List? _qr;
  final _nfc = Nfc.status();

  String get _path => '/api/users/${Uri.encodeComponent(widget.userId)}';

  /// The server's Multi Hop: are exits set up, and every exit.
  bool? _hopReady;
  List<HopExit> _exits = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadHop();
  }

  Future<void> _loadHop() async {
    try {
      final j = ((await api('GET', '/api/hop')) as Map?)?.cast<String, dynamic>() ?? const {};
      final inUse = {for (final e in (j['in_use'] as List?) ?? const []) (e as Map)['id']: e.cast<String, dynamic>()};
      if (!mounted) return;
      setState(() {
        _hopReady = j['nord'] != null || j['surfshark'] != null || ((j['custom'] as List?)?.isNotEmpty ?? false);
        _exits = [
          for (final e in (j['exits'] as List?) ?? const []) HopExit.fromJson({...(e as Map).cast<String, dynamic>(), ...?inUse[e['id']]}),
        ];
      });
    } catch (_) {
      // Servers before Multi Hop: no section.
    }
  }

  Widget _hopCard(Map<String, dynamic> u) {
    final on = u['multi_hop'] == true;
    final id = u['hop_exit'] as String? ?? '';
    final exit = _exits.where((e) => e.id == id).firstOrNull;
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: _hopReady != true
          ? ListTile(
              leading: Icon(Icons.public_off),
              title: Text(tr('多跳')),
              subtitle: Text(tr('先在管理面板的「設定 → 多跳」連接 NordVPN、Surfshark 或上載 WireGuard 檔案，才可以為用戶開啟。')),
            )
          : Column(
              children: [
                GlassSwitchTile(
                  value: on,
                  onChanged: (v) => _patch({'multi_hop': v}),
                  title: Text(tr('多跳')),
                  subtitle: Text(tr('允許 {} 經另一個國家的出口上網（包括配對了這個訂閱的路由器）', [u['name']])),
                ),
                if (on)
                  ListTile(
                    title: Text(tr('出口')),
                    subtitle: Text(id.isEmpty ? tr('未選擇（用戶可以在 App 自己揀）') : hopExitLabel(exit) + (exit == null ? '' : ' · ${exit.providerLabel}')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => pickExit(
                      context,
                      load: () async {
                        await _loadHop();
                        return _exits;
                      },
                      current: id.isEmpty ? null : id,
                      save: (next) async {
                        await api('PATCH', _path, {'hop_exit': next});
                        await _load();
                        return _exits.where((e) => e.id == next).firstOrNull;
                      },
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> _load() async {
    try {
      final all = ((await api('GET', '/api/users') as List?) ?? const []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _user = all.where((u) => u['id'] == widget.userId).firstOrNull);
      if (_qr == null) {
        final png = await c.admin(server).bytes('$_path/qr?kind=app');
        if (mounted) setState(() => _qr = png);
      }
    } catch (e) {
      _say('$e', error: true);
    }
  }

  Future<void> _patch(Map<String, Object> body) => act(() async {
    await api('PATCH', _path, body);
    await _load();
  }, tr('已更新'));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final u = _user;
    final live = (u?['live'] as Map?) ?? const {};
    final exp = _time(u?['expires_at']);
    final seen = _time(u?['last_seen']);
    return Scaffold(
      appBar: AppBar(title: Text('${u?['name'] ?? tr('用戶')}')),
      body: u == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Container(
                          width: 220,
                          height: 220,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                          child: _qr == null ? const Center(child: CircularProgressIndicator()) : Image.memory(_qr!, filterQuality: FilterQuality.none),
                        ),
                        const SizedBox(height: 8),
                        Text(tr('用 VPN-HUB App 掃描即可導入'), style: t.bodySmall),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (u['open_url'] != null)
                              FilledButton.icon(
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: '${u['open_url']}'));
                                  _say(tr('已複製分享連結：用戶一按就會打開 App（未安裝會先去下載）'));
                                },
                                icon: const Icon(Icons.share, size: 18),
                                label: Text(tr('複製分享連結')),
                              ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: '${u['app_link']}'));
                                _say(tr('已複製導入鏈接'));
                              },
                              icon: const Icon(Icons.link, size: 18),
                              label: Text(tr('複製導入鏈接')),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: '${u['sub_url']}'));
                                _say(tr('已複製訂閱鏈接'));
                              },
                              icon: const Icon(Icons.copy, size: 18),
                              label: Text(tr('複製訂閱鏈接')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                FutureBuilder<NfcStatus>(
                  future: _nfc,
                  builder: (context, snap) {
                    final st = snap.data;
                    if (st == null || !st.available) return const SizedBox.shrink();
                    void off() => _say(tr('請先在系統設定開啟 NFC'), error: true);
                    return Card(
                      margin: const EdgeInsets.only(top: 10),
                      child: Column(
                        children: [
                          if (st.canSend)
                            ListTile(
                              leading: const Icon(Icons.nfc),
                              title: Text(tr('NFC 傳送')),
                              subtitle: Text(tr('用戶在 App 按「NFC 獲取」，兩部手機背對背就收到')),
                              onTap: () => st.enabled ? nfcSend(context, '${u['app_link']}', '${u['name']}') : off(),
                            ),
                          ListTile(
                            leading: const Icon(Icons.edit_note),
                            title: Text(tr('寫入 NFC 貼紙')),
                            subtitle: Text(tr('用戶的手機碰一碰貼紙就會導入')),
                            onTap: () async {
                              if (!st.enabled) return off();
                              final link = stickerLink(appLink: '${u['app_link']}', openUrl: u['open_url'] as String?);
                              if (await nfcWriteSticker(context, link)) _say(tr('已寫入 NFC 貼紙'));
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
                SectionTitle(tr('狀態')),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(tr('連線')),
                        trailing: Text(
                          live['online'] == true
                              ? tr('在線，{} 部裝置', [live['devices'] ?? 1])
                              : seen == null
                              ? tr('未曾連線')
                              : tr('最後 {}', [_ago(seen)]),
                        ),
                      ),
                      if (live['online'] == true)
                        ListTile(title: Text(tr('速度')), trailing: Text('↑ ${_bytes(live['up_bps'] as num?)}/s  ↓ ${_bytes(live['down_bps'] as num?)}/s')),
                      ListTile(
                        title: Text(tr('用量')),
                        trailing: Text('↑ ${_bytes((live['upload'] ?? u['upload']) as num?)}  ↓ ${_bytes((live['download'] ?? u['download']) as num?)}'),
                      ),
                      ListTile(
                        title: Text(tr('有效期')),
                        trailing: Text(exp == null ? tr('不限') : '${exp.year}-${exp.month}-${exp.day}${u['active'] == false ? tr('（已過期）') : ''}'),
                      ),
                    ],
                  ),
                ),
                if (_hopReady != null) _hopCard(u),
                const SizedBox(height: 10),
                Card(
                  child: Column(
                    children: [
                      GlassSwitchTile(value: u['enabled'] != false, onChanged: (v) => _patch({'enabled': v}), title: Text(tr('啟用'))),
                      ListTile(
                        title: Text(tr('更改有效期')),
                        trailing: PopupMenuButton<int>(
                          icon: const Icon(Icons.calendar_month),
                          onSelected: (d) => _patch({'days': d}),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 0, child: Text(tr('不限'))),
                            PopupMenuItem(value: 30, child: Text(tr('由今日起 30 日'))),
                            PopupMenuItem(value: 90, child: Text(tr('由今日起 90 日'))),
                            PopupMenuItem(value: 365, child: Text(tr('由今日起 1 年'))),
                          ],
                        ),
                      ),
                      ListTile(
                        title: Text(tr('重設連結')),
                        subtitle: Text(tr('舊的二維碼和訂閱鏈接立即失效')),
                        onTap: () async {
                          if (!await confirm(tr('重設「{}」的連結？', [u['name']]), tr('要把新的二維碼發給這位用戶。'), tr('重設'))) return;
                          await act(() async {
                            await api('POST', '$_path/reset', const {});
                            _qr = null;
                            await _load();
                          }, tr('已重設，請把新的二維碼發給用戶'));
                        },
                      ),
                      ListTile(
                        title: Text(tr('刪除用戶'), style: TextStyle(color: Hue.coral)),
                        onTap: () async {
                          if (!await confirm(tr('刪除「{}」？', [u['name']]), tr('這位用戶會立即斷線，不能復原。'), tr('刪除'))) return;
                          final ok = await act(() => api('DELETE', _path), tr('已刪除用戶'));
                          if (ok && mounted) Navigator.of(this.context).pop();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _ReportsPage extends StatefulWidget {
  const _ReportsPage({required this.controller, required this.server});
  final AppController controller;
  final AdminServer server;

  @override
  State<_ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<_ReportsPage> with _Calls<_ReportsPage> {
  @override
  AppController get c => widget.controller;
  @override
  AdminServer get server => widget.server;
  List<Map<String, dynamic>>? _reports;

  @override
  void initState() {
    super.initState();
    act(() async {
      final r = ((await api('GET', '/api/reports') as List?) ?? const []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _reports = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final net = {'wifi': 'Wi-Fi', 'cellular': tr('流動數據'), 'ethernet': tr('有線網絡'), 'router': tr('OpenWrt 路由器')};
    final r = _reports;
    return Scaffold(
      appBar: AppBar(title: Text(tr('封鎖回報'))),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : r.isEmpty
          ? Center(
              child: Padding(padding: EdgeInsets.all(32), child: Text(tr('暫時沒有封鎖紀錄。客戶端偵測到端口被封時，紀錄會顯示在這裏。'))),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                Card(
                  child: Column(
                    children: [
                      for (final x in r)
                        ListTile(
                          title: Text(switch (x['kind']) {
                            'server' => tr('完全無法連接伺服器'),
                            'protocol' => tr('{} 所有端口無法連接', [_protoName(x['proto'])]),
                            _ => tr('{} 端口 {} 被封', [_protoName(x['proto']), x['port']]),
                          }),
                          subtitle: Text(
                            [x['user'], net[x['network']] ?? x['network'], x['ip'], x['detail']].where((e) => e != null && '$e'.isNotEmpty).join('，'),
                          ),
                          trailing: _time(x['time']) == null ? null : Text(_ago(_time(x['time'])!)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// The server's admin passkeys: list, add (in the browser), delete, and
/// whether signing in needs one.
class _PasskeysPage extends StatefulWidget {
  const _PasskeysPage({required this.controller, required this.server});
  final AppController controller;
  final AdminServer server;

  @override
  State<_PasskeysPage> createState() => _PasskeysPageState();
}

class _PasskeysPageState extends State<_PasskeysPage> with _Calls<_PasskeysPage>, WidgetsBindingObserver {
  @override
  AppController get c => widget.controller;
  @override
  AdminServer get server => widget.server;

  Map<String, dynamic>? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the browser after adding one.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final j = await api('GET', '/api/passkeys') as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _info = j;
          _error = null;
        });
      }
    } on AdminException catch (e) {
      if (mounted) setState(() => _error = e.message.contains('404') ? tr('這部伺服器的版本未支援通行密鑰，請先更新伺服器') : e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _add() => act(() async {
    final j = await api('POST', '/api/passkeys/browser', const {}) as Map<String, dynamic>;
    if (!await openPanelPage(j['url'] as String)) throw AdminException(tr('無法打開瀏覽器'));
  });

  Future<void> _setRequired(bool on) async {
    final ok = on
        ? await confirm(tr('登入時需要通行密鑰？'), tr('其他已登入的瀏覽器和 App 會被登出，要用密碼加通行密鑰再登入。這部手機會保持登入。'), tr('開啟通行密鑰'))
        : await confirm(tr('關閉通行密鑰？'), tr('之後只用密碼就可以登入。'), tr('關閉'));
    if (!ok) return;
    await act(() => api('PUT', '/api/passkeys/required', {'required': on}), on ? tr('已開啟通行密鑰') : tr('已關閉通行密鑰'));
    await _load();
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    if (!await confirm(tr('刪除「{}」？', [p['name']]), tr('之後不能再用它登入。'), tr('刪除'))) return;
    await act(() => api('DELETE', '/api/passkeys/${Uri.encodeComponent('${p['id']}')}'), tr('已刪除'));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final k = _info;
    final list = ((k?['passkeys'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final eligible = k?['eligible'] == true;
    final usable = list.any((p) => p['usable'] == true);
    return Scaffold(
      appBar: AppBar(title: Text(tr('通行密鑰'))),
      body: k == null
          ? Center(
              child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!)),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
                    child: Text(
                      eligible ? tr('開啟後，在面板或 App 登入時，輸入密碼後要用通行密鑰確認（指紋、面容或螢幕鎖）。這部手機確認一次之後不用再登入。') : '${k['reason'] ?? tr('需要網域和有效憑證')}',
                      style: t.bodyMedium?.copyWith(color: eligible ? null : Hue.amber),
                    ),
                  ),
                  Card(
                    child: GlassSwitchTile(
                      value: k['required'] == true,
                      onChanged: eligible && (usable || k['required'] == true) ? _setRequired : null,
                      title: Text(tr('登入時需要通行密鑰')),
                      subtitle: k['required'] == true && k['active'] != true ? Text(tr('這個網域沒有可用的通行密鑰，暫時只需要密碼')) : null,
                    ),
                  ),
                  SectionTitle(tr('已登記')),
                  Card(
                    child: Column(
                      children: [
                        for (final p in list)
                          ListTile(
                            leading: Icon(Icons.fingerprint, color: p['usable'] == true ? Hue.accent : null),
                            title: Text('${p['name']}'),
                            subtitle: Text(p['usable'] == true ? '${p['rp_id']}' : tr('為 {} 建立，現在的網域用不到', [p['rp_id']])),
                            trailing: IconButton(
                              icon: Icon(Icons.delete_outline, color: Hue.coral),
                              tooltip: tr('刪除'),
                              onPressed: () => _delete(p),
                            ),
                          ),
                        ListTile(
                          enabled: eligible,
                          leading: const Icon(Icons.add),
                          title: Text(tr('新增通行密鑰')),
                          subtitle: Text(tr('在瀏覽器建立，存在這部手機（或 Google 密碼管理工具）')),
                          onTap: eligible ? _add : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// The panel's certificate: which one is in use, and a free one from
/// Let's Encrypt. The server does the work; this page watches it.
class CertificatePage extends StatefulWidget {
  const CertificatePage({super.key, required this.controller, required this.server});
  final AppController controller;
  final AdminServer server;

  @override
  State<CertificatePage> createState() => _CertificatePageState();
}

class _CertificatePageState extends State<CertificatePage> with _Calls<CertificatePage> {
  @override
  AppController get c => widget.controller;
  @override
  AdminServer get server => widget.server;

  static Map<String, String> get _names => {'cloudflare': 'Cloudflare', 'dnspod': 'DNSPod', 'aliyun': tr('阿里雲'), 'duckdns': 'DuckDNS'};

  final _f = {
    for (final k in ['domain', 'token', 'username', 'password']) k: TextEditingController(),
  };
  Map<String, dynamic>? _j;
  String? _error;
  String _way = 'http';
  bool _sending = false;
  Timer? _timer;

  Map<String, dynamic> get _acme => (_j?['acme'] as Map<String, dynamic>?) ?? const {};

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final x in _f.values) {
      x.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _ways => {
    if (_acme['ddns_provider'] != null) 'ddns': tr('用 DDNS 的 {} 帳戶', [_names[_acme['ddns_provider']] ?? '']),
    for (final p in (_acme['providers'] as List?) ?? const []) '$p': _names[p] ?? '$p',
    'http': tr('80 端口'),
  };

  Future<void> _load({bool first = false}) async {
    try {
      final j = await api('GET', '/api/tls') as Map<String, dynamic>;
      if (j['acme'] == null) throw AdminException(tr('這部伺服器的版本未支援申請證書，請先更新伺服器'));
      _show(j, first: first);
    } on AdminException catch (e) {
      _failed(e.message.contains('404') ? tr('這部伺服器的版本未支援申請證書，請先更新伺服器') : e.message);
    } catch (e) {
      _failed('$e');
    }
  }

  void _failed(String e) {
    if (!mounted) return;
    if (_j == null) {
      setState(() => _error = e);
    } else if (_acme['busy'] == true) {
      _watch(); // the network may be back in a moment
    }
  }

  void _show(Map<String, dynamic> j, {bool first = false}) {
    if (!mounted) return;
    final was = _acme['busy'] == true;
    setState(() {
      _j = j;
      _error = null;
      if (first) {
        _f['domain']!.text = _acme['domain'] as String? ?? '';
        _way = _acme['auto'] != true
            ? _ways.keys.first
            : _acme['method'] == 'http'
            ? 'http'
            : _acme['provider'] as String? ?? 'ddns';
        if (!_ways.containsKey(_way)) _way = 'http';
      }
    });
    if (_acme['busy'] == true) {
      _watch();
    } else if (was) {
      final e = _acme['error'] as String? ?? '';
      _say(e.isEmpty ? tr('已換上 Let\'s Encrypt 證書') : e, error: e.isNotEmpty);
    }
  }

  void _watch() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1500), _load);
  }

  Future<void> _start() async {
    FocusScope.of(context).unfocus();
    if (_j?['mode'] == 'file' && _acme['auto'] != true && !await confirm(tr('換成 Let\'s Encrypt 證書？'), tr('申請成功後會取代現在的證書。用現在這張證書匯入的 App 可能要重新匯入。'), tr('申請'))) {
      return;
    }
    setState(() => _sending = true);
    await act(() async {
      String v(String k) => _f[k]!.text.trim();
      final j = await api('POST', '/api/tls/acme', {
        'domain': v('domain'),
        'method': _way == 'http' ? 'http' : 'dns',
        'provider': _way == 'http' || _way == 'ddns' ? '' : _way,
        'token': v('token'),
        'username': v('username'),
        'password': v('password'),
      });
      _show(j as Map<String, dynamic>);
    });
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _selfSigned() async {
    if (!await confirm(tr('改回自簽證書？'), tr('證書會從伺服器刪除，也不再自動續期。用這張證書匯入的 App 要重新匯入，通行密鑰也會暫停使用。'), tr('改回自簽'))) return;
    await act(() async {
      await api('DELETE', '/api/tls');
      await _load();
    }, tr('已改回自簽證書'));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('TLS 證書'))),
    body: _j == null
        ? Center(
            child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!)),
          )
        : ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 32), children: _body()),
  );

  List<Widget> _body() {
    final j = _j!, own = j['mode'] == 'file';
    final cert = j['cert'] as Map<String, dynamic>?;
    final auto = _acme['auto'] == true, busy = _acme['busy'] == true;
    final until = _time(cert?['not_after']);
    final why = [j['error'], cert?['why'], j['warning']].whereType<String>().where((x) => x.isNotEmpty).join('\n');
    final again = _acme['provider'] == _way ? tr('不變') : null;
    return [
      Group(
        title: tr('現在使用'),
        footer: why.isNotEmpty
            ? why
            : own
            ? (auto ? tr('到期前會自動續期。') : null)
            : tr('用瀏覽器開啟面板會有警告；App 用證書指紋核對，不受影響。'),
        children: [
          SetRow(
            tr('證書'),
            value: switch (j['mode']) {
              'file' => auto ? 'Let\'s Encrypt' : tr('自己的證書'),
              'acme' => 'Let\'s Encrypt',
              'off' => tr('沒有使用 TLS'),
              _ => tr('自簽證書'),
            },
          ),
          if (own && cert != null) SetRow(tr('網域'), value: ((cert['names'] as List?) ?? const []).join(', ')),
          if (own && until != null)
            SetRow(
              tr('有效期至'),
              value: '${until.year}-${'${until.month}'.padLeft(2, '0')}-${'${until.day}'.padLeft(2, '0')}',
              valueColor: until.difference(DateTime.now()).inDays < 21 ? Hue.coral : null,
            ),
        ],
      ),
      Group(
        title: tr('申請免費證書（Let\'s Encrypt）'),
        footer: switch (_way) {
          'http' => tr('網域要直接指向這部伺服器，80 端口要能從外面連到，而且沒有被其他程式使用。續期時也一樣。'),
          'aliyun' => tr('請用只有 AliyunDNSFullAccess 權限的 RAM 子用戶 AccessKey，不要用主帳戶的。'),
          'dnspod' => tr('Token 格式是 ID,Token。不用開端口。'),
          _ => tr('不用開端口，網域也可以開啟 Cloudflare 的橙色雲。'),
        },
        children: [
          FieldRow(tr('網域'), _f['domain']!, hint: 'vpn.example.com', keyboard: TextInputType.url, enabled: !busy),
          PickRow<String>(tr('驗證方法'), options: _ways, value: _way, onChanged: busy ? null : (v) => setState(() => _way = v)),
          if (_way == 'aliyun') ...[
            FieldRow('AccessKey ID', _f['username']!, enabled: !busy),
            FieldRow('AccessKey Secret', _f['password']!, secret: true, hint: again, enabled: !busy),
          ] else if (_way != 'http' && _way != 'ddns') ...[
            if (_way == 'cloudflare') const CloudflareTokenLink(),
            FieldRow('Token', _f['token']!, secret: true, hint: again, enabled: !busy),
          ],
        ],
      ),
      const SizedBox(height: 18),
      if (busy)
        Row(
          children: [
            const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(width: 12),
            Expanded(child: Text(_acme['step'] as String? ?? '')),
          ],
        )
      else ...[
        if ((_acme['error'] as String? ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(_acme['error'] as String, style: TextStyle(color: Hue.coral)),
          ),
        FilledButton(onPressed: _sending ? null : _start, child: Text(auto ? tr('重新申請') : tr('申請證書'))),
        TextButton(
          onPressed: () => openPanelPage('https://letsencrypt.org/repository/'),
          child: Text(tr('按下即表示同意 Let\'s Encrypt 服務條款'), textAlign: TextAlign.center),
        ),
        if (own)
          TextButton(
            onPressed: _selfSigned,
            child: Text(tr('改回自簽證書'), style: TextStyle(color: Hue.coral)),
          ),
      ],
    ];
  }
}
