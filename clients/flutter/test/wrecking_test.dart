import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vpnhub/ui/theme.dart';
import 'package:vpnhub/ui/wrecking.dart';

/// Set OUT to a folder to also write each scene as a PNG.
const out = String.fromEnvironment('OUT');

/// Set FRAMES to also write every frame of connect → connected → disconnect
/// (`OUT/frames-<mode>-NNN.png`, 30 fps) for a preview video.
const frames = bool.fromEnvironment('FRAMES');

void main() {
  final key = GlobalKey();

  // A phone-sized screen with the scene near the top, like the home page,
  // so the bricks that fly out of the scene are captured too.
  final siege = ValueNotifier(Siege.idle);
  Widget scene() => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: Hue.bg,
          child: SizedBox(
            width: 390,
            height: 560,
            child: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => Padding(
                    padding: const EdgeInsets.only(top: 110),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 390,
                        child: ValueListenableBuilder(
                          valueListenable: siege,
                          builder: (_, s, _) => WreckingScene(siege: s),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  // The Overlay keeps its first entries, so the siege goes in through a notifier.
  Future<void> show(WidgetTester t, Siege s) async {
    if (find.byType(WreckingScene).evaluate().isEmpty) {
      siege.value = s;
      await t.pumpWidget(scene());
    } else {
      siege.value = s;
      await t.pump();
    }
  }

  WreckingSceneState state(WidgetTester t) => t.state(find.byType(WreckingScene));

  Future<void> save(WidgetTester t, String name) async {
    if (out.isEmpty) return;
    await t.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  var frame = 0;
  Future<void> run(WidgetTester t, String m, double seconds, {String? at, double atTime = 0}) async {
    final steps = (seconds * 30).round();
    for (var i = 0; i < steps; i++) {
      await t.pump(const Duration(microseconds: 33333));
      if (frames) await save(t, 'frames-$m-${(frame++).toString().padLeft(3, '0')}');
      if (at != null && i == (atTime * 30).round()) await save(t, at);
    }
  }

  for (final mode in [Brightness.dark, Brightness.light]) {
    final m = mode.name;
    testWidgets('connecting then connected knocks the wall down ($m)', (t) async {
      Hue.p = Palette.of(mode);
      frame = 0;
      await show(t, Siege.idle);
      expect(state(t).debugState.down, 0);
      await save(t, 'wall-idle-$m');
      await run(t, m, .5);
      await show(t, Siege.windUp);
      await run(t, m, 2.4, at: 'wall-windup-$m', atTime: 1.5);
      expect(state(t).debugState.down, 0, reason: 'winding up must not touch the wall');
      await show(t, Siege.breach);
      await run(t, m, 2.2, at: 'wall-smash-$m', atTime: .75);
      expect(state(t).debugState.down, greaterThan(6));
      expect(state(t).debugState.resting, isTrue);
      await save(t, 'wall-down-$m');

      // Disconnecting puts the wall back.
      await show(t, Siege.idle);
      await run(t, m, 1.4, at: 'wall-rebuild-$m', atTime: .55);
      expect(state(t).debugState.resting, isTrue);
      expect(state(t).debugState.down, 0);
    });

    testWidgets('a failed connection bounces off and cracks the wall ($m)', (t) async {
      Hue.p = Palette.of(mode);
      await show(t, Siege.windUp);
      await t.pump(const Duration(milliseconds: 600));
      await show(t, Siege.repelled);
      for (var i = 0; i < 100 && !state(t).debugState.resting; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(state(t).debugState.resting, isTrue);
      expect(state(t).debugState.down, 0);
      expect(state(t).debugState.cracked, isTrue);
      await save(t, 'wall-repelled-$m');
    });
  }

  testWidgets('opening the app while connected starts with the wall down', (t) async {
    await show(t, Siege.breach);
    expect(state(t).debugState.down, greaterThan(6));
    expect(state(t).debugState.resting, isTrue);
  });

  testWidgets('a new state while a strike plays waits for it to finish', (t) async {
    await show(t, Siege.windUp);
    await t.pump(const Duration(milliseconds: 300));
    await show(t, Siege.breach);
    await t.pump(const Duration(milliseconds: 300));
    await show(t, Siege.idle);
    for (var i = 0; i < 100 && !state(t).debugState.resting; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(state(t).debugState.resting, isTrue);
    expect(state(t).debugState.down, 0);
  });
}
