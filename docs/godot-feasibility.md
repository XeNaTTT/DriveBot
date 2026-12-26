# Godot 4 ARKit – Technische Machbarkeitsprüfung

## Ausgangspunkt
- **Produktionsstand (unverändert):** Commit `3ad126b4342ec89c163267852ce30ac739666e8a` auf `feature/dynamic-missions`
- **Isolierter Arbeitsbereich:** Worktree `../DriveBot-godot-experiment`, Branch `experiment/godot-ar-engine`
- **Bestehende Architektur:** Flutter (`Runner.app`, `UiKitView`) → `ArRacingView.swift` (`ARSession`, `RealityKit`, `CADisplayLink` 60 Hz, `CMMotionManager`) → `SerializedJoltWorld` → CocoaPod `DriveBotJolt` (JoltPhysics v5.6.0, Commit `e77f175595e64cb44218cc9d9d56fc365ad0e36a`, C++17).

## Untersuchungsergebnis: Eingebettete Integration (LibGodot) vs. Standalone-App

| Kriterium | Befund für In-Process-Einbettung in `Runner.app` | Bewertung |
|---|---|---|
| **LibGodot-API (Godot 4.6)** | Existiert grundsätzlich (`libgodot_create_godot_instance`), benötigt aber ein selbst kompiliertes `libgodot.ios.*.xcframework` (`scons platform=ios ... generate_bundle=yes`). Es gibt keinen offiziellen vorkompilierten UIView-Drop-In-Binary-Release. | **Blocker (kein fertiges Binary)** |
| **Lifecycle, Shutdown & Neustart** | Eine LibGodot-Instanz lässt sich im selben iOS-Prozess nicht sicher herunterfahren und neu starten (`EXC_BAD_ACCESS` in globalen Singletons wie `ObjectDB`, `Time` und Servern). Ein erzwungenes Resident-Halten kostet zusätzlich ~80–150 MiB neben Flutter & RealityKit. | **Kritischer Blocker** |
| **Mehrfachinstanzen** | Nicht unterstützt auf iOS wegen globaler Server-Zustände (`RenderingServer`, `PhysicsServer3D`, `AudioServer`). | **Blocker** |
| **Jolt-Symbolkonflikt (`JPH::`)** | `DriveBotJolt` bindet JoltPhysics v5.6.0 statisch in `Runner` ein. Godot 4.4–4.6 enthält eine eigene Jolt-Engine (`module_jolt_physics_enabled`) mit identischen `JPH::`-Symbolen und `JPH::Factory::sInstance`. Im selben Prozess drohen ODR-, Linker- und Allokator-Konflikte. | **Kritischer Blocker** |
| **UIView / Metal / Impeller** | Einbettung in Flutters `UiKitView` über `CAMetalLayer` erfordert manuelle Pause-/Resume-Synchronisation, um Metal-Device-Loss und Watchdog-Abbrüche zu vermeiden. | **Hohes Risiko** |
| **ARKit-Kamerabild & Projektion** | Offizielle Godot-Apple-Plugins koppeln `ARSession` über `ARKitInterface` + `CameraServer` (`CVPixelBuffer` YCbCr → RGB Shader) an Godot's eigenen Viewport. Ein gemeinsames Teilen der Classic-`ARSession` wäre fehleranfällig und würde parallele Tracking-Locks erzwingen. | **Hohes Risiko** |
| **Raumgeometrie & Mesh-Sicherheit** | `ARMeshAnchor`-Puffer müssen im nativen Bridge-Layer validiert und begrenzt kopiert werden (max. 48 Ebenen/Meshes, endliche Koordinaten, Index-Grenzen), analog zu `RallyMeshSnapshot.swift`. | **Umsetzbar im Plugin** |
| **Lokale Verifikationsumgebung** | Windows-Host ohne macOS, Xcode, iOS-SDK, SCons oder Godot-CLI – ein selbst gebautes `libgodot.xcframework` kann lokal nicht kompiliert oder gegen `Runner.app` gelinkt werden. | **Nicht lokal prüfbar** |

## Entscheidung (gemäß Abschnitt 1 des Auftrags)

> *„Falls eine zuverlässige Einbettung technisch noch nicht möglich ist, erstelle automatisch einen separaten Godot-AR-Prototyp mit eigener Bundle-ID und separatem Build-Workflow. Keine simulierte oder funktionslose Engine-Auswahl.“*

**Gewählte Architektur:** **Separater, vollständig isolierter Godot-4-ARKit-iOS-Prototyp** mit:
- eigener Bundle-ID: `de.driveassistant.ar.godot` (iPhone-only, `TARGETED_DEVICE_FAMILY=1`, kein iPad/Apple Watch)
- separatem manuellem Codemagic-Workflow: `ios-godot-experimental` (kein Auto-Trigger, kein Publishing, keine Produktions-Secrets)
- striktem Build-Flag-Konzept: `ENABLE_GODOT=false` ist im Produktionsbuild unverändert Standard – **keine** Godot-Bibliotheken, **keine** Godot-Assets, **keine** Initialisierung und **keine** funktionslose/simulierte Umschaltung in `Runner.app`
- nativem iOS-ARKit-Plugin (`experimental/godot/ios/`), Absturz-sicherem Safe-Mode-Marker (`GodotSafeBootMarker.swift`), eigener Speicherisolation (`user://room_rallye_godot_exp_v1.json`) und vergleichbaren Telemetrie-Metriken (`GodotDiagnosticsSampler.swift` + `performance_diagnostics.gd`).

## Integrationsprobe
Siehe [LibGodotEmbeddingProbe.swift](file:///C:/Users/Admin/Documents/GitHub/DriveBot-godot-experiment/experimental/godot/feasibility/LibGodotEmbeddingProbe.swift): dokumentiert die minimalen Grenzen (C-API-Einstieg, `CAMetalLayer`, Einmal-Initialisierung, `JPH::`-Konflikt), ohne in `Runner.app` einkompiliert zu werden.
