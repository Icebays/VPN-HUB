import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../router_client.dart';
import 'settings_kit.dart';
import 'theme.dart';
import '../i18n.dart';

typedef Json = Map<String, dynamic>;

List<Json> jsonList(Object? v) => [for (final e in (v as List?) ?? const []) (e as Map).cast<String, dynamic>()];

Map<String, String> get encryptionNames => {'psk2': 'WPA2', 'sae-mixed': 'WPA2 / WPA3', 'sae': 'WPA3', 'none': tr('不加密')};
const bandNames = {'2g': '2.4 GHz', '5g': '5 GHz', '6g': '6 GHz'};

/// "HE80" → "80 MHz".
String widthName(String m) => '${m.replaceAll(RegExp('[^0-9]'), '')} MHz';

/// Keeps a change: the router goes back to the old settings unless this
/// device reaches it again on the new ones.
Future<bool> keepChange(BuildContext context, RouterClient api, Json pending, {String? ssid, String? key, String? address}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _KeepChange(api: api, pending: pending, ssid: ssid, wifiKey: key, address: address),
    ) ??
    false;

class _KeepChange extends StatefulWidget {
  const _KeepChange({required this.api, required this.pending, this.ssid, this.wifiKey, this.address});
  final RouterClient api;
  final Json pending;
  final String? ssid, wifiKey;

  /// The router's new address, when that is what changed.
  final String? address;

  @override
  State<_KeepChange> createState() => _KeepChangeState();
}

class _KeepChangeState extends State<_KeepChange> {
  late final _end = DateTime.now().add(Duration(seconds: (widget.pending['seconds'] as num?)?.toInt() ?? 300));
  Timer? _tick;
  bool _asking = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (t.tick % 3 == 0) unawaited(_ask());
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_asking || _failed != null) return;
    _asking = true;
    try {
      await widget.api.post('confirm', {'id': widget.pending['id']});
      if (mounted) Navigator.pop(context, true);
    } on RouterException catch (e) {
      if (e.status == 410 && mounted) setState(() => _failed = e.message);
    } catch (_) {
      // Not on the new Wi-Fi yet.
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = math.max(0, _end.difference(DateTime.now()).inSeconds);
    final over = _failed != null || left == 0;
    return AlertDialog(
      title: Text(
        over
            ? tr('已還原舊設定')
            : widget.address != null
            ? tr('正在搬到 {}', [widget.address])
            : tr('重新連接 Wi-Fi'),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (over)
            Text(_failed ?? tr('沒有裝置用新設定連回來，路由器已還原。'))
          else ...[
            Text(
              widget.address != null
                  ? tr('等這部裝置重新取得地址，約半分鐘。連回路由器後，新設定會自動保留。')
                  : widget.ssid == null
                  ? tr('連回路由器後，新設定會自動保留。')
                  : tr('到系統設定連接「{}」。連上後，新設定會自動保留。', [widget.ssid]),
            ),
            if (widget.wifiKey?.isNotEmpty ?? false)
              TextButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: widget.wifiKey!)),
                icon: const Icon(Icons.copy, size: 18),
                label: Text(tr('複製密碼')),
              ),
            const SizedBox(height: 12),
            Text(tr('{}:{} 後還原', [left ~/ 60, (left % 60).toString().padLeft(2, '0')]), style: TextStyle(color: Hue.muted)),
          ],
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(over ? tr('好') : tr('關閉')))],
    );
  }
}

/// One radio of the router, as set on screen.
class WifiBand {
  WifiBand(this.j)
    : ssid = TextEditingController(text: j['ssid'] as String? ?? ''),
      key = TextEditingController(text: j['key'] as String? ?? ''),
      encryption = j['encryption'] as String? ?? 'psk2',
      enabled = j['enabled'] == true,
      hidden = j['hidden'] == true,
      channel = '${j['channel'] ?? 'auto'}',
      htmode = j['htmode'] as String? ?? '';
  final Json j;
  final TextEditingController ssid, key;
  String encryption, channel, htmode;
  bool enabled, hidden;

  String get id => j['id'] as String;
  String get name => bandNames[j['band']] ?? j['band'] as String? ?? id;
  bool sameName(WifiBand o) => ssid.text == o.ssid.text && key.text == o.key.text && encryption == o.encryption && hidden == o.hidden;

  void dispose() {
    ssid.dispose();
    key.dispose();
  }
}

/// One name for all bands or one for each; channel and width are each
/// band's own.
class WifiBands extends StatefulWidget {
  const WifiBands({super.key, required this.bands, required this.together, required this.onTogether, this.footer});
  final List<WifiBand> bands;
  final bool together;
  final ValueChanged<bool> onTogether;
  final String? footer;

