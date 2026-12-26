import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:driveassistant_ar/features/game_engine/application/engine_switch.dart';
import 'package:driveassistant_ar/features/game_engine/domain/world.dart';
import 'package:driveassistant_ar/features/ar_racing/presentation/ar_racing_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = IosWorldLauncher.channel;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  testWidgets('garage only offers separate app in experimental builds', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == "launch" ? false : null,
    );
    await tester.pumpWidget(const MaterialApp(home: ArRacingScreen()));
    final button = find.byKey(const Key('world-settings'));
    expect(button, godotEnabled ? findsOneWidget : findsNothing);
    if (!godotEnabled) return;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('AR WORLD'), findsOneWidget);
    await tester.tap(find.text('DIGITAL WORLD – BETA'));
    await tester.pumpAndSettle();
    expect(find.textContaining('AR World bleibt aktiv'), findsOneWidget);
    expect(find.byKey(const Key('native-ar-racing-view')), findsNothing);
  });
  test('failed or interrupted handoff never repeats automatically', () async {
    final switcher = EngineSwitch(IosWorldLauncher());
    expect(await switcher.launch('compact'), GameWorld.ar);
    var launches = 0;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'restore') return 'compact';
      launches++;
      return true;
    });
    for (int i = 0; i < 20; i++) {
      expect(await switcher.launch('compact'), GameWorld.digital);
      expect(await switcher.restore(), 'compact');
      expect(switcher.current, GameWorld.ar);
    }
    expect(launches, 20);
  });
  final godot = Platform.environment['GODOT_TEST_BIN'];
  if (godot != null) {
    test('Dart JSON to Godot vehicle and back', () async {
      final dir = Directory.systemTemp.createTempSync('two-worlds');
      addTearDown(() => dir.deleteSync(recursive: true));
      final input = File('${dir.path}/input.json'),
          output = File('${dir.path}/output.json');
      final fixture =
          jsonDecode(
                File('shared/vehicle_schema/example.json').readAsStringSync(),
              )
              as Map<String, dynamic>;
      fixture.addAll({
        'id': 'sunset_van',
        'linearVelocity': [1, 2, 3],
        'nos': 0.75,
        'damage': 0.25,
        'miniTurbo': {'tier': 2, 'ticks': 36},
      });
      input.writeAsStringSync(jsonEncode(fixture));
      final r = await Process.run(godot, [
        '--headless',
        '--path',
        'godot',
        '--script',
        'tests/contract.gd',
        '--',
        input.path,
        output.path,
      ]);
      expect(r.exitCode, 0, reason: '${r.stdout} ${r.stderr}');
      final result =
          jsonDecode(output.readAsStringSync()) as Map<String, dynamic>;
      final point = result.remove('position') as List;
      final expected = fixture.remove('position') as List;
      expect(point.length, 3);
      for (var i = 0; i < 3; i++) {
        expect(point[i], closeTo(expected[i] as num, 1e-5));
      }
      expect(result, fixture);
    });
  }
}
