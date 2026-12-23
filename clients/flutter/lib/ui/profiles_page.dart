import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../core/nfc.dart';
import '../models.dart';
import 'scan_page.dart';
import 'plat.dart';
import 'glass.dart';
import 'nfc_sheet.dart';
import 'theme.dart';
import '../i18n.dart';

class ProfilesPage extends StatelessWidget {
  const ProfilesPage({super.key, required this.controller});
  final AppController controller;

  Future<void> _import(BuildContext context, String link) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final p = await controller.importLink(link);
      messenger.showSnackBar(SnackBar(content: Text(tr('已導入：{}（{} 個節點）', [p.name, p.nodes.length]))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(tr('導入失敗：{}', [e]))));
    }
  }

  Future<void> _paste(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!context.mounted) return;
    final ctrl = TextEditingController(text: text);
    final link = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('導入訂閱')),
        content: TextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(hintText: tr('vpnhub://import?... 或 https://.../s/...'), border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(tr('導入'))),
        ],
      ),
    );
    if (link != null && link.isNotEmpty && context.mounted) await _import(context, link);
  }

  Future<void> _scan(BuildContext context) async {
    final link = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (link != null && context.mounted) await _import(context, link);
  }

  Future<void> _nfc(BuildContext context, NfcStatus st) async {
    if (!st.enabled) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('請先在系統設定開啟 NFC'))));
      return;
    }
    final link = await nfcReceive(context);
    if (link != null && context.mounted) await _import(context, link);
  }

  static final _nfcStatus = Nfc.status();

  @override
  Widget build(BuildContext context) {
    final canScan = Plat.mobile || Plat.isMacOS;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.paddingOf(context).bottom + 28),
        children: [
          PageTitle(tr('訂閱'), lede: tr('從管理員取得二維碼或 vpnhub:// 鏈接。端口輪換後，訂閱會在連接期間自動更新。')),
          Row(
            children: [
              Expanded(
                child: GlassAction(label: tr('貼上鏈接'), symbol: 'doc.on.clipboard', icon: Icons.content_paste, prominent: true, onPressed: () => _paste(context)),
              ),
              if (canScan) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: GlassAction(label: tr('掃描二維碼'), symbol: 'qrcode.viewfinder', icon: Icons.qr_code_scanner, onPressed: () => _scan(context)),
                ),
              ],
            ],
          ),
          FutureBuilder<NfcStatus>(
            future: _nfcStatus,
            builder: (context, snap) {
              final st = snap.data;
              if (st == null || !st.available) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GlassAction(label: tr('NFC 獲取'), symbol: 'wave.3.right', icon: Icons.nfc, onPressed: () => _nfc(context, st)),
              );
            },
          ),
          const SizedBox(height: 20),
          if (controller.profiles.isEmpty)
            Card(
              child: Padding(padding: EdgeInsets.all(18), child: Text(tr('管理員在面板的「用戶 → 鏈接與二維碼」可以找到你的 VPN-HUB 二維碼。'))),
            ),
          for (final p in controller.profiles) _ProfileTile(controller: controller, profile: p),
        ],
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({required this.controller, required this.profile});
  final AppController controller;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final selected = controller.activeId == profile.id;
    final host = Uri.tryParse(profile.subUrl)?.host ?? '';
    final updated = profile.updatedAt == null ? tr('從未') : '${profile.updatedAt!.toLocal()}'.substring(0, 16);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: selected ? Hue.raised : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: selected ? Hue.accent.withValues(alpha: .6) : Colors.transparent),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? Hue.accent : Hue.muted),
        title: Text(profile.name),
        subtitle: Text(
          tr('{}　{} 條線路　更新於 {}{}', [host, profile.nodes.length, updated, profile.certSha256 != null ? tr('\n伺服器證書已鎖定') : '']),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
        ),
        onTap: () => controller.selectProfile(profile),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            final messenger = ScaffoldMessenger.of(context);
            if (v == 'update') {
              try {
                await controller.updateProfile(profile);
                messenger.showSnackBar(SnackBar(content: Text(tr('已更新'))));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text(tr('更新失敗：{}', [e]))));
              }
            } else if (v == 'delete') {
              await controller.removeProfile(profile);
            }
          },
          itemBuilder: (_) => [PopupMenuItem(value: 'update', child: Text(tr('更新'))), PopupMenuItem(value: 'delete', child: Text(tr('刪除')))],
        ),
      ),
    );
  }
}
