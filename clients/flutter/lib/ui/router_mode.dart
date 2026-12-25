import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../router_client.dart';
import 'settings_kit.dart';
import 'theme.dart';

/// 客戶端, 伺服器: what a router is used as.
String modeName(Object? mode) => switch (mode) {
  'server' => tr('伺服器'),
  'both' => tr('兩個都在運行'),
  _ => tr('客戶端'),
};

/// The VPN-HUB server on this router ([mode] is what the router answers for
/// `mode`, null while it is being read).
List<Widget> serverNow(Map<String, dynamic>? mode) {
  final v = (mode?['server'] as Map?)?.cast<String, dynamic>();
  if (v == null) {
    return [
      Group(
        title: tr('伺服器'),
        children: [SetRow(tr('狀態'), value: '…')],
      ),
    ];
  }
  final on = v['running'] == true, panel = v['panel'] as String? ?? '';
  return [
    Group(
      title: tr('伺服器'),
      footer: tr('其他裝置用這個地址連回這部路由器。用戶、端口和協議在管理面板設定。'),
      children: [
        SetRow(tr('狀態'), value: on ? tr('運行中') : tr('沒有運行'), valueColor: on ? Hue.ok : Hue.coral),
        SetRow(tr('地址'), value: v['host'] as String?),
        SetRow(tr('用戶'), value: '${v['users'] ?? 0}'),
        if (panel.isNotEmpty) SetRow(tr('管理面板'), onTap: () => launchUrl(Uri.parse(panel), mode: LaunchMode.externalApplication)),
      ],
    ),
  ];
}

/// Client or server: one at a time.
class RouterModePage extends StatefulWidget {
  const RouterModePage({super.key, required this.api});
  final RouterClient api;

  @override
  State<RouterModePage> createState() => _RouterModePageState();
}

class _RouterModePageState extends RouterFormState<RouterModePage> {
  final _host = TextEditingController(), _pw = TextEditingController();
  Map<String, dynamic>? _m;
  String? _to;

  @override
  void initState() {
    super.initState();
    run(() async {
      final m = await widget.api.get('mode');
      _host.text = (m['server'] as Map)['host'] as String? ?? '';
      if (mounted) setState(() => _m = m);
    });
  }

  @override
  void dispose() {
    _host.dispose();
    _pw.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _server => (_m!['server'] as Map).cast<String, dynamic>();
  bool get _fresh => _to == 'server' && _server['set'] != true;

  Future<void> _change() async {
    final server = _to == 'server';
    if (_fresh && _host.text.trim().isEmpty) return setState(() => error = tr('請輸入公開 IP 或域名'));
    if (_fresh && _pw.text.length < 8) return setState(() => error = tr('管理密碼最少 8 個字'));
    final ok = await confirm(
      context,
      server ? tr('改做伺服器？') : tr('改做客戶端？'),
      server ? tr('路由器自己的 VPN 會停止，全屋直接上網。訂閱和設定會保留。') : tr('伺服器會停止，連接著它的裝置會斷線。用戶和設定會保留。'),
      tr('更改'),
    );
    if (!ok) return;
    await run(
      () => widget.api.become(_to!, host: _fresh ? _host.text.trim() : null, password: _fresh ? _pw.text : null),
      done: server ? tr('這部路由器現在是伺服器') : tr('這部路由器現在是客戶端'),
      close: true,
    );
  }

  Widget _choice(String mode, String title, String detail, {bool enabled = true}) {
    final on = (_to ?? _m!['mode']) == mode;
    return Opacity(
      opacity: enabled ? 1 : .5,
      child: SetRow(
        title,
        detail: detail,
        chevron: false,
        leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 22, color: on ? Hue.accent : Hue.muted),
        onTap: busy || !enabled ? null : () => setState(() => _to = mode == _m!['mode'] ? null : mode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => page(
    tr('這部路由器用作'),
    _m == null
        ? const []
        : [
            Group(
              footer: busy
                  ? tr('正在更改，約半分鐘。')
                  : _m!['mode'] == 'both'
                  ? tr('兩個都在運行。揀一個，另一個就會停止。')
                  : tr('兩個只可以用一個，設定會各自保留。'),
              children: [
                _choice('client', tr('客戶端'), tr('家裏的裝置經 VPN 上網')),
                _choice('server', tr('伺服器'), _server['ready'] == true ? tr('你在外面的手機和電腦連回這部路由器上網') : tr('路由器空間不足，沒有安裝伺服器程式'), enabled: _server['ready'] == true),
              ],
            ),
            if (_fresh)
              Group(
                title: tr('新的伺服器'),
                footer: tr('寬頻 IP 會變的話，先在 DDNS 設定域名。管理面板的用戶名稱是 admin。'),
                children: [
                  FieldRow(tr('公開 IP 或域名'), _host, keyboard: TextInputType.url),
                  FieldRow(tr('管理密碼'), _pw, secret: true, hint: tr('最少 8 個字')),
                ],
              ),
          ],
    action: _to == null ? null : tr('更改'),
    onAction: _change,
    loading: _m == null,
  );
}
