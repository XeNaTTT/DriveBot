const godotEnabled = bool.fromEnvironment('ENABLE_GODOT', defaultValue: false);

enum GameWorld { ar, digital }

/// A separate iOS process owns Digital World. Never treat OS dispatch as readiness.
abstract interface class WorldLauncher {
  Future<bool> start(String vehicleId);
  Future<String?> returned();
}
