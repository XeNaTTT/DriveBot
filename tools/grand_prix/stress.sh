#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export GP_FIXTURES="$(mktemp -d)"
trap 'rm -rf "$GP_FIXTURES"' EXIT
swiftc -O -module-cache-path "$GP_FIXTURES/cache" ios/Runner/TrackGenerationPipeline.swift tools/grand_prix/tracks.swift -o "$GP_FIXTURES/planner"
"$GP_FIXTURES/planner"
godot --headless --path godot -s tests/grand_prix.gd
