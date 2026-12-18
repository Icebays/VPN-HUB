import 'package:material_ui/material_ui.dart';

import '../router_client.dart';
import 'theme.dart';

/// Colour of a device's mode tag.
Color modeColor(DeviceMode m) => switch (m) {
  DeviceMode.global => Hue.accent,
  DeviceMode.split => Hue.muted,
  DeviceMode.direct => Hue.amber,
};

/// Picks how the router treats one device, and its name. Returns the new
/// mode and name, or null when cancelled.
Future<(DeviceMode, String)?> showDeviceSheet(BuildContext context, LanDevice d, {required bool bypassCn, bool mine = false}) {
  return showModalBottomSheet<(DeviceMode, String)>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _DeviceSheet(device: d, bypassCn: bypassCn, mine: mine),
  );
}

class _DeviceSheet extends StatefulWidget {
  const _DeviceSheet({required this.device, required this.bypassCn, required this.mine});
  final LanDevice device;
  final bool bypassCn, mine;

  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  late DeviceMode _mode = widget.device.mode;
  late final _name = TextEditingController(text: widget.device.name.isNotEmpty ? widget.device.name : widget.device.hostname);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _help(DeviceMode m) => switch (m) {
    DeviceMode.split when !widget.bypassCn => '跟路由器的分流規則。「國內網站直連」已關閉，目前等同全局',
    DeviceMode.split => '國內網站直連，其他經 VPN（跟路由器設定）',
    _ => m.help,
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = widget.device;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(d.label, style: t.titleLarge),
            const SizedBox(height: 4),
            Text([if (widget.mine) '這部裝置', if (d.ip.isNotEmpty) d.ip, d.mac.toUpperCase()].join('　'), style: t.bodySmall?.copyWith(color: Hue.muted)),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              maxLength: 40,
              decoration: const InputDecoration(labelText: '名稱', counterText: ''),
            ),
            const SizedBox(height: 16),
            for (final m in DeviceMode.values) ...[
              _ModeOption(mode: m, help: _help(m), selected: _mode == m, onTap: () => setState(() => _mode = m)),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.of(context).pop((_mode, _name.text.trim())), child: const Text('儲存')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({required this.mode, required this.help, required this.selected, required this.onTap});
  final DeviceMode mode;
  final String help;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: selected ? Hue.fill.withValues(alpha: Hue.p.dark ? .35 : .08) : Hue.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? Hue.fill : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(switch (mode) {
                DeviceMode.global => Icons.public,
                DeviceMode.split => Icons.call_split,
                DeviceMode.direct => Icons.wifi,
              }, color: selected ? Hue.accent : Hue.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mode.label, style: t.titleSmall),
                    const SizedBox(height: 2),
                    Text(help, style: t.bodySmall?.copyWith(color: Hue.muted, height: 1.4)),
                  ],
                ),
              ),
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? Hue.accent : Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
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

/// Asks for a domain and which list it goes on: (domain, viaVpn).
Future<(String, bool)?> showAddDomainDialog(BuildContext context) {
  return showDialog<(String, bool)>(context: context, builder: (_) => const _AddDomainDialog());
}

class _AddDomainDialog extends StatefulWidget {
  const _AddDomainDialog();

  @override
  State<_AddDomainDialog> createState() => _AddDomainDialogState();
}

class _AddDomainDialogState extends State<_AddDomainDialog> {
  final _text = TextEditingController();
  bool _vpn = true;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final v = normaliseDomain(_text.text);
    if (!validDomain(v)) {
      setState(() => _error = '請輸入網域（如 netflix.com）或 IP');
      return;
    }
    Navigator.of(context).pop((v, _vpn));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('新增網域規則'),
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
              decoration: InputDecoration(labelText: '網域或 IP', hintText: 'netflix.com', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 6),
            Text('包括所有子網域，例如 netflix.com 亦包括 www.netflix.com。', style: t.bodySmall?.copyWith(color: Hue.muted)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('經 VPN')),
                  ButtonSegment(value: false, label: Text('不經 VPN')),
                ],
                selected: {_vpn},
                onSelectionChanged: (v) => setState(() => _vpn = v.first),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('新增')),
      ],
    );
  }
}
