import 'dart:async';

import 'package:driveassistant_ar/features/auth/application/auth_controller.dart';
import 'package:driveassistant_ar/features/auth/domain/app_user.dart';
import 'package:driveassistant_ar/features/auth/domain/auth_repository.dart';
import 'package:driveassistant_ar/features/auth/domain/user_settings.dart';
import 'package:driveassistant_ar/features/auth/presentation/auth_gate.dart';
import 'package:driveassistant_ar/features/auth/presentation/login_screen.dart';
import 'package:driveassistant_ar/features/auth/presentation/profile_screen.dart';
import 'package:driveassistant_ar/shared/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('iOS profile opens the built-in room before any scan', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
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
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: false,
    );
    addTearDown(controller.dispose);
    await controller.continueAsGuest();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountEntryButton(controller: controller, vehicle: 'offroad'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('account-entry-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Godot-Welt'), findsNothing);
    await tester.tap(find.text('Wohnzimmer'));
    await tester.pumpAndSettle();
    expect(opened, {'id': 'living-room', 'vehicle': 'offroad'});
  });

  testWidgets('profile opens the chosen saved world directly', (tester) async {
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
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: false,
    );
    addTearDown(controller.dispose);

    Future<void> showMenu() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(body: AccountEntryButton(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('account-entry-button')));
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

  testWidgets('login screen renders German labels', (tester) async {
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: LoginScreen(controller: controller),
      ),
    );

    expect(find.text('Nutzerkonto'), findsOneWidget);
    expect(find.text('E-Mail'), findsOneWidget);
    expect(find.text('Passwort'), findsOneWidget);
    expect(find.text('Anmelden'), findsOneWidget);
    expect(find.text('Konto erstellen'), findsOneWidget);
    expect(find.text('Passwort vergessen?'), findsOneWidget);
    expect(find.text('Mit Apple anmelden'), findsOneWidget);
    expect(find.text('Ohne Konto fortfahren'), findsOneWidget);
    expect(find.text('Gastmodus'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('Apple sign-in opens the HUD/main app', (tester) async {
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AuthGate(
          controller: controller,
          builder: (_, controller) => Scaffold(
            body: Stack(
              children: [
                const Text('HUD'),
                AccountEntryButton(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('auth-apple-sign-in-button')));
    await tester.pumpAndSettle();

    expect(find.text('HUD'), findsOneWidget);
    expect(controller.user?.email, 'apple@example.com');
    controller.dispose();
  });

  testWidgets('continue as guest opens the HUD/main app', (tester) async {
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AuthGate(
          controller: controller,
          builder: (_, controller) => Scaffold(
            body: Stack(
              children: [
                const Text('HUD'),
                AccountEntryButton(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Anmelden'), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-continue-guest-button')));
    await tester.pumpAndSettle();

    expect(find.text('HUD'), findsOneWidget);
    expect(find.byKey(const Key('account-entry-button')), findsOneWidget);
    controller.dispose();
  });

  testWidgets('iOS guests can open records without starting AR', (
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
      final controller = AuthController(
        repository: _FakeAuthRepository(),
        isSupabaseConfigured: false,
      );
      await controller.continueAsGuest();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AccountEntryButton(controller: controller)),
        ),
      );
      await tester.tap(find.byKey(const Key('account-entry-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('REKORDE'));
      await tester.pumpAndSettle();
      expect(calls, ['records']);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('guest menu contains only records', (tester) async {
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: false,
    );
    await controller.continueAsGuest();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: AuthGate(
          controller: controller,
          builder: (_, controller) =>
              Scaffold(body: AccountEntryButton(controller: controller)),
        ),
      ),
    );

    expect(
      find.text('Supabase ist nicht konfiguriert. Die App läuft im Gastmodus.'),
      findsNothing,
    );
    expect(find.text('Supabase nicht konfiguriert'), findsNothing);

    await tester.tap(find.byKey(const Key('account-entry-button')));
    await tester.pumpAndSettle();

    expect(find.text('REKORDE'), findsOneWidget);
    expect(find.text('Supabase nicht konfiguriert'), findsNothing);
    expect(find.text('Die App läuft im Gastmodus.'), findsNothing);
    expect(find.text('Profil öffnen'), findsNothing);
    controller.dispose();
  });

  testWidgets('profile screen renders guest state', (tester) async {
    final controller = AuthController(
      repository: _FakeAuthRepository(),
      isSupabaseConfigured: true,
    );
    await controller.continueAsGuest();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ProfileScreen(controller: controller),
      ),
    );

    expect(find.text('Profil'), findsOneWidget);
    expect(find.text('Nutzerkonto'), findsOneWidget);
    expect(find.text('Gastmodus'), findsOneWidget);
    expect(find.text('Zurück zur App'), findsOneWidget);
    expect(find.text('Abmelden'), findsNothing);
    controller.dispose();
  });
}

final class _FakeAuthRepository implements AuthRepository {
  final _controller = StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;
  UserSettings _settings = const UserSettings.guest();

  @override
  AppUser? get currentUser => _currentUser;

  @override
  UserSettings get currentSettings => _settings;
  @override
  Stream<AppUser?> get authStateChanges => _controller.stream;

  @override
  Future<AppUser> continueAsGuest() async {
    const user = AppUser.guest();
    _currentUser = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<void> ensureProfileAndSettings(AppUser user) async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<UserSettings> updateSettings(UserSettings settings) async {
    _settings = settings;
    return _settings;
  }

  @override
  Future<AppUser> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    _currentUser = AppUser.authenticated(id: 'user-1', email: email);
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }

  @override
  Future<AppUser> signUpWithEmailPassword({
    required String email,
    required String password,
  }) => signInWithEmailPassword(email: email, password: password);

  @override
  Future<AppUser> signInWithApple() =>
      signInWithEmailPassword(email: 'apple@example.com', password: 'apple');
}
