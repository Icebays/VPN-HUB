import 'dart:io' show Platform;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// iOS 26 or later: buttons, switches, segmented controls and the tab bar
/// are UIKit's own Liquid Glass controls (cupertino_native_better). Older
/// iOS, Android and the desktops keep the Flutter-drawn navy controls.
bool get iosGlass => Platform.isIOS && PlatformVersion.shouldUseNativeGlass;

/// The height of the big buttons in the connection box.
const double actionHeight = 52;

/// A full-width action: Liquid Glass on iOS 26, a navy pill elsewhere.
/// [prominent] is the main action (tinted glass / filled).
class GlassAction extends StatelessWidget {
  const GlassAction({super.key, required this.label, required this.onPressed, this.prominent = false, this.symbol, this.icon, this.danger = false});
  final String label;
  final VoidCallback? onPressed;
  final bool prominent;

  /// Red tint for "disconnect".
  final bool danger;

  /// SF Symbol on iOS, Material icon elsewhere.
  final String? symbol;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (iosGlass) {
      return SizedBox(
        height: actionHeight,
        width: double.infinity,
        child: CNButton(
          label: label,
          icon: symbol == null ? null : CNSymbol(symbol!, size: 17),
          enabled: onPressed != null,
          onPressed: onPressed,
          tint: prominent ? (danger ? Hue.coral : Hue.fill) : null,
          config: CNButtonConfig(
            style: prominent ? CNButtonStyle.prominentGlass : CNButtonStyle.glass,
            minHeight: actionHeight,
            labelFontWeight: FontWeight.w600,
            labelFontSize: 17,
          ),
        ),
      );
    }
    // Two of these share a row: on a narrow phone a long label shrinks.
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: icon == null ? Text(label) : Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20), const SizedBox(width: 8), Text(label)]),
    );
    if (prominent) {
      return FilledButton(
        style: danger ? FilledButton.styleFrom(backgroundColor: Hue.coral, foregroundColor: Colors.white) : null,
        onPressed: onPressed,
        child: child,
      );
    }
    return OutlinedButton(onPressed: onPressed, child: child);
  }
}

/// A button that opens a short menu of choices (pause for 15 min …).
class GlassMenuAction extends StatelessWidget {
  const GlassMenuAction({super.key, required this.label, required this.items, required this.onSelected, this.symbol, this.icon, this.enabled = true});
  final String label;
  final List<String> items;
  final ValueChanged<int> onSelected;
  final String? symbol;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (iosGlass) {
      return SizedBox(
        height: actionHeight,
        width: double.infinity,
        child: CNPopupMenuButton(
          buttonLabel: label,
          buttonIcon: symbol == null ? null : CNSymbol(symbol!, size: 17),
          buttonStyle: CNButtonStyle.glass,
          height: actionHeight,
          labelFontWeight: FontWeight.w600,
          labelFontSize: 17,
          items: [for (final i in items) CNPopupMenuItem(label: i)],
          onSelected: enabled ? onSelected : (_) {},
        ),
      );
    }
    return MenuAnchor(
      menuChildren: [for (final (i, l) in items.indexed) MenuItemButton(onPressed: () => onSelected(i), child: Text(l))],
      builder: (context, menu, _) => OutlinedButton.icon(
        onPressed: enabled ? () => menu.isOpen ? menu.close() : menu.open() : null,
        icon: Icon(icon ?? Icons.more_horiz, size: 20),
        label: Text(label),
      ),
    );
  }
}

/// A segmented control: UISegmentedControl on iOS 26, Material elsewhere.
class GlassSegments extends StatelessWidget {
  const GlassSegments({super.key, required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (iosGlass) {
      return SizedBox(
        width: double.infinity,
        child: CNSegmentedControl(labels: labels, selectedIndex: index, onValueChanged: onChanged, height: 34),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [
          for (final (i, l) in labels.indexed)
            ButtonSegment(
              value: i,
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(l)),
            ),
        ],
        selected: {index},
        onSelectionChanged: (v) => onChanged(v.first),
      ),
    );
  }
}

/// A switch: UISwitch on iOS 26, Material elsewhere.
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (iosGlass) {
      return SizedBox(
        width: 64,
        child: CNSwitch(value: value, enabled: onChanged != null, onChanged: onChanged ?? (_) {}, color: Hue.fill),
      );
    }
    return Switch(value: value, onChanged: onChanged);
  }
}

/// A list row with a title, an optional subtitle and a [GlassSwitch]
/// (SwitchListTile with the native switch on iOS 26).
class GlassSwitchTile extends StatelessWidget {
  const GlassSwitchTile({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (!iosGlass) return SwitchListTile(title: title, subtitle: subtitle, value: value, onChanged: onChanged);
    return ListTile(
      title: title,
      subtitle: subtitle,
      trailing: GlassSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}
