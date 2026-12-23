#!/usr/bin/env bash
# Verifies that a Classic build (ENABLE_GODOT=false) contains zero Godot runtime libs,
# .pck files or experimental Godot resources inside the generated .app bundle.
set -euo pipefail

APP_PATH="${1:-build/ios/iphoneos/Runner.app}"
ENABLE_GODOT="${ENABLE_GODOT:-false}"

if [ "$ENABLE_GODOT" != "false" ]; then
  echo "Expected ENABLE_GODOT=false for Classic bundle isolation check (got: $ENABLE_GODOT)" >&2
  exit 1
fi

if [ ! -d "$APP_PATH" ]; then
  echo "Classic app bundle not found at: $APP_PATH" >&2
  echo "Build Runner.app first, then re-run this script with its path." >&2
  exit 1
fi

if find "$APP_PATH" \( -iname '*godot*' -o -iname '*.pck' \) | grep -q .; then
  echo "ERROR: Found Godot artifact(s) inside Classic app bundle $APP_PATH:" >&2
  find "$APP_PATH" \( -iname '*godot*' -o -iname '*.pck' \) >&2
  exit 1
fi

echo "OK: Classic app bundle $APP_PATH contains zero Godot libraries or .pck assets."