  /// What the router takes.
  static List<Json> toJson(List<WifiBand> bands, bool together) => [
    for (final (b, name) in [for (final b in bands) (b, together ? bands.first : b)])
      {
        'id': b.id,
        'enabled': b.enabled,
        'ssid': name.ssid.text.trim(),
        if (name.encryption != 'none') 'key': name.key.text,
        // 6 GHz has WPA3 only.
        'encryption': b.j['band'] == '6g' ? 'sae' : name.encryption,
        'hidden': name.hidden,
        'channel': b.channel,
        if (b.htmode.isNotEmpty) 'htmode': b.htmode,
      },
  ];

  @override
  State<WifiBands> createState() => _WifiBandsState();
}

class _WifiBandsState extends State<WifiBands> {
  List<Widget> _identity(WifiBand b) => [
    FieldRow(tr('名稱'), b.ssid, maxLength: 32),
    if (b.encryption != 'none') FieldRow(tr('密碼'), b.key, maxLength: 63),
    PickRow(
      tr('加密'),
      options: {
        for (final e in (b.j['encryptions'] as List? ?? const ['psk2'])) e as String: encryptionNames[e] ?? e,
      },
      value: b.encryption,
      onChanged: (v) => setState(() => b.encryption = v),
    ),
    SwitchRow(tr('隱藏名稱'), value: b.hidden, onChanged: (v) => setState(() => b.hidden = v)),
  ];

  List<Widget> _radio(WifiBand b) => [
    PickRow(
      tr('頻道'),
      options: {'auto': tr('自動'), for (final c in (b.j['channels'] as List? ?? const [])) '$c': '$c', if (b.channel != 'auto') b.channel: b.channel},
      value: b.channel,
      onChanged: (v) => setState(() => b.channel = v),
    ),
    if ((b.j['htmodes'] as List? ?? const []).isNotEmpty)
      PickRow(
        tr('頻道闊度'),
        options: {for (final m in b.j['htmodes'] as List) m as String: widthName(m), if (b.htmode.isNotEmpty) b.htmode: widthName(b.htmode)},
        value: b.htmode,
        onChanged: (v) => setState(() => b.htmode = v),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final bands = widget.bands, together = widget.together || bands.length == 1;
    return Column(
      children: [
        if (bands.length > 1)
          Group(
            footer: together ? null : widget.footer,
            children: [SwitchRow(tr('所有頻段共用名稱'), value: together, onChanged: widget.onTogether)],
          ),
        if (together) Group(footer: widget.footer, children: _identity(bands.first)),
        for (final b in bands)
          Group(
            title: b.name,
            children: [
              SwitchRow(tr('開啟'), value: b.enabled, onChanged: (v) => setState(() => b.enabled = v)),
              if (b.enabled) ...[if (!together) ..._identity(b), ..._radio(b)],
            ],
          ),
      ],
    );
  }
}

class WifiPage extends StatefulWidget {
  const WifiPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<WifiPage> createState() => _WifiPageState();
}

class _WifiPageState extends RouterFormState<WifiPage> {
  List<WifiBand>? _bands;
  bool _together = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _bands?.forEach((b) => b.dispose());
    super.dispose();
  }

  Future<void> _load() => run(() async {
    final w = await widget.api.get('wifi');
    final bands = [for (final r in jsonList(w['radios'])) WifiBand(r)];
    if (!mounted) return;
    setState(() {
      _bands = bands;
      _together = bands.every((b) => b.sameName(bands.first));
    });
    if (w['pending'] is Map) await keepChange(context, widget.api, (w['pending'] as Map).cast());
  });

  Future<void> _save() async {
    final bands = _bands!, first = bands.first;
    if (!await confirm(context, tr('更改 Wi-Fi？'), tr('所有裝置會斷開，要用新設定重新連接。'), tr('更改'))) return;
    Json? pending;
    final ok = await run(() async {
      final r = await widget.api.post('wifi', {'radios': WifiBands.toJson(bands, _together)});
      pending = (r['pending'] as Map?)?.cast();
    });
    if (!ok || !mounted) return;
    if (pending != null) {
      final kept = await keepChange(context, widget.api, pending!, ssid: first.ssid.text.trim(), key: first.encryption == 'none' ? null : first.key.text);
      if (!mounted) return;
      if (!kept) return _load();
      say(tr('Wi-Fi 已更改'));
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final bands = _bands;
    return page(
      'Wi-Fi',
      [if (bands != null && bands.isNotEmpty) WifiBands(bands: bands, together: _together, onTogether: (v) => setState(() => _together = v))],
      action: tr('儲存'),
      onAction: _save,
      loading: bands == null,
    );
  }
}

/// Guest Wi-Fi: its own network, with no way to the devices at home.
class GuestPage extends StatefulWidget {
  const GuestPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<GuestPage> createState() => _GuestPageState();
}

class _GuestPageState extends RouterFormState<GuestPage> {
  final _ssid = TextEditingController(), _key = TextEditingController();
  bool _on = false, _ready = false;
  String _encryption = 'psk2', _mode = 'direct';
  List<String> _encryptions = const ['psk2'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => run(() async {
        final w = await widget.api.get('wifi');
        final g = (w['guest'] as Map).cast<String, dynamic>();
        _ssid.text = g['ssid'] as String? ?? '';
        _key.text = g['key'] as String? ?? '';
        if (!mounted) return;
        setState(() {
          _on = g['enabled'] == true;
          _encryption = g['encryption'] as String? ?? 'psk2';
          _mode = g['mode'] as String? ?? 'direct';
          _encryptions = [
            for (final e in (jsonList(w['radios']).firstOrNull?['encryptions'] as List?) ?? const ['psk2']) e as String,
          ];
          _ready = true;
        });
      }),
    );
  }

