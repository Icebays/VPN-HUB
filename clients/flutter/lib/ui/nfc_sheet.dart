import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/nfc.dart';
import 'theme.dart';
import '../i18n.dart';

/// The sheet shown while the phone waits on NFC: an illustration of the
/// two phones, what to do, the last problem, and a way out.
class _NfcSheet extends StatefulWidget {
  const _NfcSheet({required this.title, required this.hint, required this.work, this.doneText});
  final String title;
  final String hint;

  /// Runs while the sheet is open; its result closes the sheet.
  final Future<Object?> Function(void Function(String) problem) work;
  final String? doneText;

  @override
  State<_NfcSheet> createState() => _NfcSheetState();
}

class _NfcSheetState extends State<_NfcSheet> {
  String? _problem;
  bool _done = false;
  StreamSubscription<String>? _errors;

  @override
  void initState() {
    super.initState();
    _errors = Nfc.tagErrors.stream.listen((e) => mounted ? setState(() => _problem = e) : null);
    widget
        .work((p) => mounted ? setState(() => _problem = p) : null)
        .then(
          (r) async {
            if (!mounted) return;
            if (widget.doneText != null) {
              setState(() => _done = true);
              await Future<void>.delayed(const Duration(milliseconds: 1200));
            }
            if (mounted) Navigator.of(context).pop(r ?? true);
          },
          onError: (Object e) {
            if (e is PlatformException && e.code == 'cancelled') return;
            if (mounted) setState(() => _problem = e is PlatformException ? (e.message ?? e.code) : '$e');
          },
        );
  }

  @override
  void dispose() {
    _errors?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _done
                  ? Icon(Icons.check_circle, key: const ValueKey('done'), size: 72, color: Hue.accent)
                  : Icon(Icons.nfc, key: const ValueKey('wait'), size: 72, color: Hue.accent),
            ),
            const SizedBox(height: 14),
            Text(_done ? widget.doneText! : widget.title, style: t.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              widget.hint,
              style: t.bodyMedium?.copyWith(color: Hue.muted),
              textAlign: TextAlign.center,
            ),
            if (_problem != null) ...[
              const SizedBox(height: 12),
              Text(
                _problem!,
                style: t.bodyMedium?.copyWith(color: Hue.coral),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 18),
            if (!_done) const Padding(padding: EdgeInsets.only(bottom: 14), child: LinearProgressIndicator()),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('取消'))),
            ),
          ],
        ),
      ),
    );
  }
}

Future<Object?> _show(BuildContext context, _NfcSheet sheet) =>
    showModalBottomSheet<Object?>(context: context, isDismissible: true, showDragHandle: true, builder: (_) => sheet);

/// 訂閱 → NFC 獲取: the link from the admin's phone or a sticker.
Future<String?> nfcReceive(BuildContext context) async {
  final r = await _show(context, _NfcSheet(title: tr('把手機背面貼近管理員的手機'), hint: tr('管理員在 App 的用戶頁按「NFC 傳送」。也可以讀取 VPN-HUB 的 NFC 貼紙。'), work: (_) => Nfc.read()));
  if (r is! String) await Nfc.stop().catchError((_) {});
  return r is String ? r : null;
}

/// 管理 → 用戶 → NFC 傳送: this phone acts as the tag until closed.
Future<void> nfcSend(BuildContext context, String link, String name) async {
  await Nfc.share(link);
  if (!context.mounted) return;
  try {
    await _show(
      context,
      _NfcSheet(
        title: tr('正在用 NFC 傳送「{}」', [name]),
        hint: tr('請用戶打開 VPN-HUB App，在「訂閱」按「NFC 獲取」，然後兩部手機背對背貼近。保持這個畫面亮著。'),
        doneText: tr('已傳送'),
        work: (_) => Nfc.shared.stream.first,
      ),
    );
  } finally {
    await Nfc.stopShare().catchError((_) {});
  }
}

/// 管理 → 用戶 → 寫入 NFC 貼紙.
Future<bool> nfcWriteSticker(BuildContext context, String link) async {
  final r = await _show(
    context,
    _NfcSheet(title: tr('把 NFC 貼紙貼近手機背面'), hint: tr('寫入後，用戶用手機碰一碰貼紙就會打開 App 導入（未安裝會先去下載）。'), doneText: tr('已寫入貼紙'), work: (_) => Nfc.write(link)),
  );
  if (r == null) await Nfc.stop().catchError((_) {});
  return r != null;
}
