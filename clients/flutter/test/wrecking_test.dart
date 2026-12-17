import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vpnhub/ui/theme.dart';
import 'package:vpnhub/ui/wrecking.dart';

/// Set OUT to a folder to also write each scene as a PNG.
const out = String.fromEnvironment('OUT');

void main() {
  final key = GlobalKey();

  Widget scene(Siege s) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: Hue.bg,
          child: SizedBox(width: 360, child: WreckingScene(siege: s)),
        ),
      ),
    ),
  );

  WreckingSceneState state(WidgetTester t) => t.state(find.byType(WreckingScene));

  Future<void> save(WidgetTester t, String name) async {
    if (out.isEmpty) return;
    await t.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  for (final mode in [Brightness.dark, Brightness.light]) {
    final m = mode.name;
    testWidgets('connecting then connected knocks the wall down ($m)', (t) async {
      Hue.p = Palette.of(mode);
      await t.pumpWidget(scene(Siege.idle));
      expect(state(t).debugState.down, 0);
      await save(t, 'wall-idle-$m');
      await t.pumpWidget(scene(Siege.windUp));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(state(t).debugState.down, 0, reason: 'winding up must not touch the wall');
      await save(t, 'wall-windup-$m');
      await t.pumpWidget(scene(Siege.breach));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await save(t, 'wall-smash-$m');
      for (var i = 0; i < 300 && !state(t).debugState.resting; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(state(t).debugState.down, greaterThan(12));
      expect(state(t).debugState.resting, isTrue);
      await save(t, 'wall-down-$m');

      // Disconnecting puts the wall back.
      await t.pumpWidget(scene(Siege.idle));
      for (var i = 0; i < 300 && !state(t).debugState.resting; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(state(t).debugState.down, 0);
    });

    testWidgets('a failed connection bounces off and cracks the wall ($m)', (t) async {
      Hue.p = Palette.of(mode);
      await t.pumpWidget(scene(Siege.windUp));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpWidget(scene(Siege.repelled));
      for (var i = 0; i < 300 && !state(t).debugState.resting; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(state(t).debugState.down, 0);
      expect(state(t).debugState.cracked, isTrue);
      await save(t, 'wall-repelled-$m');
    });
  }

  testWidgets('opening the app while connected starts with the wall down', (t) async {
    await t.pumpWidget(scene(Siege.breach));
    expect(state(t).debugState.down, greaterThan(12));
    expect(state(t).debugState.resting, isTrue);
  });
}