  @override
  void dispose() {
    _ssid.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => page(
    tr('訪客 Wi-Fi'),
    [
      Group(
        footer: tr('訪客上得到網，但見不到家中的裝置。更改時 Wi-Fi 會短暫中斷。'),
        children: [SwitchRow(tr('開啟'), value: _on, onChanged: (v) => setState(() => _on = v))],
      ),
      if (_on)
        Group(
          children: [
            FieldRow(tr('名稱'), _ssid, maxLength: 32),
            if (_encryption != 'none') FieldRow(tr('密碼'), _key, maxLength: 63),
            PickRow(
              tr('加密'),
              options: {for (final e in _encryptions) e: encryptionNames[e] ?? e},
              value: _encryption,
              onChanged: (v) => setState(() => _encryption = v),
            ),
            PickRow(tr('上網方式'), options: {'direct': tr('直連'), 'split': tr('分流'), 'vpn': tr('全局')}, value: _mode, onChanged: (v) => setState(() => _mode = v)),
          ],
        ),
    ],
    loading: !_ready,
    action: tr('儲存'),
    onAction: () => run(
      () => widget.api.post('guest', {'enabled': _on, 'ssid': _ssid.text.trim(), 'key': _key.text, 'encryption': _encryption, 'mode': _mode}),
      done: _on ? tr('訪客 Wi-Fi 已開啟') : tr('訪客 Wi-Fi 已關閉'),
      close: true,
    ),
  );
}

/// The text of a QR code that joins a phone to a Wi-Fi.
String wifiQrText(String ssid, String key, String encryption, {bool hidden = false}) {
  String esc(String s) => s.replaceAllMapped(RegExp(r'[\\;,:"]'), (m) => '\\${m[0]}');
  final open = encryption == 'none';
  return 'WIFI:T:${open ? 'nopass' : 'WPA'};S:${esc(ssid)};${open ? '' : 'P:${esc(key)};'}${hidden ? 'H:true;' : ''};';
}

/// Lets visitors join by scanning.
class WifiQrPage extends StatefulWidget {
  const WifiQrPage({super.key, required this.api});
  final RouterClient api;

  @override
  State<WifiQrPage> createState() => _WifiQrPageState();
}

class _WifiQrPageState extends RouterFormState<WifiQrPage> {
  List<Json>? _nets;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => run(() async {
        final w = await widget.api.get('wifi');
        final g = (w['guest'] as Map).cast<String, dynamic>();
        final nets = <Json>[];
        for (final r in jsonList(w['radios'])) {
          if (r['enabled'] == true && !nets.any((n) => n['ssid'] == r['ssid'])) nets.add(r);
        }
        if (mounted) setState(() => _nets = [...nets, if (g['enabled'] == true) g]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nets = _nets ?? const [];
    final n = nets.elementAtOrNull(_i);
    final t = Theme.of(context).textTheme;
    return page(tr('Wi-Fi 二維碼'), [
      if (nets.length > 1)
        Group(
          children: [
            PickRow('Wi-Fi', options: {for (final (i, x) in nets.indexed) i: x['ssid'] as String}, value: _i, onChanged: (v) => setState(() => _i = v)),
          ],
        ),
      if (n == null)
        Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: Text(tr('Wi-Fi 已關閉'))),
        )
      else ...[
        const SizedBox(height: 28),
        Center(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: CustomPaint(
              size: const Size.square(230),
              painter: _QrPainter(wifiQrText(n['ssid'] as String, n['key'] as String? ?? '', n['encryption'] as String, hidden: n['hidden'] == true)),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(n['ssid'] as String, textAlign: TextAlign.center, style: t.titleLarge),
        const SizedBox(height: 4),
        if (n['encryption'] != 'none')
          SelectableText(
            n['key'] as String? ?? '',
            textAlign: TextAlign.center,
            style: t.bodyLarge?.copyWith(color: Hue.muted),
          ),
      ],
    ], loading: _nets == null);
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.text) : _image = QrImage(QrCode(payload: QrPayload.fromString(text)));
  final String text;
  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    final n = _image.moduleCount, m = size.width / n;
    final p = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_image.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * m, y * m, m + .4, m + .4), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}
