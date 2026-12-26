# Godot AR Experiment – Rollback- & Entfernungsanleitung

Dieses Dokument beschreibt alle vier sicheren Wege zurück zum unveränderten Classic-Stand (`3ad126b4342ec89c163267852ce30ac739666e8a` auf `feature/dynamic-missions`).

## A. Rückkehr zu Classic über die Einstellungen / App
- Da der Godot-Prototyp als **separate App** (`de.driveassistant.ar.godot`) läuft, bleibt **Room Rallye Classic** (`de.driveassistant.ar`) jederzeit vollständig unabhängig installierbar und nutzbar.
- Im Safe-Mode-Panel des Godot-Prototyps setzt der Button **`CLASSIC-MODUS WIEDERHERSTELLEN`** den experimentellen Boot-Marker sauber zurück und öffnet die Classic-App über `driveassistantar://`.
- Produktive Spielstände (`room_rallye.native.cash.v1`, `room_rallye.garage.economy.v4`, `room_rallye.missions.progress.v1`, `rally.personal.v1`, `rally.inverted`, `rally.sensitivity`) werden vom Godot-Prototyp niemals geschrieben.

## B. Build ohne Godot (`ENABLE_GODOT=false`)
- Der reguläre Classic-Build besitzt **standardmäßig keine** Godot-Bibliotheken, `.pck`-Archive oder Godot-Assets.
- Nach jedem Release-/CI-Build kann die Trennung automatisch geprüft werden:
  ```bash
  ENABLE_GODOT=false bash experimental/godot/scripts/verify_classic_bundle_isolation.sh build/ios/iphoneos/Runner.app
  ```
- Erwartete Ausgabe: `OK: Classic app bundle ... contains zero Godot libraries or .pck assets.`

## C. Vollständige Entfernung des Experiments (ohne destruktive Git-Befehle)
1. Haupt-Worktree (`C:\Users\Admin\Documents\GitHub\DriveBot`) ist **garantiert unberührt** (steht weiter auf `feature/dynamic-missions` bei `3ad126b`).
2. Den experimentellen Worktree sauber entfernen:
   ```bash
   git worktree remove ../DriveBot-godot-experiment
   ```
3. Optional den lokalen Branch entfernen (erst nachdem alle gewünschten Ergebnisse gesichert wurden):
   ```bash
   git branch -d experiment/godot-ar-engine
   ```
4. Falls der Branch später jemals gemerged worden wäre, genügen gezielte `git revert`-Commits oder das Löschen von `experimental/godot/`, `docs/godot-*.md` und des Abschnitts `ios-godot-experimental` in `codemagic.yaml`.

## D. Wiederherstellung des bisherigen Build-Workflows
- Die Workflows `ios-testflight` und `full-gameplay-regression` in `codemagic.yaml` wurden **nicht** verändert.
- Auf `feature/dynamic-missions` (oder `main`) entspricht `codemagic.yaml` weiterhin zu 100 % dem bisherigen Stand.

## Vollständige Liste aller hinzugefügten / geänderten Dateien (vs. `3ad126b`)
### Geändert
- `codemagic.yaml` (ausschließlich manueller Workflow `ios-godot-experimental` angehängt)

### Hinzugefügt
- `docs/godot-feasibility.md`
- `docs/godot-experiment-progress.md`
- `docs/godot-rollback.md`
- `docs/godot-performance-benchmark.md`
- `experimental/godot/feasibility/LibGodotEmbeddingProbe.swift`
- `experimental/godot/ios/GodotARKitBridge.h`
- `experimental/godot/ios/GodotARKitBridge.mm`
- `experimental/godot/ios/GodotARKitPlugin.gdip`
- `experimental/godot/ios/GodotSafeBootMarker.swift`
- `experimental/godot/ios/GodotDiagnosticsSampler.swift`
- `experimental/godot/project/project.godot`
- `experimental/godot/project/export_presets.cfg`
- `experimental/godot/project/shaders/arkit_ycbcr_passthrough.gdshader`
- `experimental/godot/project/scripts/ar_camera_backdrop.gd`
- `experimental/godot/project/scripts/safe_mode_guard.gd`
- `experimental/godot/project/scripts/save_isolation.gd`
- `experimental/godot/project/scripts/vehicle_profiles.gd`
- `experimental/godot/project/scripts/ar_world_sync.gd`
- `experimental/godot/project/scripts/caravan_controller.gd`
- `experimental/godot/project/scripts/pilot_walker.gd`
- `experimental/godot/project/scripts/performance_diagnostics.gd`
- `experimental/godot/project/scripts/main_ar_controller.gd`
- `experimental/godot/project/scenes/caravan.tscn`
- `experimental/godot/project/scenes/pilot_walker.tscn`
- `experimental/godot/project/scenes/main_ar.tscn`
- `experimental/godot/assets/README.md`
- `experimental/godot/scripts/prepare_godot_assets.py`
- `experimental/godot/scripts/verify_classic_bundle_isolation.sh`
- `experimental/godot/scripts/verify_godot_experiment.js`

### Unverändert (Classic-Produktion)
- `ios/Runner/**`
- `ios/DriveBotJolt/**`
- `lib/**`
- `ios/Podfile`
- `ios/Runner.xcodeproj/project.pbxproj`
