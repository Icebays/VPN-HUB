import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vpnhub/ui/wrecking.dart';

// The scene inside a full MaterialApp (Navigator overlay, as in the app):
// state changes from the app must play through to the end.
void main() {
  testWidgets('in a MaterialApp, connecting then connected breaks the wall', (t) async {
    final siege = ValueNotifier(Siege.idle);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: siege,
            builder: (_, s, _) => WreckingScene(siege: s),
          ),
        ),
      ),
    );
    WreckingSceneState state() => t.state(find.byType(WreckingScene));
    siege.value = Siege.windUp;
    await t.pump();
    await t.pump(const Duration(milliseconds: 800));
    siege.value = Siege.breach;
    await t.pump();
    for (var i = 0; i < 60 && !state().debugState.resting; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(state().debugState.resting, isTrue);
    expect(state().debugState.down, greaterThan(6));
  });
}
