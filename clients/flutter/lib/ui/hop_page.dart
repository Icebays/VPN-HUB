import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../geo.dart';
import '../models.dart';
import 'glass.dart';
import 'theme.dart';

/// Multi Hop (advanced): the exit traffic goes on to from the hub, and
/// what hops on this device.
class HopPage extends StatefulWidget {
  const HopPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<HopPage> createState() => _HopPageState();
}

class _HopPageState extends State<HopPage> {
  AppController get c => widget.controller;
  World? _world;
  final _domain = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    World.load().then((w) {
      if (mounted) setState(() => _world = w);
    });
  }

  @override
  void dispose() {
    _domain.dispose();
    super.dispose();
  }

  String _label(HopExit? e) => hopExitLabel(e, e?.country == null ? null : _world?.countryName(Spot(country: e!.country)));

  void _say(String m, {bool bad = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: bad ? Hue.coral : null));
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    List<HopExit> list;
    try {
      list = await c.hopExits();
    } catch (e) {
      _say('$e', bad: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _ExitPicker(exits: list, current: c.active?.hopExit?.id, label: _label),
      ),
    );
    if (id == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await c.setHopExit(id);
      final e = c.active?.hopExit;
      if (e != null && e.error != null) {
        _say('出口未能連線：${e.error}', bad: true);
      } else {
        _say(id.isEmpty ? '已取消多跳' : '已改用 ${_label(e)}');
      }
    } catch (e) {
      _say('$e', bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mode(HopMode m, [List<String>? domains]) => c.setHopMode(m, domains ?? c.settings.hopDomains);

  void _addDomain() {
    final parts = _domain.text.split(RegExp(r'[\s,，]+'));
    final ok = [for (final p in parts) ?cleanDomain(p)];
    if (ok.isEmpty) {
      _say('請輸入網域，例如 netflix.com', bad: true);
      return;
    }
    _domain.clear();
    _mode(c.settings.hopMode, [...c.settings.hopDomains, ...ok]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('多跳')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final p = c.active;
          final s = c.settings;
          final e = p?.hopExit;
          if (p == null || !p.hopEnabled) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text('管理員未為這個訂閱開啟多跳。', textAlign: TextAlign.center),
              ),
            );
          }
          final listed = s.hopMode == HopMode.only || s.hopMode == HopMode.except;
          return ListView(
            padding: EdgeInsets.fromLTRB(18, 8, 18, MediaQuery.paddingOf(context).bottom + 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
                child: Text('先連到「${p.name}」，再經它去另一個國家的伺服器。網站看到的是出口的國家。', style: t.bodyMedium?.copyWith(height: 1.5)),
              ),
              Card(
                child: ListTile(
                  leading: Icon(Icons.public, color: e == null ? null : (e.ready && e.error == null ? Hue.ok : Hue.amber)),
                  title: Text(e == null ? '選擇出口' : _label(e)),
                  subtitle: Text(
                    e == null
                        ? 'NordVPN、Surfshark 或管理員提供的伺服器'
                        : e.error != null
                        ? '未能連線：${e.error}'
                        : !e.ready
                        ? '準備中'
                        : '${e.providerLabel}${e.server == null ? '' : '，經 ${e.server}'}',
                  ),
                  trailing: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right),
                  onTap: _busy ? null : _pick,
                ),
              ),
              const SectionTitle('這部裝置'),
              Card(
                child: RadioGroup<HopMode>(
                  groupValue: s.hopMode,
                  onChanged: (m) => m == null ? null : _mode(m),
                  child: const Column(
                    children: [
                      RadioListTile(value: HopMode.all, title: Text('全部經出口'), subtitle: Text('經 VPN 的流量都去出口國家')),
                      RadioListTile(value: HopMode.only, title: Text('只限以下網域'), subtitle: Text('例如只讓串流網站去出口國家')),
                      RadioListTile(value: HopMode.except, title: Text('以下網域以外'), subtitle: Text('例如銀行網站留在主機所在地')),
                      RadioListTile(value: HopMode.off, title: Text('不使用多跳'), subtitle: Text('這部裝置只經主機，其他裝置照用自己的設定')),
                    ],
                  ),
                ),
              ),
              if (listed) ...[
                SectionTitle(s.hopMode == HopMode.only ? '經出口的網域' : '不經出口的網域'),
                Card(
                  child: Column(
                    children: [
                      for (final d in s.hopDomains)
                        ListTile(
                          dense: true,
                          title: Text(d),
                          subtitle: const Text('包括所有子網域'),
                          trailing: IconButton(
                            icon: Icon(Icons.close, color: Hue.muted),
                            tooltip: '移除',
                            onPressed: () => _mode(s.hopMode, [...s.hopDomains]..remove(d)),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _domain,
                                keyboardType: TextInputType.url,
                                autocorrect: false,
                                decoration: const InputDecoration(hintText: '例如 netflix.com', isDense: true),
                                onSubmitted: (_) => _addDomain(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GlassAction(label: '加入', symbol: 'plus', icon: Icons.add, onPressed: _addDomain),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (s.hopMode == HopMode.only && s.hopDomains.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text('未加入網域：暫時沒有流量經出口。', style: t.bodySmall?.copyWith(color: Hue.amber)),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                child: Text('多跳會較慢，因為多經一部伺服器。路由器的裝置可以在「路由器 → 裝置」逐部設定。', style: t.bodySmall?.copyWith(color: Hue.muted, height: 1.5)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Every exit, searchable, grouped by country.
class _ExitPicker extends StatefulWidget {
  const _ExitPicker({required this.exits, required this.current, required this.label});
  final List<HopExit> exits;
  final String? current;
  final String Function(HopExit?) label;

  @override
  State<_ExitPicker> createState() => _ExitPickerState();
}

class _ExitPickerState extends State<_ExitPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = [
      for (final e in widget.exits)
        if (q.isEmpty || '${widget.label(e)} ${e.countryName ?? ''} ${e.city ?? ''} ${e.country ?? ''} ${e.providerLabel}'.toLowerCase().contains(q)) e,
    ]..sort((a, b) => widget.label(a).compareTo(widget.label(b)));
    return Scaffold(
      appBar: AppBar(
        title: const Text('選擇出口'),
        actions: [if (widget.current != null) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('取消多跳'))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              autofocus: false,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '搜尋國家或城市', isDense: true),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('沒有符合的出口'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final sel = e.id == widget.current;
                      return ListTile(
                        leading: Text(_flag(e.country), style: const TextStyle(fontSize: 22)),
                        title: Text(widget.label(e)),
                        subtitle: Text('${e.providerLabel}${e.load == null ? '' : '，負載 ${e.load}%'}'),
                        trailing: sel ? Icon(Icons.check, color: Hue.accent) : null,
                        selected: sel,
                        onTap: () => Navigator.pop(context, e.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// The country's flag emoji, or a globe.
  static String _flag(String? cc) {
    if (cc == null || cc.length != 2) return '🌐';
    final u = cc.toUpperCase().codeUnits;
    return String.fromCharCodes([0x1F1E6 + u[0] - 65, 0x1F1E6 + u[1] - 65]);
  }
}
