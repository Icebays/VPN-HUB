import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';
import 'scan_page.dart';

class ProfilesPage extends StatelessWidget {
  const ProfilesPage({super.key, required this.controller});
  final AppController controller;

  Future<void> _import(BuildContext context, String link) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final p = await controller.importLink(link);
      messenger.showSnackBar(SnackBar(content: Text('已導入：${p.name}（${p.nodes.length} 個節點）')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('導入失敗：$e')));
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
        title: const Text('導入訂閱'),
        content: TextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(hintText: 'vpnhub://import?... 或 https://.../s/...', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('導入')),
        ],
      ),
    );
    if (link != null && link.isNotEmpty && context.mounted) await _import(context, link);
  }

  Future<void> _scan(BuildContext context) async {
    final link = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (link != null && context.mounted) await _import(context, link);
  }

  @override
  Widget build(BuildContext context) {
    final canScan = Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('訂閱', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(onPressed: () => _paste(context), icon: const Icon(Icons.content_paste), label: const Text('粘貼鏈接')),
              if (canScan)
                FilledButton.tonalIcon(
                  onPressed: () => _scan(context),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('掃描二維碼'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (controller.profiles.isEmpty)
            const Card(
              child: Padding(padding: EdgeInsets.all(16), child: Text('在管理面板「用戶 → 訂閱 / QR」取得 VPN-HUB 導入鏈接或二維碼，然後在這裡導入。')),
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
    final updated = profile.updatedAt == null ? '從未' : '${profile.updatedAt!.toLocal()}'.substring(0, 16);
    return Card(
      child: ListTile(
        leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off),
        title: Text(profile.name),
        subtitle: Text('$host · ${profile.nodes.length} 節點 · 更新於 $updated${profile.certSha256 != null ? ' · 證書已鎖定' : ''}'),
        onTap: () => controller.selectProfile(profile),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            final messenger = ScaffoldMessenger.of(context);
            if (v == 'update') {
              try {
                await controller.updateProfile(profile);
                messenger.showSnackBar(const SnackBar(content: Text('已更新')));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('更新失敗：$e')));
              }
            } else if (v == 'delete') {
              await controller.removeProfile(profile);
            }
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'update', child: Text('更新')), PopupMenuItem(value: 'delete', child: Text('刪除'))],
        ),
      ),
    );
  }
}
