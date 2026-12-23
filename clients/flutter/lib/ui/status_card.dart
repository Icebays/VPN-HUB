import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controller.dart';
import '../core/connection_info.dart';
import '../i18n.dart';
import 'flag.dart';
import 'plat.dart';
import 'router_rules.dart' show hopColour;
import 'settings_kit.dart' show bytesText;
import 'theme.dart';

/// The state at the top left of the map. A tap grows it, in place, into a
/// card: a line through every stop of the traffic, with their addresses,
/// and the speed. Another tap shrinks it back.
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.controller,
    required this.icon,
    required this.tone,
    required this.text,
    this.short,
    required this.open,
    required this.onToggle,
  });
  final AppController controller;
  final IconData icon;
  final Color tone;
  final String text;

  /// To show instead while closed, where [text] does not fit.
  final String? short;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final time = still ? Duration.zero : const Duration(milliseconds: 320);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: Hue.text, fontWeight: FontWeight.w600);
    return LayoutBuilder(
      builder: (context, box) {
        final measure = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final fits = open || short == null || measure.width + 68 <= box.maxWidth;
        measure.dispose();
        final title = Text(fits ? text : short!, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
        return Align(alignment: Alignment.topLeft, child: _shell(time, title));
      },
    );
  }

  Widget _shell(Duration time, Widget title) {
    return AnimatedContainer(
      duration: time,
      curve: Curves.easeOutCubic,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Hue.card.withValues(alpha: open ? 1 : .9),
        borderRadius: BorderRadius.circular(open ? 20 : 22),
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
                    child: Container(
                      // As tall as the line button.
                      constraints: BoxConstraints(minHeight: open ? 0 : 42),
                      padding: open ? const EdgeInsets.fromLTRB(16, 14, 12, 10) : const EdgeInsets.fromLTRB(12, 4, 8, 4),
                      child: Row(
                        mainAxisSize: open ? MainAxisSize.max : MainAxisSize.min,
                        children: [
                          Icon(icon, size: 18, color: tone),
                          const SizedBox(width: 6),
                          if (open) Expanded(child: title) else Flexible(child: title),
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

class _DetailsState extends State<_Details> with SingleTickerProviderStateMixin {
  late final _flow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late ConnectionInfo _info = widget.controller.watch.poll();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _info = widget.controller.watch.poll()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _flow.stop();
    } else if (!_flow.isAnimating) {
      _flow.repeat();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _flow.dispose();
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
    final path = widget.controller.watch.path;
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, s) in path.indexed)
              _StopRow(key: ValueKey(s.kind), stop: s, toFlag: i + 1 < path.length && path[i + 1].kind != 'web', none: none, flow: _flow),
            Divider(height: 18, color: Hue.line),
            Row(children: [speed(Icons.south_rounded, tr('下載'), i.down), speed(Icons.north_rounded, tr('上載'), i.up)]),
          ],
        ),
      ),
    );
  }
}

/// One stop of the path, with the line down to the next one; holding it
/// copies its address.
class _StopRow extends StatelessWidget {
  const _StopRow({super.key, required this.stop, required this.toFlag, required this.none, required this.flow});
  final Stop stop;

  /// Whether the line ends at a flag, which sits a little lower in its row
  /// than the plain icons do.
  final bool toFlag;
  final String none;
  final Animation<double> flow;

  static const _rail = 28.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final a = stop.address, ip = a?.ip, leg = stop.leg;
    final small = stop.kind == 'device' || stop.kind == 'web';
    // A host that nothing goes through now stands apart from the path.
    final aside = stop.kind == 'host' && leg == null;
    final colour = switch (leg) {
      Leg.sealed => Hue.ok,
      Leg.hop => hopColour,
      _ => Hue.muted,
    };
    final value = Text(
      ip ?? none,
      maxLines: 1,
      style: t.titleSmall?.copyWith(
        color: ip == null || aside ? Hue.muted : Hue.text,
        fontWeight: ip == null ? FontWeight.w500 : FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final Widget icon = switch (stop.kind) {
      'device' => Icon(Plat.mobile ? Icons.smartphone_rounded : Icons.computer_rounded, size: 20, color: Hue.text),
      'web' => Icon(Icons.public, size: 20, color: Hue.text),
      _ => FlagIcon(a?.country),
    };
    final top = small ? 0.0 : 6.0; // The flag sits beside both text lines.
    final below = switch (stop.kind) {
      _ when leg == null => 0.0,
      'device' => 16.0,
      _ when stop.note != null => 25.0,
      _ => 16.0,
    };
    return InkWell(
      onLongPress: ip == null
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: ip));
              HapticFeedback.selectionClick();
            },
      child: Padding(
        padding: EdgeInsets.only(top: aside ? 14 : 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (leg != null)
              Positioned(
                left: 0,
                width: _rail,
                top: top + 22,
                // Down to the next stop's icon: one line all the way.
                bottom: toFlag ? -5 : 1,
                child: CustomPaint(painter: _LegPainter(colour, leg == Leg.plain, flow)),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: small ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: top),
                      child: Opacity(
                        opacity: aside ? .55 : 1,
                        child: SizedBox(
                          width: _rail,
                          height: 21,
                          child: Center(child: icon),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: small
                          ? Row(
                              children: [
                                Text(stop.title, style: t.bodyMedium?.copyWith(color: Hue.text)),
                                const SizedBox(width: 8),
                                if (ip != null)
                                  Expanded(
                                    child: Text(
                                      ip,
                                      maxLines: 1,
                                      textAlign: TextAlign.end,
                                      style: t.bodySmall?.copyWith(color: Hue.text),
                                    ),
                                  ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(stop.title, style: t.bodySmall),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        placeName(a?.country) ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.end,
                                        style: t.bodySmall?.copyWith(color: aside ? Hue.muted : Hue.text),
                                      ),
                                    ),
                                  ],
                                ),
                                FittedBox(fit: BoxFit.scaleDown, child: value),
                              ],
                            ),
                    ),
                  ],
                ),
                SizedBox(
                  height: below,
                  child: stop.note == null || leg == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(left: _rail + 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              stop.note!,
                              maxLines: 1,
                              style: t.labelSmall?.copyWith(color: colour, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The line from one stop to the next, with a light running down it: whole
/// inside the VPN, dashed where traffic goes as it is.
class _LegPainter extends CustomPainter {
  _LegPainter(this.colour, this.dashed, this.flow) : super(repaint: flow);
  final Color colour;
  final bool dashed;
  final Animation<double> flow;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final line = Paint()
      ..color = colour.withValues(alpha: dashed ? .6 : 1)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    if (dashed) {
      for (var y = 1.0; y < size.height; y += 6) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 1.6, size.height)), line);
      }
    } else {
      canvas.drawLine(Offset(x, 1), Offset(x, size.height - 1), line);
    }
    if (!flow.isAnimating) return;
    // The same pace on every leg, so that it reads as one stream.
    final v = flow.value, at = Offset(x, size.height * v);
    final fade = math.sin(math.pi * v);
    canvas.drawCircle(at, 5, Paint()..color = colour.withValues(alpha: .28 * fade));
    canvas.drawCircle(at, 2.6, Paint()..color = Color.lerp(colour, Colors.white, .5)!.withValues(alpha: fade));
  }

  @override
  bool shouldRepaint(_LegPainter old) => old.colour != colour || old.dashed != dashed;
}
