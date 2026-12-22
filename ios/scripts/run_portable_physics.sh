#!/usr/bin/env bash
# No AR session, iOS SDK or CocoaPods runtime required.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
jolt=${JOLT_ROOT:-"$root/ios/DriveBotJolt/Vendor/Jolt"}
pin=e77f175595e64cb44218cc9d9d56fc365ad0e36a
if [[ ! -f "$jolt/Jolt/Jolt.h" || $(git -C "$jolt" rev-parse HEAD) != "$pin" ]]; then
  echo "Set JOLT_ROOT to a JoltPhysics checkout at $pin" >&2
  exit 1
fi
git -C "$jolt" diff --quiet HEAD -- Jolt
work=$(mktemp -d)
trap 'rm -f "$work/tires" "$work/track" "$work/stunts" "$work/pursuit" "$work/missions"; rmdir "$work"' EXIT
compiler_c=${CC:-clang}
"$compiler_c" -std=c11 "$root/test/rally_pursuit.c" -lm -o "$work/pursuit"
"$work/pursuit"
"$compiler_c" -std=c11 "$root/test/rally_missions.c" -lm -o "$work/missions"
"$work/missions"
bridge="$root/ios/DriveBotJolt/Sources"
compiler=${CXX:-clang++}
"$compiler" -std=c++17 -I"$bridge" "$root/test/rally_tires_test.cpp" -o "$work/tires"
"$work/tires"
"$compiler" -std=c++17 -DNDEBUG -I"$jolt" "$root/test/rally_stunts.cpp" -o "$work/stunts"
"$work/stunts"
sources=("$bridge/RallyPhysicsSystem.cpp")
while IFS= read -r -d '' file; do
  case "$file" in
    */Physics/PhysicsSystem.cpp|*/Compute/DX12/*|*/Compute/VK/*|*/Renderer/DebugRendererPlayback.cpp|*/Renderer/DebugRendererRecorder.cpp|*/Renderer/DebugRendererSimple.cpp|*/Shaders/TestComputeWrapper.cpp) continue ;;
  esac
  sources+=("$file")
done < <(find "$jolt/Jolt" -name '*.cpp' -print0)
"$compiler" -std=c++17 -pthread -DNDEBUG -I"$jolt" -I"$bridge" "${sources[@]}" \
  "$root/test/rally_chassis_v3.cpp" -o "$work/track"
"$work/track"
