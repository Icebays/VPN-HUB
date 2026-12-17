import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../models.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('設定', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (desktop)
              Card(
                child: RadioGroup<DesktopMode>(
                  groupValue: s.desktopMode,
                  onChanged: (v) => _set(() => s.desktopMode = v ?? s.desktopMode),
                  child: Column(
                    children: [
                      RadioListTile<DesktopMode>(
                        value: DesktopMode.proxy,
                        title: const Text('系統代理模式'),
                        subtitle: Text(
                          Platform.isLinux ? '在 127.0.0.1:${s.mixedPort} 提供 SOCKS5/HTTP 代理，請在系統或瀏覽器設定中填寫' : '不需要管理員權限；瀏覽器和大部分應用可用',
                        ),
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
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: s.bypassCN,
                    onChanged: (v) => _set(() => s.bypassCN = v),
                    title: const Text('國內網站直連（分流）'),
                    subtitle: const Text('中國大陸網站和 IP 不經過代理'),
                  ),
                  SwitchListTile(
                    value: s.autoReport,
                    onChanged: (v) => _set(() => s.autoReport = v),
                    title: const Text('自動回報被封端口'),
                    subtitle: const Text('節點持續無法連接時通知伺服器立即更換端口'),
                  ),
                  ListTile(title: const Text('本地代理端口'), subtitle: Text('SOCKS5 / HTTP 127.0.0.1:${s.mixedPort}')),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '防封機制：伺服器會定時更換公開端口，舊端口保留一段寬限期。'
                  '本 App 連接期間會自動更新訂閱、偵測失效節點並切換到可用線路。',
                ),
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
