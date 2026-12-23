import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controller.dart';
import '../core/connection_info.dart';
import '../geo.dart';
import '../i18n.dart';
import 'flag.dart';
import 'settings_kit.dart' show bytesText;
import 'theme.dart';

/// The state at the top left of the map. A tap grows it, in place, into a
/// card with the addresses and the speed; another tap shrinks it back.
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.controller,
    required this.icon,
    required this.tone,
    required this.text,
    required this.open,
    required this.onToggle,
  });
  final AppController controller;
  final IconData icon;
  final Color tone;
  final String text;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final time = still ? Duration.zero : const Duration(milliseconds: 320);
    final title = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Hue.text, fontWeight: FontWeight.w600),
    );
    return AnimatedContainer(
      duration: time,
      curve: Curves.easeOutCubic,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Hue.card.withValues(alpha: open ? .97 : .9),
        borderRadius: BorderRadius.circular(open ? 20 : 12),
        border: Border.all(color: Hue.line),
        boxShadow: [if (open) BoxShadow(color: Colors.black.withValues(alpha: .16), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedSize(
          duration: time,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: open ? 288 : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: open ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
              children: [
                Semantics(
                  button: true,
                  expanded: open,
                  hint: open ? tr('收起') : tr('顯示連接資料'),
                  child: InkWell(
                    onTap: onToggle,
                    child: Padding(
                      padding: open ? const EdgeInsets.fromLTRB(16, 14, 12, 10) : const EdgeInsets.fromLTRB(10, 7, 8, 7),
                      child: Row(
                        mainAxisSize: open ? MainAxisSize.max : MainAxisSize.min,
                        children: [
                          Icon(icon, size: open ? 18 : 15, color: tone),
                          const SizedBox(width: 6),
                          if (open) Expanded(child: title) else title,
                          const SizedBox(width: 2),
                          Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: Hue.muted),
                        ],
                      ),
                    ),
                  ),
                ),
                if (open) _Details(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Details extends StatefulWidget {
  const _Details({required this.controller});
  final AppController controller;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  late ConnectionInfo _info = widget.controller.watch.poll();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _info = widget.controller.watch.poll()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.watch.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = _info, t = Theme.of(context).textTheme;
    final none = i.loading ? tr('查詢中…') : tr('查不到');
    Widget speed(IconData icon, String label, int? n) => Expanded(
      child: Row(
        children: [
          Icon(icon, size: 18, color: Hue.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: t.bodySmall),
                Text(
                  n == null ? '—' : '${bytesText(n)}/s',
                  maxLines: 1,
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Line(label: tr('主機 IP'), address: i.host, none: none),
          _Line(label: tr('出口 IP'), address: i.exit, none: i.exit == null ? tr('未連接') : none),
          _Line(label: tr('本機網絡 IP'), address: i.own, none: none),
          if (i.lan != null) _Line(label: tr('內網 IP'), address: (ip: i.lan, country: null), none: '', local: true),
          Divider(height: 20, color: Hue.line),
          Row(children: [speed(Icons.south_rounded, tr('下載'), i.down), speed(Icons.north_rounded, tr('上載'), i.up)]),
        ],
      ),
    );
  }
}

/// One address, with its flag and country; holding it copies it.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.address, required this.none, this.local = false});
  final String label, none;
  final Address? address;
  final bool local;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ip = address?.ip, country = address?.country;
    final place = country == null ? null : World.loaded?.countryName(Spot(country: country)) ?? country;
    return InkWell(
      onLongPress: ip == null
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: ip));
              HapticFeedback.selectionClick();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            if (local) SizedBox(width: 28, child: Icon(Icons.home_outlined, size: 20, color: Hue.muted)) else FlagIcon(country),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(label, style: t.bodySmall),
                      if (place != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            place,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: t.bodySmall?.copyWith(color: Hue.text),
                          ),
                        ),
                      ],
                    ],
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      ip ?? none,
                      style: t.titleSmall?.copyWith(
                        color: ip == null ? Hue.muted : Hue.text,
                        fontWeight: ip == null ? FontWeight.w500 : FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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
