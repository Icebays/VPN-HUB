import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../geo.dart';
import '../models.dart';
import 'flag.dart';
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
    await pickHopExit(context, c);
    if (mounted) setState(() => _busy = false);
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
                  leading: FlagIcon(e?.country, width: 32),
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

/// Lets the user pick the Multi Hop exit from the hub's list (about 100
/// countries, several hundred cities) and saves it. Used by the 多跳 page
/// and the 國家 row on the home card.
Future<void> pickHopExit(BuildContext context, AppController c) async {
  await pickExit(
    context,
    load: c.hopExits,
    current: c.active?.hopExit?.id,
    save: (id) async {
      await c.setHopExit(id);
      return c.active?.hopExit;
    },
  );
}

/// Shows the exits [load] returns and saves the one picked with [save],
/// which returns the exit now in use. Also used for a router's exit and,
/// by an admin, for a user's. True when something was saved.
Future<bool> pickExit(
  BuildContext context, {
  required Future<List<HopExit>> Function() load,
  required String? current,
  required Future<HopExit?> Function(String id) save,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String m, {bool bad = false}) => messenger?.showSnackBar(SnackBar(content: Text(m), backgroundColor: bad ? Hue.coral : null));
  final World? world = await World.load().then<World?>((w) => w, onError: (_) => null);
  String countryName(String? code) => code == null ? '' : world?.countryName(Spot(country: code)) ?? code;
  String label(HopExit? e) => hopExitLabel(e, e?.country == null ? null : countryName(e!.country));
  List<HopExit> list;
  try {
    list = await load();
  } catch (e) {
    say('$e', bad: true);
    return false;
  }
  if (!context.mounted) return false;
  final id = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => _ExitPicker(exits: list, current: current, label: label, countryName: countryName),
    ),
  );
  if (id == null) return false;
  try {
    final e = await save(id);
    if (e != null && e.error != null) {
      say('出口未能連線：${e.error}', bad: true);
    } else {
      say(id.isEmpty ? '已取消多跳' : '已改用 ${label(e ?? list.where((x) => x.id == id).firstOrNull)}');
    }
    return true;
  } catch (e) {
    say('$e', bad: true);
    return false;
  }
}

/// Every exit: recommended countries first, then by continent; each
/// country picks its least busy server, or opens to show its cities.
/// Searching lists matching cities directly.
class _ExitPicker extends StatefulWidget {
  const _ExitPicker({required this.exits, required this.current, required this.label, required this.countryName});
  final List<HopExit> exits;
  final String? current;
  final String Function(HopExit?) label;
  final String Function(String?) countryName;

  @override
  State<_ExitPicker> createState() => _ExitPickerState();
}

class _ExitPickerState extends State<_ExitPicker> {
  String _q = '';
  final _open = <String>{};
  late final Map<String, List<HopExit>> _byCountry = () {
    final m = <String, List<HopExit>>{};
    for (final e in widget.exits) {
      m.putIfAbsent(e.country ?? '', () => []).add(e);
    }
    for (final l in m.values) {
      l.sort((a, b) => (a.city ?? a.id).compareTo(b.city ?? b.id));
    }
    return m;
  }();

  String _country(String code) => code.isEmpty ? '自訂出口' : widget.countryName(code);

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final rows = <Object>[];
    if (q.isEmpty) {
      final rec = [
        for (final c in hopRecommended)
          if (_byCountry.containsKey(c)) c,
      ];
      if (rec.isNotEmpty) {
        rows.add('推薦');
        rows.addAll(rec.map((c) => ('rec', c)));
      }
      for (final region in hopRegions) {
        final codes = [
          for (final c in _byCountry.keys)
            if (hopRegion(c) == region) c,
        ]..sort((a, b) => a.compareTo(b));
        if (codes.isEmpty) continue;
        rows.add('$region（${codes.length}）');
        for (final c in codes) {
          rows.add(('all', c));
          if (_open.contains(c)) rows.addAll(_byCountry[c]!);
        }
      }
    } else {
      final hits = [
        for (final e in widget.exits)
          if ('${widget.label(e)} ${e.countryName ?? ''} ${e.city ?? ''} ${e.country ?? ''} ${e.providerLabel}'.toLowerCase().contains(q)) e,
      ]..sort((a, b) => widget.label(a).compareTo(widget.label(b)));
      rows.addAll(hits);
    }
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('選擇出口國家（${_byCountry.length}）'),
        actions: [if (widget.current != null) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('取消多跳'))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '搜尋國家或城市', isDense: true),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('沒有符合的出口'))
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) => switch (rows[i]) {
                      final String head => Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                        child: Text(head, style: t.labelLarge?.copyWith(color: Hue.muted)),
                      ),
                      (final String kind, final String code) => _countryTile(code, keyed: kind),
                      final HopExit e => _exitTile(e, nested: q.isEmpty),
                      _ => const SizedBox.shrink(),
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _countryTile(String code, {required String keyed}) {
    final list = _byCountry[code]!;
    final best = hopBest(list);
    final here = list.any((e) => e.id == widget.current);
    final open = _open.contains(code);
    final many = list.length > 1;
    return ListTile(
      key: ValueKey('$keyed-$code'),
      leading: FlagIcon(code.isEmpty ? null : code, width: 32),
      title: Text(_country(code)),
      subtitle: Text(
        many
            ? '${list.length} 個地點${best.load == null ? '' : ' · 最低負載 ${best.load}%'}'
            : '${best.providerLabel}${best.load == null ? '' : ' · 負載 ${best.load}%'}',
      ),
      selected: here,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (here) Icon(Icons.check, color: Hue.accent),
          if (many && keyed == 'all')
            IconButton(
              tooltip: open ? '收起城市' : '顯示城市',
              icon: Icon(open ? Icons.expand_less : Icons.expand_more),
              onPressed: () => setState(() => open ? _open.remove(code) : _open.add(code)),
            ),
        ],
      ),
      onTap: () => Navigator.pop(context, best.id),
    );
  }

  Widget _exitTile(HopExit e, {required bool nested}) {
    final sel = e.id == widget.current;
    final city = e.city ?? (e.provider == 'wireguard' ? widget.label(e) : e.id);
    return ListTile(
      contentPadding: EdgeInsets.only(left: nested ? 64 : 16, right: 16),
      leading: nested ? null : FlagIcon(e.country, width: 32),
      title: Text(nested ? city : widget.label(e)),
      subtitle: Text('${e.providerLabel}${e.load == null ? '' : ' · 負載 ${e.load}%'}${e.ready ? '' : ' · 準備中'}'),
      trailing: sel ? Icon(Icons.check, color: Hue.accent) : null,
      selected: sel,
      onTap: () => Navigator.pop(context, e.id),
    );
  }
}
