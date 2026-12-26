import 'package:material_ui/material_ui.dart';

import '../router_client.dart';
import 'settings_kit.dart';
import 'theme.dart';
import '../i18n.dart';

/// Colour of a device's mode tag.
Color modeColor(DeviceMode m) => switch (m) {
  DeviceMode.global => Hue.accent,
  DeviceMode.split => Hue.muted,
  DeviceMode.direct => Hue.amber,
  DeviceMode.hop => hopColour,
};

/// Multi Hop's colour (the exit line on the map too).
const hopColour = Color(0xFF7C6CF2);

/// Where a domain rule sends traffic.
enum DomainTarget { proxy, hop, direct }

/// What was changed about a device; [net] is for the router's `device_net`
/// (pause, schedule), null when that stays.
typedef DeviceEdit = ({DeviceMode mode, String name, Map<String, Object?>? net});

/// How the router treats one device: its name, its way out, a pause and a
/// daily time without internet. Null when cancelled.
Future<DeviceEdit?> showDeviceSheet(
  BuildContext context,
  LanDevice d, {
  required bool bypassCn,
  bool abroad = false,
  bool vpn = true,
  bool mine = false,
  bool multiHop = false,
  bool net = true,
}) => Navigator.of(context).push<DeviceEdit>(
  MaterialPageRoute(
    builder: (_) => _DevicePage(device: d, bypassCn: bypassCn, abroad: abroad, vpn: vpn, mine: mine, multiHop: multiHop, net: net),
  ),
);

class _DevicePage extends StatefulWidget {
  const _DevicePage({
    required this.device,
    required this.bypassCn,
    required this.abroad,
    required this.vpn,
    required this.mine,
    required this.multiHop,
    required this.net,
  });
  final LanDevice device;
  final bool bypassCn, abroad, vpn, mine, multiHop, net;

  @override
  State<_DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends RouterFormState<_DevicePage> {
  LanDevice get d => widget.device;
  late DeviceMode _mode = d.mode;
  late final _name = TextEditingController(text: d.name.isNotEmpty ? d.name : d.hostname);
  late bool _timed = d.schedule?['enabled'] == true;
  late String _from = d.schedule?['from'] as String? ?? '23:00', _to = d.schedule?['to'] as String? ?? '07:00';
  late final Set<int> _days = {
    for (final v in (d.schedule?['days'] as List?) ?? const [0, 1, 2, 3, 4, 5, 6]) (v as num).toInt(),
  };
  bool _timeChanged = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _help(DeviceMode m) => switch (m) {
    DeviceMode.split when widget.abroad => tr('只有自訂規則不經 VPN，其他等同全局'),
    DeviceMode.split when !widget.bypassCn => tr('「國內網站直連」已關閉，目前等同全局'),
    DeviceMode.split => tr('國內網站直連，其他經 VPN'),
    DeviceMode.hop when !widget.multiHop => tr('管理員未開啟多跳，暫時等同全局'),
    DeviceMode.hop => tr('經主機再到出口國家'),
    DeviceMode.global => tr('全部經 VPN'),
    DeviceMode.direct => tr('不經 VPN'),
  };

  void _close(Map<String, Object?>? net) => Navigator.of(context).pop((mode: _mode, name: _name.text.trim(), net: net));

  void _save() {
    if (_timed && _days.isEmpty) return setState(() => error = tr('請最少選一日'));
    if (_timed && _from == _to) return setState(() => error = tr('開始和結束時間相同'));
    _close(
      _timeChanged
          ? {
              'schedule': {
                'enabled': _timed,
                'from': _from,
                'to': _to,
                'days': [..._days]..sort(),
              },
            }
          : null,
    );
  }

  Future<void> _pick(bool from) async {
    final s = await pickClock(context, from ? _from : _to);
    if (s == null || !mounted) return;
    setState(() {
      from ? _from = s : _to = s;
      _timeChanged = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final (up, down) = d.usage('today');
    final (upMonth, downMonth) = d.usage('month');
    final until = (d.raw['paused_until'] as num? ?? 0).toInt();
    return page(
      d.label,
      [
        Group(
          children: [
            FieldRow(tr('名稱'), _name, maxLength: 40),
            SetRow('IP', value: d.online ? d.ip : tr('離線')),
            SetRow(tr('MAC 地址'), value: d.mac.toUpperCase()),
          ],
        ),
        if (widget.vpn)
          Group(
            title: tr('上網方式'),
            children: [
              for (final m in DeviceMode.values)
                if (m != DeviceMode.hop || widget.multiHop || d.mode == DeviceMode.hop)
                  SetRow(
                    m.label,
                    detail: _help(m),
                    chevron: false,
                    trailing: Icon(Icons.check, color: _mode == m ? Hue.accent : Colors.transparent),
                    onTap: () => setState(() => _mode = m),
                  ),
            ],
          ),
        if (widget.net) ...[
          Group(
            footer: d.paused && until > 0 ? tr('{} 恢復', [clock(DateTime.fromMillisecondsSinceEpoch(until * 1000))]) : null,
            children: [
              if (d.paused)
                SetRow(tr('恢復上網'), chevron: false, onTap: () => _close({'paused': false}))
              else
                PickRow(
                  tr('暫停上網'),
                  options: {30: tr('30 分鐘'), 60: tr('1 小時'), 120: tr('2 小時'), 0: tr('直到我恢復'), -1: tr('沒有暫停')},
                  value: -1,
                  onChanged: (m) => m < 0 ? null : _close({'paused': true, 'minutes': m}),
                ),
            ],
          ),
          Group(
            children: [
              SwitchRow(
                tr('定時斷網'),
                value: _timed,
                onChanged: (v) => setState(() {
                  _timed = v;
                  _timeChanged = true;
                }),
              ),
              if (_timed) ...[
                SetRow(tr('開始'), value: _from, onTap: () => _pick(true)),
                SetRow(tr('結束'), value: _to, onTap: () => _pick(false)),
                DaysRow(
                  days: _days,
                  onTap: (i) => setState(() {
                    _days.contains(i) ? _days.remove(i) : _days.add(i);
                    _timeChanged = true;
                  }),
                ),
              ],
            ],
          ),
          Group(
            title: tr('用量'),
            children: [
              SetRow(tr('今日'), value: '↓ ${bytesText(down)}  ↑ ${bytesText(up)}'),
              SetRow(tr('本月'), value: '↓ ${bytesText(downMonth)}  ↑ ${bytesText(upMonth)}'),
            ],
          ),
        ],
      ],
      action: tr('儲存'),
      onAction: _save,
    );
  }
}

/// Asks for a time of day: "04:30".
Future<String?> pickClock(BuildContext context, String now) async {
  final v = now.split(':');
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: int.parse(v[0]), minute: int.parse(v[1])),
  );
  return t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// The days of the week, any of them; Sunday is 0.
class DaysRow extends StatelessWidget {
  const DaysRow({super.key, required this.days, required this.onTap});
  final Set<int> days;
  final void Function(int day) onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final (i, n) in [tr('日'), tr('一'), tr('二'), tr('三'), tr('四'), tr('五'), tr('六')].indexed) _Day(n, on: days.contains(i), onTap: () => onTap(i)),
      ],
    ),
  );
}

