#!/bin/bash
set -euo pipefail
version=4.6.3
cache="$HOME/.cache/room-rallye/$version"
templates="$HOME/Library/Application Support/Godot/export_templates/$version.stable"
out="$PWD/build/digital"
mkdir -p "$cache" "$templates" "$out"
exec > >(tee "$out/build.log") 2>&1
fetch() {
  local asset="Godot_v$version-stable_$1" hash="$2"
  local file="$cache/$asset"
  if [[ ! -s "$file" ]]; then
    curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/$version-stable/$asset" -o "$file.part"
    mv "$file.part" "$file"
  fi
  echo "$hash  $file" | shasum -a 512 -c -
}
fetch macos.universal.zip 0155bbc8dcf179edab4ef08e3dbbd4480d7434ab1990cb3fb25517d453b1b65787c7fe6dfc8824b15ff25e1fdcec59e8584f765054106894fee00311868c3964
fetch export_templates.tpz da606b61c10157844f8300172df374472665f95015495cb1a7cd132c40ede404faa96cc1016a4b9662db9909ddea69632c4948b2cd11163438dad4808881fb68
ditto -x -k "$cache/Godot_v$version-stable_macos.universal.zip" "$out"
unzip -jo "$cache/Godot_v$version-stable_export_templates.tpz" templates/ios.zip -d "$templates"
godot="$out/Godot.app/Contents/MacOS/Godot"
"$godot" --version | grep -F "$version.stable"
python3 tools/sync_digital.py
git diff --exit-code -- godot/data
run() {
  "$godot" --headless --path godot "$@" 2>&1 | tee "$out/last.log"
  if grep -Eq 'SCRIPT ERROR:|^ERROR:' "$out/last.log"; then exit 1; fi
}
run --import
run --fixed-fps 60 --script tests/contract.gd
run --fixed-fps 60 --script tests/drive.gd
run --script tests/pause.gd
run --quit-after 20
run --export-release iOS "$out/Digital.xcodeproj"
test -f "$out/Digital.xcodeproj/project.pbxproj"
plist="$out/Digital/Digital-Info.plist"
grep -q 'roomrallye-digital-v1' "$plist"
grep -Fq "PRODUCT_BUNDLE_IDENTIFIER = ${GODOT_BUNDLE_ID:?};" "$out/Digital.xcodeproj/project.pbxproj"
plutil -replace CFBundleVersion -string "$(date -u +%Y%m%d%H%M%S)" "$plist"
for key in NSCameraUsageDescription NSPhotoLibraryUsageDescription NSMicrophoneUsageDescription; do
  if [[ -z "$(plutil -extract "$key" raw "$plist")" ]]; then plutil -remove "$key" "$plist"; fi
done
xcode-project use-profiles --project "$out/Digital.xcodeproj" --export-options-plist "$out/export.plist"
xcodebuild -project "$out/Digital.xcodeproj" -scheme Digital -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/Digital.xcarchive" \
  DEBUG_INFORMATION_FORMAT=dwarf-with-dsym archive
xcodebuild -exportArchive -archivePath "$out/Digital.xcarchive" \
  -exportPath "$out/install" -exportOptionsPlist "$out/export.plist"
ditto -c -k --keepParent "$out/Digital.xcarchive/dSYMs" "$out/Digital-symbols.zip"
