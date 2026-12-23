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