class _Day extends StatelessWidget {
  const _Day(this.name, {required this.on, required this.onTap});
  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Hue.fill : Hue.raised),
        child: Text(name, style: TextStyle(color: on ? Hue.onFill : Hue.text)),
      ),
    ),
  );
}

final _domainRe = RegExp(r'^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?$');
final _ipRe = RegExp(r'^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$|^[0-9a-f:]+:[0-9a-f:]*(/[0-9]{1,3})?$');

/// "https://www.Example.com/path" → "www.example.com"; "*.x.com" → "x.com".
String normaliseDomain(String s) {
  var v = s.trim().toLowerCase().replaceFirst(RegExp(r'^[a-z]+://'), '');
  // A pasted link: keep the host, drop the path and port (an IP range keeps its /prefix).
  if (!_ipRe.hasMatch(v)) v = v.split('/').first.replaceFirst(RegExp(r':\d+$'), '');
  return v.replaceFirst(RegExp(r'^\*?\.'), '');
}

bool validDomain(String v) => _domainRe.hasMatch(v) || _ipRe.hasMatch(v);

/// Asks for a domain and which list it goes on.
Future<(String, DomainTarget)?> showAddDomainDialog(BuildContext context, {bool multiHop = false}) {
  return showDialog<(String, DomainTarget)>(
    context: context,
    builder: (_) => _AddDomainDialog(multiHop: multiHop),
  );
}

class _AddDomainDialog extends StatefulWidget {
  const _AddDomainDialog({required this.multiHop});
  final bool multiHop;

  @override
  State<_AddDomainDialog> createState() => _AddDomainDialogState();
}

class _AddDomainDialogState extends State<_AddDomainDialog> {
  final _text = TextEditingController();
  DomainTarget _to = DomainTarget.proxy;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final v = normaliseDomain(_text.text);
    if (!validDomain(v)) {
      setState(() => _error = tr('請輸入網域（如 netflix.com）或 IP'));
      return;
    }
    Navigator.of(context).pop((v, _to));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(tr('新增網域規則')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(labelText: tr('網域或 IP'), hintText: 'netflix.com', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 6),
            Text(tr('包括所有子網域，例如 netflix.com 亦包括 www.netflix.com。'), style: t.bodySmall?.copyWith(color: Hue.muted)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<DomainTarget>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: DomainTarget.proxy, label: Text(tr('經 VPN'))),
                  if (widget.multiHop) ButtonSegment(value: DomainTarget.hop, label: Text(tr('多跳'))),
                  ButtonSegment(value: DomainTarget.direct, label: Text(tr('不經 VPN'))),
                ],
                selected: {_to},
                onSelectionChanged: (v) => setState(() => _to = v.first),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('取消'))),
        FilledButton(onPressed: _submit, child: Text(tr('新增'))),
      ],
    );
  }
}
