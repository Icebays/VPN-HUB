import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'theme.dart';

/// Opening animation over the app (see [OpeningPainter]). With reduced
/// motion the name stands still, then fades.
class Intro extends StatefulWidget {
  const Intro({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (OpeningPainter.length * 1000).round()),
  );
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_t.isAnimating || _t.isCompleted) return;
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) _t.value = .55;
    _t.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ground = Hue.p.dark ? Colors.black : Colors.white;
    if (_reduce) {
      return FadeTransition(
        opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _t, curve: const Interval(.75, 1))),
        child: ColoredBox(
          color: ground,
          child: const Center(child: Wordmark(height: 52)),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => IgnorePointer(ignoring: _t.value * OpeningPainter.length > OpeningPainter.breaks, child: child),
      child: Semantics(
        label: 'VPN-HUB',
        child: CustomPaint(
          size: Size.infinite,
          painter: OpeningPainter(seconds: () => _t.value * OpeningPainter.length, ground: ground, ink: brandInk, dash: brandDash, repaint: _t),
        ),
      ),
    );
  }
}
