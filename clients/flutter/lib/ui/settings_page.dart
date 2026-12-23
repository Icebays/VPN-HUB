import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';
import 'plat.dart';
import 'glass.dart';
import 'hop_page.dart';
import 'settings_kit.dart';
import 'theme.dart';
import '../i18n.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final desktop = !Plat.mobile;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        return ListView(
          padding: EdgeInsets.fromLTRB(18, 10, 18, MediaQuery.paddingOf(context).bottom + 28),
          children: [
            PageTitle(tr('設定')),
            Group(
              children: [
                PickRow<String>(
                  tr('語言'),
                  options: {'': tr('跟隨系統'), for (final l in Lang.values) l.code: l.label},
                  value: s.language,
                  onChanged: controller.setLanguage,
                ),
              ],
            ),
            SectionTitle(tr('線路選擇')),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('智能選擇偏好'), style: t.bodyLarge),
                    const SizedBox(height: 10),
                    GlassSegments(
                      labels: [tr('平衡'), tr('速度優先'), tr('隱蔽優先')],
                      index: Preference.values.indexOf(s.preference),
                      onChanged: (i) {
                        s.preference = Preference.values[i];
                        controller.saveSelectionSettings();
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(switch (s.preference) {
                      Preference.balanced => tr('優先使用難以識別的 VLESS-Reality 和 Hysteria2，只有明顯更快時才改用其他協議。'),
                      Preference.speed => tr('主要按延遲和穩定度挑選；適合網絡環境寬鬆的地方。'),
                      Preference.stealth => tr('盡量避開特徵明顯的 WireGuard 和 OpenVPN；適合敏感時期。'),
                    }, style: t.bodySmall?.copyWith(height: 1.5)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: Column(
                children: [
                  GlassSwitchTile(
                    value: s.autoReport,
                    onChanged: (v) => _set(() => s.autoReport = v),
                    title: Text(tr('自動偵測並回報封鎖')),
                    subtitle: Text(tr('端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口')),
                  ),
                  GlassSwitchTile(
                    value: s.bypassCN,
                    onChanged: (v) => _set(() => s.bypassCN = v),
                    title: Text(tr('國內網站直連')),
                    subtitle: Text(tr('中國大陸網站和 IP 不經過代理')),
                  ),
                ],
              ),
            ),
            if (controller.active?.hopEnabled ?? false) ...[
              SectionTitle(tr('高級')),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.alt_route),
                  title: Text(tr('多跳')),
                  subtitle: Text(switch (s.hopMode) {
                    _ when controller.active?.hopExit == null => tr('經主機再去其他國家；未選擇出口'),
                    HopMode.off => tr('這部裝置不使用'),
                    HopMode.all => tr('全部經 {}', [hopExitLabel(controller.active?.hopExit)]),
                    HopMode.only => tr('只限 {} 個網域', [s.hopDomains.length]),
                    HopMode.except => tr('{} 個網域以外', [s.hopDomains.length]),
                  }),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HopPage(controller: controller))),
                ),
              ),
            ],
            SectionTitle(tr('VPN-HUB 路由器')),
            Card(
              child: Column(
                children: [
                  GlassSwitchTile(
                    value: s.autoPauseOnRouter,
                    onChanged: (v) => _set(() => s.autoPauseOnRouter = v),
                    title: Text(tr('在 VPN-HUB 路由器的網絡自動暫停')),
                    subtitle: Text(tr('連上已翻牆的路由器（包括其下的子路由或旁路由）時暫停本機 VPN，離開後自動恢復。自己按連接則不會暫停')),
                  ),
                ],
              ),
            ),
            if (desktop) ...[
              SectionTitle(tr('連接方式')),
              Card(
                child: RadioGroup<DesktopMode>(
                  groupValue: s.desktopMode,
                  onChanged: (v) => _set(() => s.desktopMode = v ?? s.desktopMode),
                  child: Column(
                    children: [
                      RadioListTile<DesktopMode>(
                        value: DesktopMode.proxy,
                        title: Text(tr('系統代理模式')),
                        subtitle: Text(Plat.isLinux ? tr('在 127.0.0.1:{} 提供 SOCKS5/HTTP 代理，請在系統或瀏覽器設定中填寫', [s.mixedPort]) : tr('不需要管理員權限；瀏覽器和大部分應用可用')),
                      ),
                      RadioListTile<DesktopMode>(
                        value: DesktopMode.tun,
                        title: Text(tr('TUN 全局模式')),
                        subtitle: Text(Plat.isWindows ? tr('接管所有流量；需以系統管理員身分執行') : tr('接管所有流量；連接時會要求輸入管理員密碼')),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (desktop) Group(children: [SetRow(tr('本地代理（SOCKS5 / HTTP）'), value: '127.0.0.1:${s.mixedPort}')]),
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
