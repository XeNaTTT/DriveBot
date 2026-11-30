import 'dart:async';
import 'dart:isolate';

import 'package:driveassistant_ar/features/ar_racing/application/rally_diagnostics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void _failWorker(Object? _) => throw StateError('worker regression');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reports framework, dispatcher and independent worker errors to iOS',
    () async {
      final calls = <MethodCall>[];
      final worker = Completer<void>();
      const channel = MethodChannel('drivebot/rally_diagnostics');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.arguments.toString().contains('worker regression') &&
            !worker.isCompleted) {
          worker.complete();
        }
        return null;
      });
      final framework = FlutterError.onError;
      final dispatcher = PlatformDispatcher.instance.onError;
      final platform = debugDefaultTargetPlatformOverride;
      addTearDown(() {
        FlutterError.onError = framework;
        PlatformDispatcher.instance.onError = dispatcher;
        debugDefaultTargetPlatformOverride = platform;
        messenger.setMockMethodCallHandler(channel, null);
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterError.onError = (_) {};
      PlatformDispatcher.instance.onError = (_, _) => true;
      installRallyDiagnostics();
      installRallyDiagnostics();
      await rallyDiagnosticsReady();
      FlutterError.reportError(
        FlutterErrorDetails(exception: StateError('framework regression')),
      );
      expect(
        PlatformDispatcher.instance.onError!(
          StateError('dispatcher regression'),
          StackTrace.current,
        ),
        isTrue,
      );
      await Isolate.spawn(_failWorker, null, onError: rallyIsolateErrorPort);
      await worker.future.timeout(const Duration(seconds: 5));
      expect(calls.where((c) => c.method == 'ready'), hasLength(1));
      expect(calls.where((c) => c.method == 'error'), hasLength(3));
    },
  );
}
