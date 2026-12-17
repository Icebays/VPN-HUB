import 'dart:math' as math;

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
            final hero = _Hero(controller: c);
            final network = _NetworkCard(controller: c);
            final lines = p == null ? const <Widget>[] : _lines(context, p);
            final activity = _activity(context);
            return RefreshIndicator(
              color: Hue.beacon,
              onRefresh: c.connected ? c.evaluate : () async {},
              child: ListView(
                padding: EdgeInsets.fromLTRB(wide ? 32 : 18, 18, wide ? 32 : 18, 32),
                children: [
                  _Header(profile: p, mark: !wide),
                  if (c.message != null) _Message(text: c.message!),
                  if (c.lanRouter != null) _RouterCard(controller: c),
                  if (p == null)
                    const _Empty()
                  else if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: Column(children: [hero, const SizedBox(height: 8), network])),
                        const SizedBox(width: 32),
                        Expanded(
                          flex: 6,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...lines, ...activity]),
                        ),
                      ],
                    )
                  else ...[
                    hero,
                    network,
                    ...lines,
                    ...activity,
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ---- lines (nodes) ----

  List<Widget> _lines(BuildContext context, Profile p) {
    final c = controller;
    final d = c.diagnosis;
    final findings = d?.findings ?? const <Finding>[];
    final suspect = {for (final f in findings) ?f.node?.tag};
    final suspectProto = {
      for (final f in findings)
        if (f.kind == FindingKind.protocol) ?f.node?.proto,
    };
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    return [
      SectionTitle(
        '線路',
        trailing: c.connected
            ? TextButton.icon(
                onPressed: c.evaluating ? null : c.evaluate,
                icon: c.evaluating
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Hue.beacon))
                    : const Icon(Icons.radar, size: 18),
                label: Text(c.evaluating ? '偵測中' : '重新偵測'),
              )
            : null,
      ),
      Card(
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
                onTap: c.connected ? () => c.selectNode(n.tag) : null,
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
    ];
  }

  List<Widget> _activity(BuildContext context) {
    final ev = controller.events.take(6).toList();
    if (ev.isEmpty) return const [];
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return [
      const SectionTitle('最近動態'),
      for (final e in ev)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 48, child: Text(hm(e.time), style: Theme.of(context).textTheme.bodySmall)),
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(top: 6, right: 10),
                decoration: BoxDecoration(shape: BoxShape.circle, color: e.warn ? Hue.beacon : Hue.line),
              ),
              Expanded(child: Text(e.text)),
            ],
          ),
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile, this.mark = true});
  final Profile? profile;

  /// The desktop layout shows the mark in the navigation rail instead.
  final bool mark;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final t = Theme.of(context).textTheme;
    String date(DateTime d) => '${d.year}/${d.month}/${d.day}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          if (mark) ...[const BrandMark(size: 28), const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p?.name ?? 'VPN-HUB', style: t.titleMedium, overflow: TextOverflow.ellipsis),
                if (p != null) Text(p.expiresAt == null ? '永久有效' : '有效至 ${date(p.expiresAt!.toLocal())}', style: t.bodySmall),
              ],
            ),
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
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Hue.signal.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, color: Hue.signal, size: 20),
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
        const BrandMark(size: 72),
        const SizedBox(height: 20),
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
        icon: const Icon(Icons.pause, size: 18),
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
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: Hue.glass.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.router, color: Hue.glass),
              ),
              const SizedBox(width: 14),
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
              Text(paired != null ? '管理' : '配對', style: t.labelLarge?.copyWith(color: Hue.beacon)),
              const Icon(Icons.chevron_right, color: Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- hero: the beacon ----------

class _Hero extends StatelessWidget {
  const _Hero({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final pausedNow = c.paused && !c.connected && c.status != CoreStatus.connecting;
    final (title, color) = pausedNow
        ? (c.autoPaused ? ('由路由器保護', Hue.glass) : ('已暫停', Hue.muted))
        : switch (c.status) {
            CoreStatus.connected => ('已連接', Hue.beacon),
            CoreStatus.connecting => ('連接中…', Hue.text),
            CoreStatus.stopping => ('斷開中…', Hue.text),
            CoreStatus.error => ('連接失敗', Hue.signal),
            CoreStatus.stopped => ('未連接', Hue.text),
            CoreStatus.paused => ('已暫停', Hue.muted),
          };
    String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final subtitle = c.connected
        ? (null)
        : pausedNow
        ? (c.autoPaused ? '「${c.lanRouter?.name ?? '路由器'}」已為整個網絡翻牆，離開後自動恢復' : '${hm(c.pausedUntil!)} 自動恢復')
        : '按下開始連接';
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    final node = current == null ? null : c.active?.nodeByTag(current);
    final delay = current == null ? null : c.delays[current];
    final route = node == null ? null : '${NodeInfo.protoLabel(node.proto)}  ·  ${node.portLabel}${delay != null ? '  ·  $delay ms' : ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          _Beacon(controller: c),
          const SizedBox(height: 18),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(
              title,
              key: ValueKey(title),
              style: t.headlineSmall?.copyWith(color: color),
            ),
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(
              c.connected ? (route ?? '正在挑選線路…') : subtitle!,
              key: ValueKey(c.connected ? route : subtitle),
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: Hue.muted),
            ),
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: pausedNow
                ? FilledButton.icon(onPressed: c.busy ? null : c.resume, icon: const Icon(Icons.play_arrow), label: const Text('立即恢復'))
                : c.connected
                ? _PauseButton(controller: c)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// The connect button: a lamp whose beam sweeps while connected.
class _Beacon extends StatefulWidget {
  const _Beacon({required this.controller});
  final AppController controller;

  @override
  State<_Beacon> createState() => _BeaconState();
}

class _BeaconState extends State<_Beacon> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  void _sync() {
    final c = widget.controller;
    final moving = c.connected || c.status == CoreStatus.connecting;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (moving && !reduce) {
      if (!_spin.isAnimating) _spin.repeat();
    } else if (_spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    _sync();
    final on = c.connected;
    final working = c.busy || c.status == CoreStatus.connecting || c.status == CoreStatus.stopping;
    return Semantics(
      button: true,
      label: on
          ? '斷開'
          : c.paused
          ? '恢復'
          : '連接',
      child: GestureDetector(
        onTap: working ? null : c.toggle,
        child: MouseRegion(
          cursor: working ? SystemMouseCursors.basic : SystemMouseCursors.click,
          child: SizedBox.square(
            dimension: 200,
            child: AnimatedBuilder(
              animation: _spin,
              builder: (context, _) => CustomPaint(
                painter: _BeaconPainter(angle: _spin.value * 2 * math.pi, on: on, working: working, error: c.status == CoreStatus.error),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? Hue.beacon : Hue.deck2,
                      boxShadow: on ? [BoxShadow(color: Hue.beacon.withValues(alpha: .35), blurRadius: 36)] : null,
                    ),
                    child: working
                        ? const Padding(
                            padding: EdgeInsets.all(34),
                            child: CircularProgressIndicator(strokeWidth: 3, color: Hue.text),
                          )
                        : Icon(Icons.power_settings_new, size: 44, color: on ? Hue.beaconInk : Hue.text),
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

class _BeaconPainter extends CustomPainter {
  _BeaconPainter({required this.angle, required this.on, required this.working, required this.error});
  final double angle;
  final bool on, working, error;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final ringColor = error ? Hue.signal.withValues(alpha: .6) : Hue.line;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = ringColor;
    canvas.drawCircle(c, r - 2, ring);
    canvas.drawCircle(c, r - 26, ring..color = ringColor.withValues(alpha: .5));
    if (!(on || working)) return;
    // Beam: a soft wedge that sweeps around the lamp.
    final rect = Rect.fromCircle(center: c, radius: r - 2);
    final beam = Paint()
      ..shader = SweepGradient(
        colors: [
          Hue.beacon.withValues(alpha: 0),
          Hue.beacon.withValues(alpha: on ? .42 : .2),
          Hue.beacon.withValues(alpha: 0),
        ],
        stops: const [0.0, 0.09, 0.1],
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawCircle(c, r - 2, beam);
    // A bright tick on the outer ring where the beam points.
    final a = angle + math.pi * 2 * 0.09;
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(
      c + dir * (r - 8),
      c + dir * (r + 1),
      Paint()
        ..color = Hue.beacon
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BeaconPainter old) => old.angle != angle || old.on != on || old.working != working || old.error != error;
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
      NetCondition.normal => ('正常', Hue.glass, null),
      NetCondition.udpRestricted => ('UDP 受限', Hue.beacon, '這個網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。'),
      NetCondition.serverUnreachable => ('伺服器無法連接', Hue.signal, '本機可以上網，但所有線路都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。'),
      NetCondition.offline => ('本機沒有網絡', Hue.signal, '請檢查 Wi-Fi 或流動數據。'),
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
            SizedBox(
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
            ),
            const SizedBox(height: 10),
            Text(switch (c.settings.selection) {
              SelectionMode.smart => '按成功率、延遲、穩定度和防識別能力為目前網絡挑選協議，網絡變更時重新評估。${c.connected ? ago(c.lastEvaluated) : ''}',
              SelectionMode.auto => '只按延遲挑選最快的線路。',
              SelectionMode.manual => '使用你在下方點選的線路。',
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
      latency = Text('逾時', style: t.bodyMedium?.copyWith(color: Hue.signal));
    } else {
      latency = Text(
        '$delay ms',
        style: t.bodyMedium?.copyWith(color: delay! < 250 ? Hue.glass : Hue.beacon, fontWeight: FontWeight.w500),
      );
    }
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        color: inUse ? Hue.deck2 : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 3,
              height: 34,
              margin: const EdgeInsets.only(right: 13),
              decoration: BoxDecoration(
                color: inUse ? Hue.beacon : Colors.transparent,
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
                      if (best) const Tag('最佳', color: Hue.beacon),
                      if (suspect) const Tag('疑似被封', color: Hue.signal),
                      if (udpBlocked) const Tag('UDP 受限', color: Hue.signal),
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
