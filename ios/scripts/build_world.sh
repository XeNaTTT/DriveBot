#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
cache="$HOME/.cache/room-rallye/4.6.3"
templates="$HOME/Library/Application Support/Godot/export_templates/4.6.3.stable"
mkdir -p "$cache" "$templates" godot/build
fetch() {
  local asset="Godot_v4.6.3-stable_$1" hash="$2"
  local file="$cache/$asset"
  if [[ ! -s "$file" ]]; then
    curl -fsSL --retry 3 "https://github.com/godotengine/godot/releases/download/4.6.3-stable/$asset" -o "$file.part"
    mv "$file.part" "$file"
  fi
  echo "$hash  $file" | shasum -a 512 -c -
}
fetch macos.universal.zip 0155bbc8dcf179edab4ef08e3dbbd4480d7434ab1990cb3fb25517d453b1b65787c7fe6dfc8824b15ff25e1fdcec59e8584f765054106894fee00311868c3964
fetch export_templates.tpz da606b61c10157844f8300172df374472665f95015495cb1a7cd132c40ede404faa96cc1016a4b9662db9909ddea69632c4948b2cd11163438dad4808881fb68
ditto -x -k "$cache/Godot_v4.6.3-stable_macos.universal.zip" "$cache"
unzip -jo "$cache/Godot_v4.6.3-stable_export_templates.tpz" templates/web_nothreads_release.zip -d "$templates"
godot="$cache/Godot.app/Contents/MacOS/Godot"
python3 tools/sync_digital.py
run() {
  "$godot" --headless --path godot "$@" 2>&1 | tee godot/build/export.log
  if grep -Eq 'SCRIPT ERROR:|^ERROR:' godot/build/export.log; then exit 1; fi
}
run --import
run --fixed-fps 60 --script tests/contract.gd
run --fixed-fps 60 --script tests/drive.gd
run --fixed-fps 60 --script tests/portal.gd
run --fixed-fps 60 --script tests/room_vehicles.gd
run --fixed-fps 60 --script tests/room_boundary_test.gd
run --fixed-fps 60 --script tests/living_room.gd
run --fixed-fps 60 --script tests/gameplay.gd
run --fixed-fps 60 --script tests/salvage.gd
run --fixed-fps 60 --script tests/story.gd
run --fixed-fps 60 --script tests/visuals.gd
run --fixed-fps 60 --script tests/controls.gd
run --fixed-fps 60 --script tests/missions.gd
run --export-release Web "$PWD/godot/build/index.html"
python3 tools/package_world.py
