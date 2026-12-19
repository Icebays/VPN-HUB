// Renders the app's screens to PNG files for the README (desktop):
//
//   flutter test integration_test/screenshots_test.dart -d linux \
//     --dart-define=VPNHUB_LINK='vpnhub://import?...' \
//     --dart-define=PROBE_URL=https://probe.example/ \
//     --dart-define=LOCAL_PROBE_URL=http://probe.example/ \
//     --dart-define=OUT=/tmp/shots \
//     --dart-define=ROUTER_HOST=192.168.1.1 --dart-define=ROUTER_PASS=...   (optional)
//
// Each screen is rendered twice: at a phone size (the Android / iOS
// layout) and at a desktop window size.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/main.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/ui/home_page.dart';
import 'package:vpnhub/ui/plat.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/theme.dart';

const link = String.fromEnvironment('VPNHUB_LINK');
const probe = String.fromEnvironment('PROBE_URL');
const localProbe = String.fromEnvironment('LOCAL_PROBE_URL');
const out = String.fromEnvironment('OUT', defaultValue: 'build/screenshots');
const routerHost = String.fromEnvironment('ROUTER_HOST');
const routerPass = String.fromEnvironment('ROUTER_PASS');

final _boundary = GlobalKey();

/// Light or dark mode for the next frames.
var _mode = Brightness.dark;

/// Sets [_mode] from other screenshot scripts that reuse [chrome].
set screenshotMode(Brightness b) => _mode = b;

/// Lays the app out at [size] and scales it into the test window, so taps
/// still land; the screenshot is taken at the layout size.
Widget frame(AppController c, Size size, {int tab = 0, Widget? page, Os? os}) {
  final Widget app = page == null
      ? VpnHubApp(key: ValueKey('$size$tab$_mode$os'), controller: c, initialTab: tab, brightness: _mode, intro: false)
      : MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Hue.p = Palette.of(_mode)), home: page);
  return Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox.expand(
      child: FittedBox(
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: size,
          child: RepaintBoundary(key: _boundary, child: os == null ? app : chrome(os, size, app)),
        ),
      ),
    ),
  );
}

