# Godot AR Experiment – Fortschritt

- **Ausgangscommit:** `3ad126b4342ec89c163267852ce30ac739666e8a` (`feature/dynamic-missions`)
- **Worktree:** `C:\Users\Admin\Documents\GitHub\DriveBot-godot-experiment`
- **Branch:** `experiment/godot-ar-engine`
- **Gewählte Architektur:** Separater Godot-4-ARKit-iOS-Prototyp (`de.driveassistant.ar.godot`, iPhone-only), da In-Process-LibGodot aktuell wegen Teardown-Absturz, `JPH::`-Jolt-Konflikt und fehlendem vorkompiliertem `libgodot.xcframework` nicht produktionssicher in `Runner.app` eingebettet werden kann.
- **Classic-Status:** Alle Produktionsdateien (`ios/Runner/**`, `ios/DriveBotJolt/**`, `lib/**`, `ios/Podfile`, `ios/Runner.xcodeproj/project.pbxproj`) bleiben unverändert.

## Abschnitt 1 – Bestandsanalyse, Machbarkeit & Worktree
- **Status:** abgeschlossen
- **Dateien:**
  - `docs/godot-feasibility.md`
  - `experimental/godot/feasibility/LibGodotEmbeddingProbe.swift`
  - `docs/godot-experiment-progress.md`
- **Nächster Schritt:** Abschnitt 2 – Natives iOS-ARKit-Plugin, `GodotSafeBootMarker.swift` & `GodotDiagnosticsSampler.swift`.

## Abschnitt 2 – Natives iOS-ARKit-Plugin, Safe Boot & Diagnose
- **Status:** abgeschlossen
- **Dateien:**
  - `experimental/godot/ios/GodotARKitBridge.h` & `.mm`: Reales `ARSession` (`ARWorldTrackingConfiguration`), `CMMotionManager` 60 Hz Neigung, YCbCr-Metal-Texture-Cache, harte Limits (max. 48 Ebenen/Meshes, 65.536 Vertices, 393.216 Indizes, 2 MiB/Puffer), `isFinite`-Prüfungen.
  - `experimental/godot/ios/GodotARKitPlugin.gdip`: Godot-4-iOS-Plugin-Deskriptor.
  - `experimental/godot/ios/GodotSafeBootMarker.swift`: Atomarer Startmarker (UserDefaults + Application Support JSON), unterscheidet sauberes Beenden/Hintergrund von nativen Abstürzen.
  - `experimental/godot/ios/GodotDiagnosticsSampler.swift`: `phys_footprint`, Peak, Thermal State, CPU-Sekunden, Initialisierungsdauer, Tracking-Unterbrechungen.
- **Nächster Schritt:** Abschnitt 3 – Godot-4-Projekt, Safe-Mode-Guard, Speicherisolation & Asset-Pipeline.

## Abschnitt 3 – Godot-4-Projekt, Safe Mode, Speicherisolation & Assets
- **Status:** abgeschlossen
- **Dateien:**
  - `experimental/godot/project/project.godot` (Mobile/Metal, transparenter Viewport, Jolt 60 Hz, iPhone Landscape)
  - `experimental/godot/project/export_presets.cfg` (iPhone-only, `de.driveassistant.ar.godot`, Kamera-/Motion-Nutzungstexte)
  - `experimental/godot/project/shaders/arkit_ycbcr_passthrough.gdshader` & `scripts/ar_camera_backdrop.gd`
  - `experimental/godot/project/scripts/safe_mode_guard.gd` (deutscher Wiederherstellungshinweis + `CLASSIC-MODUS WIEDERHERSTELLEN`)
  - `experimental/godot/project/scripts/save_isolation.gd` (`user://room_rallye_godot_exp_v1.json`, schützt alle Classic-Keys)
  - `experimental/godot/project/scripts/vehicle_profiles.gd`
  - `experimental/godot/assets/README.md` & `experimental/godot/scripts/prepare_godot_assets.py`
- **Nächster Schritt:** Abschnitt 4 – Spielbarer AR-Wohnmobil-Prototyp, Aussteigen/Einsteigen & Performance-HUD.

## Abschnitt 4 – Spielbarer AR-Wohnmobil-Prototyp, Walker-Modus & Performance-HUD
- **Status:** abgeschlossen
- **Dateien:**
  - `experimental/godot/project/scripts/ar_world_sync.gd`: Gepoolte `StaticBody3D`-Bodenplatten (max. 48).
  - `experimental/godot/project/scripts/caravan_controller.gd`: `VehicleBody3D` mit 4 `VehicleWheel3D`, Gas/Bremse/Rückwärts, Neigungslenkung, Kollisionen, Flugzeit, In-Place-Reset.
  - `experimental/godot/project/scripts/pilot_walker.gd`: `CharacterBody3D`-Pilot für Aussteigen/Wiedereinsteigen.
  - `experimental/godot/project/scripts/performance_diagnostics.gd`: FPS, Framezeiten (mean/p95/max), statischer Speicher, Bodies, Objekte, Unterbrechungen, Init-Dauer, JSON-Export.
  - `experimental/godot/project/scripts/main_ar_controller.gd` & `scenes/{caravan,pilot_walker,main_ar}.tscn`: `CameraLayer (layer=-1)` hinter 3D/HUD (`layer=1`), korrekter Signal-Pfad `HUD/SafeModePanel/VBox/RestoreClassicButton`.
- **Nächster Schritt:** Abschnitt 5 – Manueller Codemagic-Workflow (`ios-godot-experimental`) & Isolationsprüfskripte.

## Abschnitt 5 – Codemagic-Workflow & Isolationsprüfskripte
- **Status:** abgeschlossen
- **Dateien:**
  - `codemagic.yaml`: Manueller Workflow `ios-godot-experimental` ergänzt (`ENABLE_GODOT: "true"`, `GODOT_BUNDLE_ID: de.driveassistant.ar.godot`, `TARGETED_DEVICE_FAMILY=1`, kein `triggering:`, kein `publishing:`). Bestehende Workflows `ios-testflight` und `full-gameplay-regression` unverändert.
  - `experimental/godot/scripts/verify_classic_bundle_isolation.sh`: Prüft `Runner.app` bei `ENABLE_GODOT=false` auf 0 Godot-/`.pck`-Artefakte.
  - `experimental/godot/scripts/verify_godot_experiment.js`: Automatische statische Vertragsprüfung für Isolation, Balance, Safe-Mode, Speicherisolation und Codemagic.
- **Nächster Schritt:** Abschnitt 6 – `docs/godot-rollback.md`, `docs/godot-performance-benchmark.md` & finale Verifikation.

## Abschnitt 6 – Rollback, Benchmark-Protokoll & Abschlussprüfung
- **Status:** abgeschlossen
- **Dateien:**
  - `docs/godot-rollback.md` (A–D + vollständige Dateiliste)
  - `docs/godot-performance-benchmark.md` (vergleichbare Metriken & 15-Minuten-iPhone-Protokoll)
- **Statische Verifikation:** `node experimental/godot/scripts/verify_godot_experiment.js` (siehe Abschlussbericht).
- **Offen (macOS/Xcode/Godot-CLI/iPhone erforderlich):** Godot-4.6-iOS-Export, `GodotARKitBridge.xcframework`-Kompilierung, Xcode-Archivbuild, reales ARKit-/Metal-Kamerabild, 15-Minuten-Gerätebenchmark, `verify_classic_bundle_isolation.sh` gegen echtes `Runner.app`.
