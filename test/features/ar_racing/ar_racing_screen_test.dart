import 'package:driveassistant_ar/features/ar_racing/presentation/ar_racing_screen.dart';
import 'package:driveassistant_ar/shared/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:driveassistant_ar/features/ar_racing/application/saved_worlds.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('garage refreshes championship title on slot changes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('drivebot/grandprix');
    final messenger = tester.binding.defaultBinaryMessenger;
    var status = 'GRAND PRIX STARTEN';
    try {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'status');
        return status;
      });
      await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const ArRacingScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text(status), findsOneWidget);
      status = 'GRAND PRIX · 3/4 · 27 GP';
      SavedWorlds.slotRevision.value++;
      await tester.pumpAndSettle();
      expect(find.text(status), findsOneWidget);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('iOS garage leaves story entry to the AR phone booth', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const ArRacingScreen()),
      );
      expect(find.text('STORY'), findsNothing);
      expect(find.byKey(const Key('ar-racing-garage')), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('garage opens the RALLY CUSTOMS workshop', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const ArRacingScreen()),
    );
    final rcButton = find.byKey(const Key('open-rally-garage-workshop'));
    expect(rcButton, findsOneWidget);
    expect(
      find.descendant(of: rcButton, matching: find.text('RC')),
      findsOneWidget,
    );
    expect(tester.getSize(rcButton), const Size(48, 48));
    final screen = tester.getRect(find.byType(ArRacingScreen));
    expect(tester.getCenter(rcButton).dx, greaterThan(screen.center.dx));
    expect(tester.getCenter(rcButton).dy, lessThan(screen.center.dy));
    final rcMaterial = tester.widget<Material>(rcButton);
    expect(rcMaterial.color, const Color(0xffff4ca6));

    await tester.tap(rcButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rally-garage-workshop')), findsOneWidget);
    expect(find.text('RALLY CUSTOMS'), findsOneWidget);
    expect(find.text('FAMILY CRUISER'), findsOneWidget);

    await tester.tap(find.text('KAUFEN'));
    await tester.pumpAndSettle();
    final shop = find.byKey(const Key('garage-vehicle-shop'));
    expect(shop, findsOneWidget);
    expect(
      find.descendant(of: shop, matching: find.text('Ocean Sedan')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shop, matching: find.text('Bay Pickup')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shop, matching: find.text('Marina Cabrio')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shop, matching: find.text('Family Cruiser')),
      findsNothing,
    );
    expect(
      find.descendant(of: shop, matching: find.text('Urban Camper')),
      findsNothing,
    );
    expect(
      find.descendant(of: shop, matching: find.text('Expedition Beast')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('close-garage-workshop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ar-racing-garage')), findsOneWidget);
  });
  testWidgets('swiping the showroom changes the selected race vehicle', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const ArRacingScreen()),
    );
    final hero = find.byKey(const Key('static-showroom-art'));
    final original = tester.element(hero);
    final bounds = tester.getRect(hero);
    expect(bounds, tester.getRect(find.byType(Scaffold)));
    await tester.tap(find.byKey(const Key('caravan-compact')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('compact')),
      const Offset(-100, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('FAMILY CRUISER'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('sport')),
      const Offset(100, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('URBAN CAMPER'), findsOneWidget);
    expect(tester.element(hero), same(original));
    expect(tester.getRect(hero), bounds);
  });
  testWidgets(
    'landscape garage shows every vehicle and start without scrolling',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(568, 320);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const ArRacingScreen()),
      );

      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scroll.position.maxScrollExtent, 0);
      final choices = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith('caravan-'),
      );
      expect(choices.hitTestable(), findsNWidgets(3));
      expect(
        find.byKey(const Key('start-ar-race')).hitTestable(),
        findsOneWidget,
      );
      for (final entry in const {
        'compact': 'URBAN CAMPER',
        'sport': 'FAMILY CRUISER',
        'offroad': 'EXPEDITION BEAST',
      }.entries) {
        final card = find.byKey(Key('caravan-${entry.key}'));
        final crop = find.descendant(
          of: card,
          matching: find.byType(FittedBox),
        );
        final size = tester.getSize(card);
        expect(
          tester.getSize(crop).width,
          greaterThanOrEqualTo(size.width - 4),
        );
        expect(
          tester.getSize(crop).height,
          greaterThanOrEqualTo(size.height - 4),
        );
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
        expect(scroll.position.maxScrollExtent, 0);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'garage opens the native race surface without simulated controls',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ArRacingScreen(
            backgroundBuilder: (_) => const ColoredBox(
              key: Key('injected-ar-camera'),
              color: Colors.black,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('ar-racing-garage')), findsOneWidget);
      await tester.tap(find.byKey(const Key('start-ar-race')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ar-race-view')), findsOneWidget);
      expect(find.byKey(const Key('injected-ar-camera')), findsOneWidget);
      expect(find.byKey(const Key('simulate-impact')), findsNothing);
      expect(find.text('SCHADEN'), findsNothing);
      expect(find.byKey(const Key('close-ar-race')), findsOneWidget);
    },
  );
}
