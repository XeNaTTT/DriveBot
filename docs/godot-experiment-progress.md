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
