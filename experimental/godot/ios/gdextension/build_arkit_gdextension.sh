#!/usr/bin/env bash
# Builds GodotARKitBridge.xcframework (Godot 4.6 iOS arm64 dynamic GDExtension) on macOS CI.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../../.." && pwd)"
EXT_SRC_DIR="$ROOT_DIR/experimental/godot/ios"
OUT_XCFW="$ROOT_DIR/experimental/godot/project/bin/ios/GodotARKitBridge.xcframework"
GODOT_VERSION="${GODOT_VERSION:-4.6}"
GODOT_CPP_CACHE="$HOME/.cache/godot-cpp-${GODOT_VERSION}"
BUILD_TMP="/tmp/godot-arkit-gdext-build"

if [ -z "${GODOT_BIN:-}" ] || [ ! -x "${GODOT_BIN}" ]; then
  echo "ERROR: GODOT_BIN is not set or not executable." >&2
  exit 1
fi

echo "=== Preparing godot-cpp (${GODOT_VERSION}) ==="
if [ ! -d "$GODOT_CPP_CACHE/.git" ]; then
  rm -rf "$GODOT_CPP_CACHE"
  if ! git clone --depth 1 --branch "godot-${GODOT_VERSION}-stable" https://github.com/godotengine/godot-cpp.git "$GODOT_CPP_CACHE"; then
    echo "Tag godot-${GODOT_VERSION}-stable not found; cloning default branch (unified godot-cpp for 4.6+)..."
    rm -rf "$GODOT_CPP_CACHE"
    git clone --depth 1 https://github.com/godotengine/godot-cpp.git "$GODOT_CPP_CACHE"
  fi
fi

API_JSON="$BUILD_TMP/extension_api.json"
rm -rf "$BUILD_TMP"
mkdir -p "$BUILD_TMP" "$(dirname "$OUT_XCFW")"

(
  cd "$BUILD_TMP"
  "$GODOT_BIN" --headless --dump-extension-api
)

GODOT_CPP_LIB="$(find "$GODOT_CPP_CACHE/bin" -maxdepth 1 -name 'libgodot-cpp.ios.template_release*.a' 2>/dev/null | head -n 1 || true)"
if [ -z "$GODOT_CPP_LIB" ] || [ ! -f "$GODOT_CPP_LIB" ]; then
  echo "=== Building libgodot-cpp.ios.template_release.arm64.a ==="
  if ! command -v scons >/dev/null 2>&1; then
    python3 -m pip install --quiet scons
  fi
  (
    cd "$GODOT_CPP_CACHE"
    scons platform=ios target=template_release arch=arm64 \
      custom_api_file="$API_JSON" generate_bindings=yes -j"$(sysctl -n hw.ncpu)"
  )
  GODOT_CPP_LIB="$(find "$GODOT_CPP_CACHE/bin" -maxdepth 1 -name 'libgodot-cpp.ios.template_release*.a' 2>/dev/null | head -n 1 || true)"
fi
if [ -z "$GODOT_CPP_LIB" ] || [ ! -f "$GODOT_CPP_LIB" ]; then
  echo "ERROR: Built libgodot-cpp static archive not found under $GODOT_CPP_CACHE/bin" >&2
  ls -la "$GODOT_CPP_CACHE/bin" || true
  exit 1
fi
echo "Using godot-cpp archive: $GODOT_CPP_LIB"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANGPP="$(xcrun --sdk iphoneos --find clang++)"
COMMON_FLAGS=(
  -arch arm64
  -isysroot "$SDK_PATH"
  -miphoneos-version-min=15.0
  -std=c++17
  -O2
  -fPIC
  -fobjc-arc
  -ObjC++
  -DTARGET_OS_IOS=1
  -I"$EXT_SRC_DIR"
  -I"$GODOT_CPP_CACHE/include"
  -I"$GODOT_CPP_CACHE/gen/include"
  -I"$GODOT_CPP_CACHE/gdextension"
)

echo "=== Compiling GodotARKitBridge.mm and GodotARKitGDExtension.mm ==="
"$CLANGPP" "${COMMON_FLAGS[@]}" -c "$EXT_SRC_DIR/GodotARKitBridge.mm" -o "$BUILD_TMP/GodotARKitBridge.o"
"$CLANGPP" "${COMMON_FLAGS[@]}" -c "$EXT_SRC_DIR/gdextension/GodotARKitGDExtension.mm" -o "$BUILD_TMP/GodotARKitGDExtension.o"

FW_DIR="$BUILD_TMP/GodotARKitBridge.framework"
mkdir -p "$FW_DIR"

echo "=== Linking GodotARKitBridge.framework ==="
"$CLANGPP" \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=15.0 \
  -dynamiclib \
  -ObjC \
  -install_name "@rpath/GodotARKitBridge.framework/GodotARKitBridge" \
  -o "$FW_DIR/GodotARKitBridge" \
  "$BUILD_TMP/GodotARKitBridge.o" \
  "$BUILD_TMP/GodotARKitGDExtension.o" \
  "$GODOT_CPP_LIB" \
  -framework ARKit \
  -framework CoreFoundation \
  -framework CoreGraphics \
  -framework CoreMotion \
  -framework CoreVideo \
  -framework Metal \
  -framework QuartzCore \
  -framework UIKit \
  -framework Foundation

cat > "$FW_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>GodotARKitBridge</string>
  <key>CFBundleIdentifier</key>
  <string>de.driveassistant.ar.godot.arkitbridge</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>GodotARKitBridge</string>
  <key>CFBundlePackageType</key>
  <string>FMWK</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>MinimumOSVersion</key>
  <string>15.0</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>iPhoneOS</string>
  </array>
</dict>
</plist>
EOF

echo "=== Creating GodotARKitBridge.xcframework ==="
rm -rf "$OUT_XCFW"
xcodebuild -create-xcframework \
  -framework "$FW_DIR" \
  -output "$OUT_XCFW"

ls -la "$OUT_XCFW"
