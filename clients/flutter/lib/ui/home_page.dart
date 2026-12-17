import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../core/diagnosis.dart';
import '../models.dart';
import 'router_page.dart';
import 'theme.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final p = c.active;
        return LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 860;
            final bottom = MediaQuery.paddingOf(context).bottom;
            final pad = EdgeInsets.fromLTRB(wide ? 36 : 18, 10, wide ? 36 : 18, bottom + 28);
            final top = [_Header(controller: c), if (c.message != null) _Message(text: c.message!)];
            final Widget content;
            if (p == null) {
              content = const _Empty();
            } else if (wide) {
              content = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: [
                        _Hero(controller: c),
                        _ConnectionCard(controller: c),
                        if (c.lanRouter != null) _RouterCard(controller: c),
                      ],
                    ),
                  ),
                  const SizedBox(width: 32),
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        _NetworkCard(controller: c),
                        const SectionTitle('線路'),
                        NodeList(controller: c),
                        ..._activity(context),
                      ],
                    ),
                  ),
                ],
              );
            } else {
              content = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Hero(controller: c),
                  _ConnectionCard(controller: c),
                  if (c.lanRouter != null) _RouterCard(controller: c),
                  const SizedBox(height: 12),
                  _NetworkCard(controller: c),
                  ..._activity(context),
                ],
              );
            }
            return RefreshIndicator(
              color: Hue.aqua,
              onRefresh: c.connected ? c.evaluate : () async {},
              child: ListView(padding: pad, children: [...top, content]),
            );
          },
        );
      },
    );
  }

  List<Widget> _activity(BuildContext context) {
    final ev = controller.events.take(6).toList();
    if (ev.isEmpty) return const [];
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return [
      const SectionTitle('最近動態'),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              for (final e in ev)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 48, child: Text(hm(e.time), style: Theme.of(context).textTheme.bodySmall)),
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(top: 6, right: 10),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: e.warn ? Hue.amber : Hue.line),
                      ),
                      Expanded(child: Text(e.text)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.active;
    final t = Theme.of(context).textTheme;
    String date(DateTime d) => '${d.year}/${d.month}/${d.day}';
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('首頁', style: t.headlineMedium),
                if (p != null)
                  Text(
                    '${p.name} · ${p.expiresAt == null ? '永久有效' : '有效至 ${date(p.expiresAt!.toLocal())}'}',
                    style: t.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (controller.connected)
            IconButton(
              tooltip: '重新偵測線路',
              onPressed: controller.evaluating ? null : controller.evaluate,
              icon: controller.evaluating
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Hue.aqua))
                  : const Icon(Icons.radar, color: Hue.muted),
            ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Hue.coral.withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, color: Hue.coral, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 72),
    child: Column(
      children: [
        const BrandMark(size: 88, tile: true),
        const SizedBox(height: 22),
        Text('還沒有訂閱', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          '在「訂閱」頁掃描管理員給你的二維碼，\n或貼上 vpnhub:// 鏈接。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Hue.muted, height: 1.5),
        ),
      ],
    ),
  );
}

// ---------- state shared by the hero and the card ----------

enum _State { off, connecting, on, paused, routerPaused, stopping, error }

_State _stateOf(AppController c) {
  if (c.paused && !c.connected && c.status != CoreStatus.connecting) return c.autoPaused ? _State.routerPaused : _State.paused;
  return switch (c.status) {
    CoreStatus.connected => _State.on,
    CoreStatus.connecting => _State.connecting,
    CoreStatus.stopping => _State.stopping,
    CoreStatus.error => _State.error,
    CoreStatus.stopped => _State.off,
    CoreStatus.paused => _State.paused,
  };
}

Color _tone(_State s) => switch (s) {
  _State.on || _State.routerPaused => Hue.aqua,
  _State.paused => Hue.amber,
  _State.off || _State.error => Hue.coral,
  _State.connecting || _State.stopping => Hue.paper,
};

