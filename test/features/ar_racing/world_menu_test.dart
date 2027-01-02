import 'package:driveassistant_ar/app/app.dart';
import 'package:driveassistant_ar/features/ar_racing/presentation/world_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a fresh game requires confirmation and can switch back', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      const channel = MethodChannel('drivebot/worlds');
      final messenger = tester.binding.defaultBinaryMessenger;
      final actions = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'list') return <String>[];
        if (call.method == 'slots') {
          return [
            {'id': 'original', 'title': 'Spiel 1 · 800 Punkte', 'active': 'no'},
          ];
        }
        actions.add(call.method);
        if (call.method == 'switchGame') expect(call.arguments, 'original');
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: WorldMenu())),
      );
      Future<void> select(String item) async {
        await tester.tap(find.byKey(const Key('world-menu-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }

      await select('Neues Spiel');
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      await select('Neues Spiel');
      await tester.tap(find.text('Neu starten'));
      await tester.pumpAndSettle();
      expect(actions, ['newGame']);
      await select('Spielstände');
      await tester.tap(find.text('Spiel 1 · 800 Punkte'));
      await tester.pumpAndSettle();
      expect(actions, ['newGame', 'switchGame']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('startup opens the garage with a local game menu', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const DriveAssistantApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ar-racing-garage')), findsOneWidget);
    expect(find.byType(WorldMenu), findsOneWidget);
    expect(find.text('Anmelden'), findsNothing);
    expect(find.text('Konto erstellen'), findsNothing);
  });

  testWidgets('iOS world menu opens the built-in room before any scan', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      const channel = MethodChannel('drivebot/worlds');
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? opened;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'list') return <String>[];
        expect(call.method, 'open');
        opened = call.arguments;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: WorldMenu(vehicle: 'offroad')),
        ),
      );
      await tester.tap(find.byKey(const Key('world-menu-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Godot-Welt'), findsNothing);
      await tester.tap(find.text('Wohnzimmer'));
      await tester.pumpAndSettle();
      expect(opened, {'id': 'living-room', 'vehicle': 'offroad'});
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('world menu opens the chosen saved world directly', (
    tester,
  ) async {
    const channel = MethodChannel('drivebot/worlds');
    final messenger = tester.binding.defaultBinaryMessenger;
    final worlds = <String>[];
    String? opened;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'list') return worlds;
      expect(call.method, 'open');
      opened = call.arguments as String;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> showMenu() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(body: WorldMenu()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('world-menu-button')));
      await tester.pumpAndSettle();
    }

    await showMenu();
    expect(find.textContaining('Godot-Welt'), findsNothing);
    worlds.addAll(['first', 'second']);
    await showMenu();
    expect(find.text('Godot-Welt 1'), findsOneWidget);
    await tester.tap(find.text('Godot-Welt 2'));
    await tester.pumpAndSettle();
    expect(opened, 'second');
  });

  testWidgets('iOS players can open records without starting AR', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('drivebot/rally_diagnostics');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    try {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: WorldMenu())));
      await tester.tap(find.byKey(const Key('world-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('REKORDE'));
      await tester.pumpAndSettle();
      expect(calls, ['records']);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
