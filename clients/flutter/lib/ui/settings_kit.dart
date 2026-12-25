import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../router_client.dart';
import 'theme.dart';
import '../i18n.dart';

/// Rows and groups in the way of the phone's own Settings: a line for each
/// setting, its value on the right, details one tap further.
class Group extends StatelessWidget {
  const Group({super.key, this.title, this.footer, this.trailing, required this.children});
  final String? title, footer;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null || trailing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title ?? '', style: t.bodyMedium?.copyWith(color: Hue.muted)),
                  ),
                  ?trailing,
                ],
              ),
            ),
          Material(
            color: Hue.card,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(indent: 16), c],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(footer!, style: t.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// One setting: title, value, and a chevron when it opens something.
class SetRow extends StatelessWidget {
  const SetRow(this.title, {super.key, this.value, this.detail, this.onTap, this.trailing, this.leading, this.danger = false, this.valueColor, this.chevron});
  final String title;
  final String? value, detail;
  final VoidCallback? onTap;
  final Widget? trailing, leading;
  final bool danger;
  final Color? valueColor;
  final bool? chevron;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final arrow = chevron ?? (onTap != null && trailing == null && !danger);
    // A row that does something at once, rather than opening a page.
    final action = onTap != null && trailing == null && leading == null && value == null && !arrow && !danger;
    return InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 9, arrow ? 10 : 16, 9),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 14)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: t.bodyLarge?.copyWith(
                          color: danger
                              ? Hue.coral
                              : action
                              ? Hue.accent
                              : null,
                        ),
                      ),
                      if (detail != null) Text(detail!, style: t.bodySmall),
                    ],
                  ),
                ),
                if (value != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .58),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        value!,
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyLarge?.copyWith(color: valueColor ?? Hue.muted),
                      ),
                    ),
                  ),
                if (trailing != null) Padding(padding: const EdgeInsets.only(left: 8), child: trailing),
                if (arrow) Icon(Icons.chevron_right, color: Hue.muted, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow(this.title, {super.key, required this.value, required this.onChanged, this.detail});
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SetRow(
    title,
    detail: detail,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    trailing: Switch(value: value, onChanged: onChanged),
  );
}

/// One of a few choices; the row's value opens them as a menu.
class PickRow<T> extends StatelessWidget {
  const PickRow(this.title, {super.key, required this.options, required this.value, required this.onChanged, this.detail});
  final String title;
  final String? detail;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    alignmentOffset: const Offset(16, 0),
    menuChildren: [
      for (final e in options.entries)
        MenuItemButton(
          leadingIcon: Icon(Icons.check, size: 18, color: e.key == value ? Hue.accent : Colors.transparent),
          onPressed: () => onChanged?.call(e.key),
          child: Text(e.value),
        ),
    ],
    builder: (context, menu, _) => SetRow(
      title,
      detail: detail,
      value: options[value] ?? '$value',
      onTap: onChanged == null ? null : () => menu.isOpen ? menu.close() : menu.open(),
      trailing: Icon(Icons.unfold_more, size: 18, color: Hue.muted),
    ),
  );
}

/// Opens Cloudflare's page for a new token, with the two permissions
/// filled in (DNS edit, zone read).
class CloudflareTokenLink extends StatelessWidget {
  const CloudflareTokenLink({super.key});
  static const page =
      'https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&accountId=*&zoneId=all&name=VPN-HUB';

  @override
  Widget build(BuildContext context) => SetRow(
    tr('到 Cloudflare 建立 Token'),
    detail: tr('權限已填好，登入後確認建立，再把 Token 複製貼上。'),
    onTap: () => launchUrl(Uri.parse(page), mode: LaunchMode.externalApplication),
  );
}

/// A text box in a group: label on the left, text on the right.
class FieldRow extends StatelessWidget {
  const FieldRow(this.label, this.controller, {super.key, this.hint, this.secret = false, this.keyboard, this.onChanged, this.enabled = true, this.maxLength});
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool secret, enabled;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Text(label, style: t.bodyLarge),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: secret,
              enabled: enabled,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: keyboard,
              maxLength: maxLength,
              textAlign: TextAlign.end,
              onChanged: onChanged,
              style: t.bodyLarge,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: t.bodyLarge?.copyWith(color: Hue.muted.withValues(alpha: .7)),
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What every page that changes a router setting shares: one request at a
/// time, its error in place, a short word when it is done.
abstract class RouterFormState<W extends StatefulWidget> extends State<W> {
  bool busy = false;
  String? error;

  Future<bool> run(Future<void> Function() f, {String? done, bool close = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await f();
      if (!mounted) return true;
      if (done != null) say(done);
      if (close) Navigator.of(context).pop(true);
      return true;
    } catch (e) {
      if (mounted) setState(() => error = e is RouterException ? e.message : tr('連不上路由器，請確認已連上它的 Wi-Fi'));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// The page: rows, the error above them, and what saves it at the top.
  Widget page(String title, List<Widget> children, {String? action, VoidCallback? onAction, bool loading = false}) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        if (action != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : TextButton(
                    onPressed: loading ? null : onAction,
                    child: Text(action, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
          ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 32),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(error!, style: TextStyle(color: Hue.coral)),
              ),
            if (loading && error == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!loading)
              ...children,
          ],
        ),
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String text, String yes, {bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('取消'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              yes,
              style: TextStyle(color: danger ? Hue.coral : null, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ) ??
    false;

String bytesText(num? n) {
  var v = (n ?? 0).toDouble();
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v < 10 && i > 0 ? v.toStringAsFixed(1) : v.round()} ${units[i]}';
}

String spanText(num seconds) {
  final m = seconds ~/ 60, h = m ~/ 60, d = h ~/ 24;
  if (d > 0) return tr('{} 日 {} 小時', [d, h % 24]);
  if (h > 0) return tr('{} 小時 {} 分鐘', [h, m % 60]);
  return tr('{} 分鐘', [m]);
}

String clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String dayClock(DateTime t) => '${t.month}/${t.day} ${clock(t)}';
