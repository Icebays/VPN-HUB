import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';
import 'router_page.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        return ListView(
          padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.paddingOf(context).bottom + 28),
          children: [
            const PageTitle('設定'),
            const SectionTitle('線路選擇'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('智能選擇偏好', style: t.bodyLarge),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<Preference>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: Preference.balanced, label: Text('平衡')),
                          ButtonSegment(value: Preference.speed, label: Text('速度優先')),
                          ButtonSegment(value: Preference.stealth, label: Text('隱蔽優先')),
                        ],
                        selected: {s.preference},
                        onSelectionChanged: (v) {
                          s.preference = v.first;
                          controller.saveSelectionSettings();
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(switch (s.preference) {
                      Preference.balanced => '優先使用難以識別的 VLESS-Reality 和 Hysteria2，只有明顯更快時才改用其他協議。',
                      Preference.speed => '主要按延遲和穩定度挑選；適合網絡環境寬鬆的地方。',
                      Preference.stealth => '盡量避開特徵明顯的 WireGuard 和 OpenVPN；適合敏感時期。',
                    }, style: t.bodySmall?.copyWith(height: 1.5)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: s.autoReport,
                    onChanged: (v) => _set(() => s.autoReport = v),
                    title: const Text('自動偵測並回報封鎖'),
                    subtitle: const Text('端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口'),
                  ),
                  SwitchListTile(
                    value: s.bypassCN,
                    onChanged: (v) => _set(() => s.bypassCN = v),
                    title: const Text('國內網站直連'),
                    subtitle: const Text('中國大陸網站和 IP 不經過代理'),
                  ),
                ],
              ),
            ),
            const SectionTitle('VPN-HUB 路由器'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: s.autoPauseOnRouter,
                    onChanged: (v) => _set(() => s.autoPauseOnRouter = v),
                    title: const Text('在 VPN-HUB 路由器的網絡自動暫停'),
                    subtitle: const Text('連上已翻牆的路由器（包括其下的子路由或旁路由）時暫停本機 VPN，離開後自動恢復。自己按連接則不會暫停'),
                  ),
                  for (final r in controller.routers)
                    ListTile(
                      leading: const Icon(Icons.router),
                      title: Text(r.name),
                      subtitle: Text('${r.host} · 已配對'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RouterPage(controller: controller, router: r),
                        ),
                      ),
                    ),
                  if (controller.routers.isEmpty)
                    ListTile(
                      leading: const Icon(Icons.router_outlined),
                      title: const Text('尚未配對路由器'),
                      subtitle: Text(controller.lanRouter == null ? '連上 VPN-HUB 路由器的 Wi-Fi 後，連接頁會出現配對入口' : '在連接頁按路由器卡片配對'),
                    ),
                ],
              ),
            ),
            if (desktop) ...[
              const SectionTitle('連接方式'),
              Card(
                child: RadioGroup<DesktopMode>(
                  groupValue: s.desktopMode,
                  onChanged: (v) => _set(() => s.desktopMode = v ?? s.desktopMode),
                  child: Column(
                    children: [
                      RadioListTile<DesktopMode>(
                        value: DesktopMode.proxy,
                        title: const Text('系統代理模式'),
                        subtitle: Text(Platform.isLinux ? '在 127.0.0.1:${s.mixedPort} 提供 SOCKS5/HTTP 代理，請在系統或瀏覽器設定中填寫' : '不需要管理員權限；瀏覽器和大部分應用可用'),
                      ),
                      RadioListTile<DesktopMode>(
                        value: DesktopMode.tun,
                        title: const Text('TUN 全局模式'),
                        subtitle: Text(Platform.isWindows ? '接管所有流量；需以系統管理員身分執行' : '接管所有流量；連接時會要求輸入管理員密碼'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SectionTitle('關於防封'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '伺服器會定時更換公開端口，舊端口保留一段寬限期。連接期間 App 每兩分鐘測試一次所有線路，'
                '網絡變更（例如 Wi-Fi 轉流動數據）時立即重新評估：本機網絡不通時不會誤報；'
                '只有 UDP 協議失敗時判斷為網絡限制 UDP；所有線路都失敗時判斷為伺服器 IP 被封，並在恢復後通知管理員。'
                '${desktop ? '\n\n本地代理：SOCKS5 / HTTP 127.0.0.1:${s.mixedPort}' : ''}',
                style: t.bodySmall?.copyWith(height: 1.6),
              ),
            ),
          ],
        );
      },
    );
  }

  void _set(void Function() f) {
    f();
    controller.saveSettings();
  }
}