// ---------- hero: rings and the shield ----------

class _Hero extends StatelessWidget {
  const _Hero({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final s = _stateOf(c);
    final title = switch (s) {
      _State.on => '已受保護',
      _State.routerPaused => '由路由器保護',
      _State.paused => '已暫停',
      _State.connecting => '連接中…',
      _State.stopping => '斷開中…',
      _State.error => '連接失敗',
      _State.off => '未受保護',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 18),
      child: Column(
        children: [
          _Orb(controller: c, state: s),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(title, key: ValueKey(title), style: t.headlineMedium?.copyWith(fontSize: 30)),
          ),
        ],
      ),
    );
  }
}

/// Concentric rings around the shield; ripples run outwards while
/// connected. Tapping the shield connects or disconnects.
class _Orb extends StatefulWidget {
  const _Orb({required this.controller, required this.state});
  final AppController controller;
  final _State state;

  @override
  State<_Orb> createState() => _OrbState();
}

class _OrbState extends State<_Orb> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  void _sync() {
    final moving = widget.state == _State.on || widget.state == _State.connecting;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (moving && !reduce) {
      if (!_wave.isAnimating) _wave.repeat();
    } else if (_wave.isAnimating) {
      _wave.stop();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = widget.state;
    _sync();
    final working = c.busy || s == _State.connecting || s == _State.stopping;
    final tone = _tone(s);
    final on = s == _State.on;
    return Semantics(
      button: true,
      label: on ? '斷開' : (c.paused ? '恢復' : '連接'),
      child: GestureDetector(
        onTap: working ? null : (c.paused && !on ? c.resume : c.toggle),
        child: MouseRegion(
          cursor: working ? SystemMouseCursors.basic : SystemMouseCursors.click,
          child: SizedBox(
            width: 280,
            height: 248,
            child: AnimatedBuilder(
              animation: _wave,
              builder: (context, _) => CustomPaint(
                painter: _RingsPainter(t: _wave.value, tone: tone, live: on || s == _State.connecting),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutCubic,
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: on ? const [Color(0xFF1D3C8F), Color(0xFF102660)] : const [Hue.deck2, Hue.deck],
                      ),
                      border: Border.all(color: tone.withValues(alpha: on ? .7 : .35), width: 1.6),
                      boxShadow: [BoxShadow(color: (on ? Hue.aqua : Hue.azure).withValues(alpha: on ? .35 : .18), blurRadius: 44)],
                    ),
                    child: working
                        ? const Padding(
                            padding: EdgeInsets.all(38),
                            child: CircularProgressIndicator(strokeWidth: 3, color: Hue.text),
                          )
                        : Center(
                            child: BrandMark(size: 58, color: on ? Hue.aqua : Hue.text, ink: on ? const Color(0xFF13306F) : Hue.deck2),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.t, required this.tone, required this.live});
  final double t;
  final Color tone;
  final bool live;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // Soft navy glow behind everything.
    canvas.drawCircle(
      c,
      size.height / 2,
      Paint()
        ..shader = RadialGradient(colors: [Hue.azure.withValues(alpha: .22), Hue.azure.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.height / 2)),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final (r, a) in [(76.0, .30), (98.0, .20), (120.0, .12)]) {
      canvas.drawCircle(c, r, ring..color = Colors.white.withValues(alpha: a * .6));
    }
    if (!live) return;
    // Two ripples, half a period apart.
    for (final k in [0.0, .5]) {
      final p = (t + k) % 1;
      final r = 60 + p * 64;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = tone.withValues(alpha: (1 - p) * .55),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t || old.tone != tone || old.live != live;
}

// ---------- the connection card ----------

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final s = _stateOf(c);
    final tone = _tone(s);
    String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final (Widget head, String sub) = switch (s) {
      _State.on => (_Uptime(since: c.connectedSince), '流量經加密通道傳送'),
      _State.routerPaused => (Text('已暫停', style: t.titleMedium), '「${c.lanRouter?.name ?? '路由器'}」已為整個網絡翻牆，離開後自動恢復'),
      _State.paused => (Text('已暫停', style: t.titleMedium), '${hm(c.pausedUntil!)} 自動恢復'),
      _State.connecting => (Text('連接中', style: t.titleMedium), '正在建立加密通道'),
      _State.stopping => (Text('斷開中', style: t.titleMedium), ''),
      _State.error => (Text('連接失敗', style: t.titleMedium), '請重試或在下方換一條線路'),
      _State.off => (Text('未連接', style: t.titleMedium), '你的網絡流量沒有受到保護'),
    };
    final working = c.busy || s == _State.connecting || s == _State.stopping;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: tone.withValues(alpha: .16)),
                  child: Icon(
                    s == _State.on || s == _State.routerPaused ? Icons.shield : (s == _State.paused ? Icons.pause : Icons.shield_outlined),
                    color: tone,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      head,
                      if (sub.isNotEmpty) Text(sub, style: t.bodySmall?.copyWith(height: 1.4)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _LineBox(controller: c),
            const SizedBox(height: 14),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              child: switch (s) {
                _State.on => Row(
                  children: [
                    Expanded(
                      child: FilledButton(onPressed: c.busy ? null : c.toggle, child: const Text('斷開')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _PauseButton(controller: c)),
                  ],
                ),
                _State.paused ||
                _State.routerPaused => FilledButton.icon(onPressed: c.busy ? null : c.resume, icon: const Icon(Icons.play_arrow), label: const Text('立即恢復')),
                _ => FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Hue.aqua, foregroundColor: Hue.aquaInk),
                  onPressed: working ? null : c.toggle,
                  child: Text(s == _State.connecting ? '連接中…' : '連接'),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "已連接 · 12:34", ticking every second.
class _Uptime extends StatefulWidget {
  const _Uptime({required this.since});
  final DateTime? since;

  @override
  State<_Uptime> createState() => _UptimeState();
}

class _UptimeState extends State<_Uptime> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = widget.since == null ? Duration.zero : DateTime.now().difference(widget.since!);
    String two(int n) => n.toString().padLeft(2, '0');
    final clock = d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: '已連接'),
          TextSpan(
            text: '  $clock',
            style: const TextStyle(color: Hue.aqua, fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      style: t.titleMedium,
    );
  }
}

/// The line in use; opens the line picker.
class _LineBox extends StatelessWidget {
  const _LineBox({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final mode = c.settings.selection;
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    final node = c.connected && current != null ? c.active?.nodeByTag(current) : null;
    final delay = node == null ? null : c.delays[node.tag];
    final modeLabel = switch (mode) {
      SelectionMode.smart => '智能選擇',
      SelectionMode.auto => '最低延遲',
      SelectionMode.manual => '手動選擇',
    };
    final title = node == null ? modeLabel : NodeInfo.protoLabel(node.proto);
    final sub = node == null
        ? (c.connected ? '正在挑選線路…' : '${c.active?.nodes.length ?? 0} 條線路可用')
        : '$modeLabel · ${node.network.toUpperCase()} ${node.portLabel}${delay != null ? ' · $delay ms' : ''}';
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Hue.line, width: 1.4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showLinePicker(context, c),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: Hue.deck2, borderRadius: BorderRadius.circular(10)),
                child: Icon(mode == SelectionMode.manual ? Icons.alt_route : Icons.bolt, color: Hue.aqua, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(sub, style: t.bodySmall, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet with the selection mode and every line.
Future<void> showLinePicker(BuildContext context, AppController c) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .62,
    maxChildSize: .92,
    builder: (context, scroll) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final t = Theme.of(context).textTheme;
        return ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.paddingOf(context).bottom + 18),
          children: [
            Text('選擇線路', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            _ModeSelector(controller: c),
            const SizedBox(height: 16),
            NodeList(controller: c, onPicked: () => Navigator.of(context).pop()),
            if (!c.connected)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Text('連接後可以手動選擇線路。', style: t.bodySmall),
              ),
          ],
        );
      },
    ),
  ),
);

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<SelectionMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: SelectionMode.smart, label: Text('智能')),
          ButtonSegment(value: SelectionMode.auto, label: Text('最低延遲')),
          ButtonSegment(value: SelectionMode.manual, label: Text('手動')),
        ],
        selected: {c.settings.selection},
        onSelectionChanged: (v) {
          c.settings.selection = v.first;
          c.saveSelectionSettings();
        },
      ),
    );
  }
}