/// Phone status bar and home indicator, or a desktop window frame, around
/// the app, so each platform's screenshot reads as that platform.
Widget chrome(Os os, Size size, Widget app) {
  final dark = _mode == Brightness.dark;
  final fg = dark ? Colors.white : Colors.black;
  final time = Text(
    '9:41',
    style: TextStyle(fontFamily: 'Barlow', fontSize: os == Os.ios ? 17 : 14.5, fontWeight: FontWeight.w600, color: fg),
  );
  if (os == Os.ios || os == Os.android) {
    final ios = os == Os.ios;
    final top = ios ? 54.0 : 36.0;
    final bottom = ios ? 34.0 : 20.0;
    final pad = EdgeInsets.only(top: top, bottom: bottom);
    return MediaQuery(
      data: MediaQueryData(size: size, padding: pad, viewPadding: pad, devicePixelRatio: 2, platformBrightness: _mode),
      child: Stack(
        children: [
          Positioned.fill(child: app),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top,
            child: IgnorePointer(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: ios ? 34 : 18),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(alignment: Alignment.centerLeft, child: time),
                    // Dynamic Island, or the camera hole.
                    ios
                        ? Container(
                            width: 124,
                            height: 36,
                            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(18)),
                          )
                        : Container(
                            width: 13,
                            height: 13,
                            decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle),
                          ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.signal_cellular_alt_rounded, size: ios ? 19 : 16, color: fg),
                          const SizedBox(width: 5),
                          Icon(Icons.wifi_rounded, size: ios ? 19 : 16, color: fg),
                          const SizedBox(width: 5),
                          ios
                              ? Container(
                                  width: 26,
                                  height: 13,
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: fg.withValues(alpha: .4)),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(2)),
                                  ),
                                )
                              : Icon(Icons.battery_full_rounded, size: 16, color: fg),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: ios ? 8 : 7,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: ios ? 136 : 110,
                  height: ios ? 5 : 4,
                  decoration: BoxDecoration(color: fg.withValues(alpha: .85), borderRadius: BorderRadius.circular(3)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Desktop: the window on a plain backdrop.
  final bar = switch (os) {
    Os.macos => 30.0,
    Os.windows => 32.0,
    _ => 46.0,
  };
  final barColor = dark ? const Color(0xFF26282E) : const Color(0xFFE9EAEE);
  final title = Text(
    'VPN-HUB',
    style: TextStyle(
      fontFamily: 'Barlow',
      fontSize: os == Os.linux ? 15 : 13,
      fontWeight: os == Os.windows ? FontWeight.w400 : FontWeight.w600,
      color: fg.withValues(alpha: .85),
    ),
  );
  Widget dot(Color c) => Container(
    width: 12,
    height: 12,
    margin: const EdgeInsets.only(right: 8),
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
  Widget caption(IconData i) => SizedBox(
    width: 46,
    height: bar,
    child: Icon(i, size: 15, color: fg.withValues(alpha: .8)),
  );
  final titleBar = switch (os) {
    Os.macos => Stack(
      fit: StackFit.expand,
      children: [
        Center(child: title),
        Positioned(
          left: 13,
          top: 0,
          bottom: 0,
          child: Row(children: [dot(const Color(0xFFFF5F57)), dot(const Color(0xFFFEBC2E)), dot(const Color(0xFF28C840))]),
        ),
      ],
    ),
    Os.windows => Row(
      children: [
        const SizedBox(width: 12),
        Icon(Icons.shield_rounded, size: 16, color: Hue.accent),
        const SizedBox(width: 10),
        title,
        const Spacer(),
        caption(Icons.remove),
        caption(Icons.crop_square),
        caption(Icons.close),
      ],
    ),
    _ => Stack(
      fit: StackFit.expand,
      children: [
        Center(child: title),
        Positioned(
          right: 11,
          top: 11,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: fg.withValues(alpha: .1), shape: BoxShape.circle),
            child: Icon(Icons.close, size: 14, color: fg),
          ),
        ),
      ],
    ),
  };
  final radius = switch (os) {
    Os.macos => 11.0,
    Os.windows => 8.0,
    _ => 13.0,
  };
  const margin = 28.0;
  final inner = Size(size.width - margin * 2, size.height - margin * 2 - bar);
  return ColoredBox(
    color: dark ? const Color(0xFF3A4458) : const Color(0xFFB9C3D6),
    child: Padding(
      padding: const EdgeInsets.all(margin),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Column(
            children: [
              SizedBox(
                height: bar,
                child: ColoredBox(color: barColor, child: titleBar),
              ),
              Expanded(
                child: MediaQuery(
                  data: MediaQueryData(size: inner, devicePixelRatio: 2, platformBrightness: _mode),
                  child: app,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 600));
  final box = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await box.toImage(pixelRatio: 2);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('screenshots', (tester) async {
    if (link.isEmpty) {
      markTestSkipped('pass --dart-define=VPNHUB_LINK=vpnhub://import?...');
      return;
    }
    Directory(out).createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
    final c = AppController();
    await c.load();
    // Stop the core even when an expectation fails, so it does not hold the ports.
    addTearDown(c.disconnect);
    if (probe.isNotEmpty) c.probeUrl = probe;
    if (localProbe.isNotEmpty) c.localProbeUrls = [localProbe];
    c.settings.autoReport = false;
    // The China rule sets are downloaded through the proxy on first start;
    // a test hub without internet access cannot serve them.
    c.settings.bypassCN = const bool.fromEnvironment('BYPASS_CN');
    await c.importLink(link);

    const phone = Size(390, 844);
    const desk = Size(1180, 780);

    // Disconnected.
    await tester.pumpWidget(frame(c, phone));
    await shot(tester, 'phone-home-off');
    _mode = Brightness.light;
    await tester.pumpWidget(frame(c, phone));
    await shot(tester, 'phone-home-off-light');

    // The opening animation, part way through.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox.expand(
          child: FittedBox(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: phone,
              child: RepaintBoundary(
                key: _boundary,
                child: VpnHubApp(key: const ValueKey('intro'), controller: c, brightness: Brightness.dark),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    final introImage = await (_boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
    await File('$out/phone-intro.png').writeAsBytes((await introImage.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    await tester.pump(const Duration(seconds: 2));
    _mode = Brightness.dark;
    await tester.pumpWidget(const SizedBox());

    // The ball swings into the wall as the connection comes up.
    await tester.pumpWidget(frame(c, phone));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      unawaited(c.connect());
      for (var i = 0; i < 100 && !c.connected; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    // The scene steps at most 0.1 s a frame, so pump frame by frame.
    Future<void> frames(int ms) async {
      for (var t = 0; t < ms; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    for (var i = 0; i < 6; i++) {
      await frames(250);
      final f = await (_boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      await File('$out/check-smash-$i.png').writeAsBytes((await f.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    }

    // Connected and evaluated.
    await tester.runAsync(() async {
      await c.connect();
      await c.evaluate();
    });
    expect(c.status, CoreStatus.connected, reason: c.core.lastError ?? '');
    // Let the strike finish before the connected screenshots.
    await frames(2000);
    for (final (size, prefix, mode) in [(phone, 'phone', Brightness.dark), (phone, 'phone', Brightness.light), (desk, 'desktop', Brightness.dark)]) {
      _mode = mode;
      for (final (tab, name) in [(0, 'home'), (1, 'profiles'), (2, 'manage'), (3, 'settings')]) {
        await tester.pumpWidget(frame(c, size, tab: tab));
        await tester.pump(const Duration(seconds: 1));
        await shot(tester, '$prefix-$name${mode == Brightness.light ? '-light' : ''}');
      }
    }
    _mode = Brightness.dark;

    // Each platform's own layout and settings, in its status bar or window.
    for (final (os, mode) in [(Os.ios, Brightness.light), (Os.android, Brightness.dark)]) {
      Plat.override = os;
      _mode = mode;
      for (final (tab, name) in [(0, 'home'), (3, 'settings')]) {
        await tester.pumpWidget(frame(c, phone, tab: tab, os: os));
        await tester.pump(const Duration(seconds: 1));
        await shot(tester, '${os.name}-$name');
      }
    }
    for (final (os, mode) in [(Os.macos, Brightness.light), (Os.windows, Brightness.dark), (Os.linux, Brightness.dark)]) {
      Plat.override = os;
      _mode = mode;
      for (final (tab, name) in [(0, 'home'), (3, 'settings')]) {
        await tester.pumpWidget(frame(c, const Size(1240, 840), tab: tab, os: os));
        await tester.pump(const Duration(seconds: 1));
        await shot(tester, '${os.name}-$name');
      }
    }
    Plat.override = null;
    _mode = Brightness.dark;

    // Switching tabs must not leave the previous page drawn underneath.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(frame(c, phone));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('設定').hitTestable().last);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'check-tab-switch');
    final homeFade = tester.renderObject<RenderAnimatedOpacity>(find.ancestor(of: find.byType(HomePage), matching: find.byType(AnimatedOpacity)).first);
    expect(homeFade.opacity.value, 0, reason: 'the home page is still painted');

    // The line picker (bottom sheet), from a fresh app on the home tab.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(frame(c, phone));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byIcon(Icons.chevron_right).hitTestable().at(1));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'phone-lines');
    await tester.pumpWidget(const SizedBox());

    // The host picker, in light mode.
    _mode = Brightness.light;
    await tester.pumpWidget(frame(c, phone));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byIcon(Icons.chevron_right).hitTestable().first);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'phone-hosts-light');
    await tester.pumpWidget(const SizedBox());
    _mode = Brightness.dark;

    if (routerHost.isNotEmpty) {
      // On a VPN-HUB router's network: paired, auto-paused, router page.
      late PairedRouter r;
      await tester.runAsync(() async {
        r = await c.pairRouter(routerHost, password: routerPass);
        await c.scanRouter();
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      expect(c.autoPaused, isTrue);
      await tester.pumpWidget(frame(c, phone));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'phone-home-router');
      await tester.pumpWidget(
        frame(
          c,
          phone,
          page: RouterPage(controller: c, router: r),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump();
      }
      await shot(tester, 'phone-router');

      // Per-device modes and domain rules, further down the router page.
      // The lab router has a LAN device named 客廳電視.
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('客廳電視'), 300, scrollable: list);
      await tester.drag(list, const Offset(0, 220));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'phone-router-devices');
      await tester.tap(find.text('客廳電視').hitTestable().first);
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'phone-router-device');
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pump(const Duration(seconds: 1));
      await tester.scrollUntilVisible(find.text('一定不經 VPN'), 300, scrollable: list);
      await tester.drag(list, const Offset(0, 120));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'phone-router-rules');

      // Turned on by hand on the router's network, then paused for 30 min.
      await tester.runAsync(() async {
        await c.connect(user: true);
        for (var i = 0; i < 100 && !c.connected; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await Future<void>.delayed(const Duration(seconds: 1));
        await c.pause(const Duration(minutes: 30));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpWidget(frame(c, phone));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'phone-home-paused');
      await tester.runAsync(() => RouterClient(r).unpair());
    }

    await tester.runAsync(c.disconnect);
    await tester.pumpWidget(const SizedBox());
  });
}
