import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('drivebot/rally_diagnostics');
RawReceivePort? _errors;

/// Use as onError when spawning independent Room Rallye worker isolates.
SendPort? get rallyIsolateErrorPort => _errors?.sendPort;

void installRallyDiagnostics() {
  if (kIsWeb ||
      defaultTargetPlatform != TargetPlatform.iOS ||
      _errors != null) {
    return;
  }
  Future<void> report(String kind, Object error, Object? stack) async {
    final message = '$kind $error\n$stack';
    try {
      await _channel.invokeMethod<void>(
        'error',
        message.substring(0, message.length.clamp(0, 3500)),
      );
    } on PlatformException {
      // Preserve the original error path.
    } on MissingPluginException {
      // The engine can be shutting down.
    }
  }

  final previousFramework = FlutterError.onError;
  FlutterError.onError = (details) {
    unawaited(report('FlutterError', details.exception, details.stack));
    previousFramework?.call(details);
  };
  final dispatcher = PlatformDispatcher.instance;
  final previousDispatcher = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    unawaited(report('PlatformDispatcher', error, stack));
    return previousDispatcher?.call(error, stack) ?? false;
  };
  _errors = RawReceivePort((dynamic value) {
    if (value is List && value.length == 2) {
      unawaited(report('Isolate', value.first ?? 'unknown', value.last));
    }
  });
  _errors!.keepIsolateAlive = false;
  Isolate.current.addErrorListener(_errors!.sendPort);
  Timer? heartbeat;
  var pulsePending = false;
  Future<void> pulse() async {
    if (pulsePending) return;
    pulsePending = true;
    try {
      await _channel.invokeMethod<void>('pulse');
    } on MissingPluginException {
      heartbeat?.cancel();
    } on PlatformException {
      // A later pulse can reach a resumed engine.
    } finally {
      pulsePending = false;
    }
  }

  _channel.setMethodCallHandler((call) async {
    if (call.method == 'watch') {
      heartbeat?.cancel();
      if (call.arguments == true) {
        heartbeat = Timer.periodic(
          const Duration(seconds: 2),
          (_) => unawaited(pulse()),
        );
      }
      return true;
    }
    if (call.method == 'ping') return true;
    if (kDebugMode && call.method == 'testFlutterError') {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError('Simulierter Flutter-Fehler'),
          stack: StackTrace.current,
        ),
      );
      return true;
    }
    throw MissingPluginException();
  });
}

Future<void> rallyDiagnosticsReady() async {
  if (_errors == null) return;
  try {
    await _channel.invokeMethod<void>('ready');
  } on MissingPluginException {
    // Native diagnostics are optional in embeddings without the game plugin.
  }
}

Future<void> showRallyRecords() async {
  try {
    await _channel.invokeMethod<void>('records');
  } on MissingPluginException {
    // Widget tests and embeddings without the native game.
  }
}