/// Every line of the active subscription, with latency and warnings.
class NodeList extends StatelessWidget {
  const NodeList({super.key, required this.controller, this.onPicked});
  final AppController controller;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.active;
    if (p == null) return const SizedBox.shrink();
    final d = c.diagnosis;
    final findings = d?.findings ?? const <Finding>[];
    final suspect = {for (final f in findings) ?f.node?.tag};
    final suspectProto = {
      for (final f in findings)
        if (f.kind == FindingKind.protocol) ?f.node?.proto,
    };
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: Hue.deck2.withValues(alpha: .55),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, n) in p.nodes.indexed) ...[
                if (i > 0) const Divider(indent: 16, endIndent: 16),
                _NodeRow(
                  node: n,
                  delay: c.delays[n.tag],
                  measured: c.delays.containsKey(n.tag),
                  connected: c.connected,
                  inUse: c.connected && n.tag == current,
                  best: c.connected && c.settings.selection == SelectionMode.smart && d?.best == n.tag,
                  suspect: suspect.contains(n.tag) || suspectProto.contains(n.proto),
                  udpBlocked: d?.condition == NetCondition.udpRestricted && n.isUdp,
                  onTap: c.connected
                      ? () {
                          c.selectNode(n.tag);
                          onPicked?.call();
                        }
                      : null,
                ),
              ],
            ],
          ),
        ),
        if (c.connected && c.settings.selection == SelectionMode.manual)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text('手動模式：App 不會自動切換線路。', style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

// ---------- pause ----------

/// "暫停" with a choice of 15 min, 30 min or 2 hours.
class _PauseButton extends StatelessWidget {
  const _PauseButton({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    const choices = [(Duration(minutes: 15), '15 分鐘'), (Duration(minutes: 30), '30 分鐘'), (Duration(hours: 2), '2 小時')];
    return MenuAnchor(
      menuChildren: [for (final (d, label) in choices) MenuItemButton(onPressed: () => controller.pause(d), child: Text('暫停 $label'))],
      builder: (context, menu, _) => OutlinedButton.icon(
        onPressed: controller.busy ? null : () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.pause, size: 20),
        label: const Text('暫停'),
      ),
    );
  }
}

// ---------- VPN-HUB router on this network ----------

class _RouterCard extends StatelessWidget {
  const _RouterCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final r = c.lanRouter!;
    final paired = c.currentRouter;
    final t = Theme.of(context).textTheme;
    Future<void> open() async {
      var p = paired;
      p ??= await showPairDialog(context, c, r);
      if (p == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RouterPage(controller: c, router: p!),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: Hue.aqua.withValues(alpha: .14), shape: BoxShape.circle),
                child: const Icon(Icons.router, color: Hue.aqua, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('VPN-HUB 路由器「${r.name}」', style: t.titleSmall),
                    const SizedBox(height: 2),
                    Text(paired != null ? '已配對 · 按此查看線路和修改設定' : '配對後可在 App 控制路由器（只需一次）', style: t.bodySmall?.copyWith(color: Hue.muted)),
                  ],
                ),
              ),
              Text(paired != null ? '管理' : '配對', style: t.labelLarge?.copyWith(color: Hue.aqua)),
              const Icon(Icons.chevron_right, color: Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- network card ----------

class _NetworkCard extends StatelessWidget {
  const _NetworkCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final d = c.diagnosis;
    final (condText, condColor, condHelp) = switch (c.connected ? d?.condition ?? NetCondition.unknown : NetCondition.unknown) {
      NetCondition.normal => ('正常', Hue.aqua, null),
      NetCondition.udpRestricted => ('UDP 受限', Hue.amber, '這個網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。'),
      NetCondition.serverUnreachable => ('伺服器無法連接', Hue.coral, '本機可以上網，但所有線路都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。'),
      NetCondition.offline => ('本機沒有網絡', Hue.coral, '請檢查 Wi-Fi 或流動數據。'),
      NetCondition.unknown => (c.connected ? '偵測中…' : '未偵測', Hue.muted, null),
    };
    final net =
        const {'wifi': ('Wi-Fi', Icons.wifi), 'cellular': ('流動數據', Icons.signal_cellular_alt), 'ethernet': ('有線網絡', Icons.settings_ethernet)}[c.networkType] ??
        ('網絡', Icons.language);
    String ago(DateTime? t) {
      if (t == null) return '尚未偵測。';
      final m = DateTime.now().difference(t).inMinutes;
      return m < 1 ? '剛剛偵測過。' : '$m 分鐘前偵測。';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(net.$2, size: 20, color: Hue.muted),
                const SizedBox(width: 8),
                Text(net.$1, style: t.titleMedium),
                const Spacer(),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: condColor),
                ),
                const SizedBox(width: 8),
                Text(condText, style: t.bodyMedium?.copyWith(color: condColor)),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: condHelp == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(condHelp, style: t.bodySmall?.copyWith(height: 1.5)),
                    ),
            ),
            const SizedBox(height: 16),
            _ModeSelector(controller: c),
            const SizedBox(height: 10),
            Text(switch (c.settings.selection) {
              SelectionMode.smart => '按成功率、延遲、穩定度和防識別能力為目前網絡挑選協議，網絡變更時重新評估。${c.connected ? ago(c.lastEvaluated) : ''}',
              SelectionMode.auto => '只按延遲挑選最快的線路。',
              SelectionMode.manual => '使用你在線路列表點選的線路。',
            }, style: t.bodySmall?.copyWith(height: 1.5)),
          ],
        ),
      ),
    );
  }
}

