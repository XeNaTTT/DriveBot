#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export GP_FIXTURES="$(mktemp -d)"
trap 'rm -rf "$GP_FIXTURES"' EXIT
swiftc -module-cache-path "$GP_FIXTURES/cache" ios/Runner/{GrandPrixCampaign,GrandPrixController,TrackGenerationPipeline}.swift tools/grand_prix/bridge.swift -o "$GP_FIXTURES/bridge"
for round in 0 1 2 3; do
  "$GP_FIXTURES/bridge" "$GP_FIXTURES" load "$round"
  godot --headless --path godot -s tests/gp_bridge.gd
  "$GP_FIXTURES/bridge" "$GP_FIXTURES" finish
done
