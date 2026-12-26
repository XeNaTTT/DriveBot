import 'dart:async';
import 'package:flutter/services.dart';
import '../domain/world.dart';

final class IosWorldLauncher implements WorldLauncher {
  static const channel = MethodChannel('drivebot/world');
  @override
  Future<bool> start(String vehicleId) async =>
      await channel.invokeMethod<bool>('launch', vehicleId) ?? false;

  @override
  Future<String?> returned() => channel.invokeMethod<String>('restore');
}

final class EngineSwitch {
  EngineSwitch(this.launcher);
  final WorldLauncher launcher;
  bool busy = false;
  GameWorld current = GameWorld.ar;

  Future<String?> restore() async {
    current = GameWorld.ar;
    try {
      return await launcher.returned().timeout(const Duration(seconds: 2));
    } on Exception {
      return null;
    }
  }

  Future<GameWorld> launch(String vehicleId) async {
    if (busy) return current;
    busy = true;
    try {
      final ok = await launcher
          .start(vehicleId)
          .timeout(const Duration(seconds: 5));
      current = ok ? GameWorld.digital : GameWorld.ar;
    } on Exception {
      current = GameWorld.ar;
    } finally {
      busy = false;
    }
    return current;
  }
}