// ---------- node row ----------

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.node,
    required this.delay,
    required this.measured,
    required this.connected,
    required this.inUse,
    required this.best,
    required this.suspect,
    required this.udpBlocked,
    this.onTap,
  });
  final NodeInfo node;
  final int? delay;
  final bool measured, connected, inUse, best, suspect, udpBlocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final Widget latency;
    if (!connected) {
      latency = const SizedBox.shrink();
    } else if (!measured) {
      latency = Text('—', style: t.bodySmall);
    } else if (delay == null) {
      latency = Text('逾時', style: t.bodyMedium?.copyWith(color: Hue.coral));
    } else {
      latency = Text(
        '$delay ms',
        style: t.bodyMedium?.copyWith(color: delay! < 250 ? Hue.aqua : Hue.amber, fontWeight: FontWeight.w500),
      );
    }
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        color: inUse ? Hue.aqua.withValues(alpha: .08) : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 3,
              height: 34,
              margin: const EdgeInsets.only(right: 13),
              decoration: BoxDecoration(
                color: inUse ? Hue.aqua : Colors.transparent,
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(NodeInfo.protoLabel(node.proto), style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${node.network.toUpperCase()} ${node.portLabel}', style: t.bodySmall),
                      if (best) const Tag('最佳', color: Hue.aqua),
                      if (suspect) const Tag('疑似被封', color: Hue.coral),
                      if (udpBlocked) const Tag('UDP 受限', color: Hue.coral),
                      if (node.isTunnel && !suspect) const Tag('易被識別'),
                    ],
                  ),
                ],
              ),
            ),
            latency,
          ],
        ),
      ),
    );
  }
}
