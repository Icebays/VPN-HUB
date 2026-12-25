import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../router_client.dart';
import 'theme.dart';

/// The parts of the home network, in the order the traffic goes.
enum MapSpot { devices, router, internet }

IconData kindIcon(String kind) => switch (kind) {
  'phone' => Icons.smartphone,
  'tablet' => Icons.tablet_mac,
  'computer' => Icons.laptop_mac,
  'nas' => Icons.dns_outlined,
  'tv' => Icons.tv,
  'console' => Icons.sports_esports_outlined,
  'iot' => Icons.lightbulb_outline,
  'printer' => Icons.print_outlined,
  'net' => Icons.router_outlined,
  _ => Icons.device_unknown_outlined,
};

/// Devices, router and internet in a line. Pressing one chooses what the page
/// shows below it. Dots run along the line a few times when it appears, and
/// then rest.
class RouterMap extends StatefulWidget {
  const RouterMap({
    super.key,
    required this.picked,
    required this.onPick,
    required this.devices,
    required this.router,
    required this.internet,
    required this.online,
    this.trouble = false,
  });
  final MapSpot picked;
  final ValueChanged<MapSpot> onPick;

  /// What stands under each name.
  final String devices, router, internet;

  /// Connected to the internet; [trouble]: the router's VPN is not working.
  final bool online, trouble;

  @override
  State<RouterMap> createState() => _RouterMapState();
}

