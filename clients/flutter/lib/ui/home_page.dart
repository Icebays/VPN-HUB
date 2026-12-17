import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final p = controller.active;
        final theme = Theme.of(context);
        return RefreshIndicator(
          onRefresh: controller.refreshDelays,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('VPN-HUB', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(p == null ? '尚未導入訂閱' : p.name, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 28),
              Center(child: _ConnectButton(controller: controller)),
              const SizedBox(height: 16),
              Center(child: Text(_statusText(controller), style: theme.textTheme.titleMedium)),
              if (controller.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(controller.message!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              if (p != null) ..._info(context, p),
              if (p != null && p.nodes.isNotEmpty) ..._nodes(context, p),
            ],
          ),
        );
      },
    );
  }

  static String _statusText(AppController c) => switch (c.status) {
    CoreStatus.connected => '已連接',
    CoreStatus.connecting => '連接中…',
    CoreStatus.stopping => '斷開中…',
    CoreStatus.error => '連接失敗',
    CoreStatus.stopped => '未連接',
  };

  List<Widget> _info(BuildContext context, Profile p) {
    String fmt(DateTime? t) => t == null ? '—' : '${t.toLocal()}'.substring(0, 16);
    return [
      Card(
        child: Column(
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.autorenew),
              title: const Text('下次端口輪換'),
              subtitle: Text('${fmt(p.nextRotation)}（連接中會自動更新）'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.event),
              title: const Text('到期'),
              subtitle: Text(p.expiresAt == null ? '永久' : fmt(p.expiresAt)),
            ),
            if (controller.connected)
              ListTile(
                dense: true,
                leading: const Icon(Icons.alt_route),
                title: const Text('目前線路'),
                subtitle: Text(controller.selectedNode == 'auto' ? '自動：${controller.autoNode ?? '—'}' : (controller.selectedNode ?? '—')),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _nodes(BuildContext context, Profile p) {
    final c = controller;
    Widget delayChip(String tag) {
      if (!c.connected) return const SizedBox.shrink();
      if (!c.delays.containsKey(tag)) return const Text('…');
      final d = c.delays[tag];
      final color = d == null
          ? Colors.red
          : d < 300
          ? Colors.green
          : Colors.orange;
      return Text(
        d == null ? '逾時' : '$d ms',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      );
    }

    return [
      Row(
        children: [
          Text('節點', style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          if (c.connected) TextButton.icon(onPressed: c.refreshDelays, icon: const Icon(Icons.speed), label: const Text('測速')),
        ],
      ),
      Card(
        child: RadioGroup<String>(
          groupValue: c.selectedNode ?? 'auto',
          onChanged: (v) {
            if (c.connected && v != null) c.selectNode(v);
          },
          child: Column(
            children: [
              RadioListTile<String>(
                value: 'auto',
                enabled: c.connected,
                title: const Text('自動選擇（推薦）'),
                subtitle: const Text('按延遲自動挑選，被封鎖的端口會自動切走'),
              ),
              for (final n in p.nodes)
                RadioListTile<String>(
                  value: n.tag,
                  enabled: c.connected,
                  title: Text(NodeInfo.protoLabel(n.proto)),
                  subtitle: Text('端口 ${n.portLabel}${n.isTunnel ? ' · 易被識別' : ''}'),
                  secondary: delayChip(n.tag),
                ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _ConnectButton extends StatelessWidget {
  const _ConnectButton({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = controller.connected;
    final working = controller.busy || controller.status == CoreStatus.connecting || controller.status == CoreStatus.stopping;
    return SizedBox(
      width: 168,
      height: 168,
      child: FilledButton(
        style: FilledButton.styleFrom(
          shape: const CircleBorder(),
          backgroundColor: on ? scheme.primary : scheme.surfaceContainerHighest,
          foregroundColor: on ? scheme.onPrimary : scheme.onSurface,
        ),
        onPressed: working ? null : controller.toggle,
        child: working
            ? const SizedBox(width: 48, height: 48, child: CircularProgressIndicator(strokeWidth: 4))
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.power_settings_new, size: 64),
                  const SizedBox(height: 4),
                  Text(on ? '斷開' : '連接', style: const TextStyle(fontSize: 18)),
                ],
              ),
      ),
    );
  }
}