class _RouterMapState extends State<RouterMap> with SingleTickerProviderStateMixin {
  static const _rounds = 4;
  late final _flow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600 * _rounds),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!MediaQuery.disableAnimationsOf(context)) _flow.forward();
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  Widget _node(MapSpot s, IconData icon, String title, String detail, {required double width, double size = 68, bool bad = false}) {
    final t = Theme.of(context).textTheme, on = widget.picked == s;
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        selected: on,
        child: InkResponse(
          onTap: () => widget.onPick(s),
          radius: 56,
          child: Column(
            children: [
              SizedBox(
                height: 92,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? Hue.fill : Hue.card,
                      border: Border.all(color: on ? Hue.fill : Hue.line, width: 1.4),
                    ),
                    child: Icon(icon, size: size * .46, color: on ? Hue.onFill : Hue.accent),
                  ),
                ),
              ),
              Text(title, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                detail,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: bad ? Hue.coral : Hue.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: LayoutBuilder(
          builder: (_, box) {
            final width = math.min(112.0, box.maxWidth / 3);
            return CustomPaint(
              painter: _FlowPainter(_flow, rounds: _rounds, online: widget.online, wire: Hue.accent, bad: Hue.coral, side: width / 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _node(MapSpot.devices, Icons.devices, tr('裝置'), widget.devices, width: width),
                  _node(MapSpot.router, Icons.router_outlined, tr('路由器'), widget.router, width: width, size: 92, bad: widget.trouble),
                  _node(MapSpot.internet, Icons.public, tr('互聯網'), widget.internet, width: width, bad: !widget.online),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _FlowPainter extends CustomPainter {
  _FlowPainter(this.flow, {required this.rounds, required this.online, required this.wire, required this.bad, required this.side}) : super(repaint: flow);
  final AnimationController flow;
  final int rounds;
  final bool online;
  final Color wire, bad;

  /// The middle of the outer circles, from the edge.
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    const y = 46.0;
    final mid = size.width / 2;
    final line = Paint()
      ..color = wire.withValues(alpha: .45)
      ..strokeWidth = 1.8;
    // The circles are painted over the ends.
    canvas.drawLine(Offset(side, y), Offset(mid, y), line);
    if (online) {
      canvas.drawLine(Offset(mid, y), Offset(size.width - side, y), line);
    } else {
      line.color = bad;
      for (var x = mid; x < size.width - side; x += 12) {
        canvas.drawLine(Offset(x, y), Offset(x + 6, y), line);
      }
    }
    final t = flow.value * rounds;
    // From the edge of one circle to the edge of the next.
    for (final (from, to, on) in [(side + 34, mid - 46, true), (mid + 46, size.width - side - 34, online)]) {
      if (!on || to <= from) continue;
      for (var i = 0; i < 3; i++) {
        final at = (t + (i + .5) / 3) % 1;
        final fade = math.min(1.0, math.min(at, 1 - at) * 8);
        canvas.drawCircle(Offset(from + (to - from) * at, y), 3, Paint()..color = wire.withValues(alpha: fade));
      }
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) => old.online != online || old.wire != wire || old.side != side;
}

/// The devices around the router: a full line is a cable, a dashed one Wi-Fi.
/// Up to eight; the caller lists the others.
class DeviceOrbit extends StatelessWidget {
  const DeviceOrbit({super.key, required this.devices, required this.onTap});
  final List<LanDevice> devices;
  final ValueChanged<LanDevice>? onTap;

  static const most = 8;

  /// Those around the router and the others: online ones first, by what
  /// they used today.
  static (List<LanDevice>, List<LanDevice>) split(List<LanDevice> all) {
    final l = [...all]
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        final use = b.usage('today').$2.compareTo(a.usage('today').$2);
        return use != 0 ? use : a.mac.compareTo(b.mac);
      });
    final on = l.where((d) => d.online).length;
    final n = math.min(l.length, on > most ? most : math.max(on, math.min(6, l.length)));
    // A place that does not change with the traffic.
    return (l.sublist(0, n)..sort((a, b) => a.mac.compareTo(b.mac)), l.sublist(n));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final (shown, _) = split(devices);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = math.min(w * .96, 420.0), centre = Offset(w / 2, h * .47);
        Offset at(int i) {
          final a = -math.pi / 2 + .35 + i * 2 * math.pi / shown.length;
          return centre + Offset(math.min(w * .37, 210) * math.cos(a), h * .365 * math.sin(a));
        }

        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _SpokePainter(centre, [for (final (i, d) in shown.indexed) (at(i), d.onWifi, d.online)], Hue.accent)),
              ),
              Positioned.fromRect(
                rect: Rect.fromCircle(center: centre, radius: 40),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Hue.fill),
                  child: const Icon(Icons.router_outlined, size: 38, color: Hue.onFill),
                ),
              ),
              for (final (i, d) in shown.indexed)
                Positioned(
                  left: at(i).dx - 48,
                  top: at(i).dy - 27,
                  width: 96,
                  child: Semantics(
                    button: true,
                    child: InkResponse(
                      onTap: onTap == null ? null : () => onTap!(d),
                      radius: 44,
                      child: Column(
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Hue.card,
                              border: Border.all(color: d.blocked ? Hue.coral : Hue.line, width: 1.4),
                            ),
                            child: Icon(kindIcon(d.kind), size: 25, color: d.blocked ? Hue.coral : (d.online ? Hue.accent : Hue.muted)),
                          ),
                          const SizedBox(height: 3),
                          DecoratedBox(
                            decoration: BoxDecoration(color: Hue.bg, borderRadius: BorderRadius.circular(6)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                d.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.bodySmall?.copyWith(color: d.online ? Hue.text : Hue.muted),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SpokePainter extends CustomPainter {
  _SpokePainter(this.centre, this.ends, this.colour);
  final Offset centre;

  /// Where to, by Wi-Fi, online.
  final List<(Offset, bool, bool)> ends;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (to, wifi, online) in ends) {
      final p = Paint()
        ..color = colour.withValues(alpha: online ? .5 : .2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;
      final path = Path()
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(to.dx, to.dy);
      if (!wifi) {
        canvas.drawPath(path, p);
        continue;
      }
      for (final PathMetric m in path.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 11) {
          canvas.drawPath(m.extractPath(d, math.min(d + 5.5, m.length)), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_SpokePainter old) => true;
}

/// What the lines of [DeviceOrbit] mean.
class OrbitLegend extends StatelessWidget {
  const OrbitLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: Hue.muted);
    Widget line(bool wifi) =>
        CustomPaint(size: const Size(30, 10), painter: _SpokePainter(const Offset(0, 5), [(const Offset(30, 5), wifi, true)], Hue.accent));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        line(false),
        const SizedBox(width: 8),
        Text(tr('有線'), style: style),
        const SizedBox(width: 24),
        line(true),
        const SizedBox(width: 8),
        Text('Wi-Fi', style: style),
      ],
    );
  }
}
