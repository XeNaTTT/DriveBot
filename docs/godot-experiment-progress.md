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

## Abschnitt 7 – Codemagic TestFlight-Pipeline (`de.driveassistant.ar.godot`)
- **Status:** abgeschlossen (bereit für manuellen Codemagic-Lauf nach `git push`)
- **Änderungen:**
  - `codemagic.yaml`: Workflow `ios-godot-experimental` auf manuellen TestFlight-Build für die separate App `de.driveassistant.ar.godot` erweitert (automatischer Download & Cache von Godot `4.6-stable` CLI + iOS-Export-Templates, `icon.png`-Kopie, `ITSAppUsesNonExemptEncryption=false`, `xcode-project use-profiles` + `build-ipa`, `submit_to_testflight: true`, `submit_to_app_store: false`, weiterhin kein `triggering:`).
  - `experimental/godot/project/scripts/ar_camera_backdrop.gd`: Echter Live-Kamerafeed über Godots eingebautes `CameraServer`/`CameraFeed`/`CameraTexture` (YCbCr, Rückkamera) als Fallback ohne C++-ARKit-Plugin.
  - `experimental/godot/project/scripts/main_ar_controller.gd`: Startet Live-Kamera, setzt stabile Tabletop-Perspektive + `2,6 m × 2,6 m`-Bodenplatte, liest reale Neigungslenkung über `Input.get_gravity()` und erlaubt Platzieren per Tipp/Klick.
  - `experimental/godot/project/export_presets.cfg` & `project.godot`: Team-ID `QLQ959FUNR`, `app-store`-Export, `plugins/GodotARKitBridge=false` für saubere Verlinkung mit den offiziellen Godot-4.6-Templates, App-Icon-Referenzen.
  - `experimental/godot/scripts/verify_godot_experiment.js`: Isolationsprüfung schützt jetzt explizit vor Classic-Bundle-ID (`de.driveassistant.ar`), Classic-Apple-ID (`6772303578`) und `submit_to_app_store: true`.
- **Offen (Codemagic/iPhone):** Manueller TestFlight-Build auf Codemagic, Ersttest des Live-Kamerafeeds, der Neigungslenkung und der Performance auf dem iPhone.

## Abschnitt 8 – Next-Gen AR Grafik-Upgrade (GTA-6-Look auf Godot 4.6 Mobile/Metal)
- **Status:** abgeschlossen (statisch verifiziert, bereit für manuellen Codemagic-iOS-Build & iPhone-Sichtabnahme)
- **Architektur & Classic-Isolation:** Ausschließlich Dateien unter `experimental/godot/` sowie dieses Fortschrittsprotokoll geändert. Alle Classic-Dateien (`ios/Runner/**`, `ios/DriveBotJolt/**`, `lib/**`, `ios/Podfile`, `ios/Runner.xcodeproj/project.pbxproj`, `codemagic.yaml`) bleiben unangetastet. Strikt Mobile/Metal-kompatibel (keine Forward+-Features wie `SDFGI`, `SSAO`, `SSIL`, `SSR` oder `Volumetric Fog`).
- **Neue/erweiterte Dateien:**
  - `experimental/godot/project/project.godot`: 2048px PCF13 weiche Schatten (`directional_shadow/soft_shadow_filter_quality=3`), 1024px Positional-Shadow-Atlas, transparenter AR-Clear-Color.
  - `experimental/godot/project/shaders/pbr_weathered_surface.gdshader`: Prozeduraler High-Frequency-Normal-Mapping- & PBR-Shader für 6 Oberflächenstile (Autolack mit Lackabplatzern/Mikrokratzern/Ölflecken/Clearcoat, verschraubter Stahl mit Nieten, Gitterrost-Metallboden mit Staub in Vertiefungen, gesteppte Polsterung & genähtes Leder, geflochtene Kabel & Reifenprofil, verwitterter Art-Deco-Beton/Stuck).
  - `experimental/godot/project/shaders/ar_shadow_catcher.gdshader`: Nativer `shadow_to_opacity`-AR-Schattenfänger auf Render-Layer 2 (nur von `SunLight` beleuchtet).
  - `experimental/godot/project/shaders/contact_shadow.gdshader`: Rounded-Box-SDF-Kontaktschatten für Fahrzeuge, Bürostühle, Kabel, Rampen, Gebäude und Pilot.
  - `experimental/godot/project/shaders/volumetric_shaft.gdshader`: Additive volumetrische Lichtstrahlen mit Fresnel-Randverlauf und driftenden Schwaden.
  - `experimental/godot/project/shaders/cinematic_ar_post.gdshader`: Post-Process-Pass (`CanvasLayer 0`, unterhalb `HUD layer = 1`) mit Rand-Chromatischer-Aberration, GTA-6-Teal-&-Orange-Color-Grading, tiefen Schwarztönen, Vignette und 24-fps-35mm-Filmkorn.
  - `experimental/godot/project/shaders/arkit_ycbcr_passthrough.gdshader`: Dezente Kontrastanpassung (`ar_contrast`) und sauberer dunkler Studio-Gradient ohne Fake-Kamerabild bei fehlendem Feed.
  - `experimental/godot/project/scripts/pbr_material_library.gd`: Gemeinsame Shader- & Material-Cache-Fabrik + Kontaktschatten-Helfer.
  - `experimental/godot/project/scripts/ar_lighting_rig.gd`: `WorldEnvironment` (`BG_CLEAR_COLOR`, `AMBIENT_SOURCE_SKY` Golden-Hour-IBL, `TONE_MAPPER_ACES`, HDR-Glow/Bloom), `SunLight` + warm/cyan simulierte GI-Bounce-Lichter, `ReflectionProbe`, 4 goldene + 1 cyan volumetrische Lichtstrahlen, 140 driftende Staubpartikel (`MultiMeshInstance3D`) und Live-Presets (`ULTRA`, `BALANCED`, `RAW AR`).
  - `experimental/godot/project/scripts/vehicle_visual_builder.gd` & `caravan_controller.gd`: Detaillierte 5-cm-Karosserien (`compact`, `sport`, `offroad`) mit Cockpit-Ledersitzen, verschraubten Stoßstangen, Dachträgern/Spoilern, HDR-Scheinwerferkegeln, dynamischen Brems-/Rückfahrlichtern, leuchtenden cyan Hover-Radfelgen + 3 geparkte Straßenfahrzeuge (Cabrio, Pickup, Limousine).
  - `experimental/godot/project/scripts/ar_district_builder.gd`: Hero-Garage mit großem panoramischem Golden-Hour-Raumfenster, Gitterrostboden, gesteppten Wandpolstern, leuchtendem cyan Neon-Deckenring, 2 genähten Leder-Bürostühlen, Dual-Monitoren, geflochtenen Bodenkabeln sowie Vice Art-Deco Diner, Küsten-Betonturm und Stahl-Depot.
  - `experimental/godot/project/scripts/ar_game_elements.gd`: Holografisches Platzierungs-Fadenkreuz, 3 Checkpoint-Renntore mit Durchfahrts-Erkennung & HDR-Puls, verwitterte Gitterrost-Stuntrampe mit Jolt-Kollider, 4 Straßenlaternen mit Lichtkegeln und Betonbarrieren.
  - `experimental/godot/project/scripts/pilot_walker.gd` & `scenes/pilot_walker.tscn`: Artikulierter Pilot mit gesteppter Jacke, Visierhelm, cyan Rucksack-Kern, animierten Armen/Beinen, `CollisionShape3D` und Kontaktschatten; steuerbar über `GAS`/`BREMSE` + Neigung.
  - `experimental/godot/project/scripts/ar_world_sync.gd`, `scenes/main_ar.tscn`, `scripts/main_ar_controller.gd`: Layer-2-Schattenfänger auf allen AR-Ebenen, `PostProcessLayer`, kontrastreiches Driving-Safe-HUD mit `FAHRZEUG`-, `GRAFIK: ULTRA`-Preset-Schalter und `TOR/RUNDE/AIR`-Anzeige.
  - `experimental/godot/scripts/verify_godot_experiment.js`: Erweiterte Prüfungen für PBR-Shader, `shadow_to_opacity`, Post-FX, Mobile-Renderer-Sicherheit, `load_steps`, Ressourcen-IDs und `res://`-Auflösung.
- **Bekannte Einschränkungen:** Unter Windows sind weder macOS/Xcode noch die Godot-4.6-CLI installiert; Kompilierung der Shader auf Apple Metal, visuelle Feinabstimmung und reale 60-FPS-/Speichermessungen erfordern den manuellen Codemagic-Build (`ios-godot-experimental`) auf einem physischen iPhone.

## Abschnitt 9 – Vollständiger Room-Rallye-Feature-Nachbau & iOS-Kamera/Rad-Bugfixes
- **Status:** abgeschlossen (statisch verifiziert, bereit für Commit/Push & manuellen Codemagic-Build)
- **Behobene Fehler aus dem iPhone-Test:**
  - **Weißer Bildschirm:** `window/size/transparent=false`, `viewport/transparent_background=false`, native **`Environment.BG_CAMERA_FEED` + `background_camera_feed_id`** auf Apple Metal (mit Golden-Hour-`BG_SKY`-Fallback statt blendendem Weiß) sowie automatischem Kamera-Retry und `Cam: LIVE(ID)`-Status im HUD.
  - **Schwebende Räder (15 cm Abstand):** Alle 4 `VehicleWheel3D`-Nodes explizit auf `position.y = -0.0042`, `wheel_rest_length = 0.0045`, `suspension_travel = 0.004`, `suspension_stiffness = 32.0`, `suspension_max_force = 6.0` und `wheel_friction_slip = 3.2` skaliert.
- **Nachgebaute Room-Rallye-Systeme (alle in `experimental/godot/project/scripts/`):**
  - `ar_district_builder.gd`: Hero-Garage + alle **5 interaktiven Shops** (`NOS Garage`, `Sunset Moto`, `Blue Patrol`, `Aero Hangar`, `Rocket Works`) + **3 zerstörbare Wohnhäuser** (Trümmerphysik + `$50`-Bargeld-Drops).
  - `vehicle_visual_builder.gd` & `caravan_controller.gd`: **Cessna-Tragflächen** (Gleitauftrieb), **Polizeisirenen-Leuchtbalken** (7-Hz-Rot/Blau), **NOS-Booster-Flammen**, **Sunset Moto**, **Straßenfahrzeug-Übernahme**, **BAY-PD-Einsatzfahrzeuge** (`cruiser`, `interceptor`, `suv`) & **Polizeihubschrauber** mit Suchscheinwerfer, Schaden & Tuning.
  - `ar_traffic_system.gd`: 4 fahrende Straßenfahrzeuge, Anhalten vor Fußgängern, Ausweichen bei Sirene & Fahrzeugübernahme.
  - `ar_race_system.gd`: Checkpoint-Rennen mit **3-2-1-GO!**, **4 KI-Gegnern**, 6 Toren + türkisem Schachbrett-**ZIEL**, Live-Rang & `$250`-Siegprämie.
  - `ar_police_system.gd`: **1–5-Sterne-Fahndung**, Versteck-Timer (`6/10/15/20/25 s`), bis zu 4 BAY-PD-Wagen + 5★-Hubschrauber, `GESTELLT` & `ENTKOMMEN`.
  - `ar_mission_system.gd`: 4 Auftraggeber (**Rico**, **Valentina**, **Frankie**, **Maya**), bewusste Annahme über Angebotskarte, Zielmarker & spontane Events (`+$100`).
  - `ar_inventory_combat.gd`: **Laserschwert**, **Virtuelles Gewehr**, **Raketenwerfer** (zerstört Häuser & Polizeiwagen) + einsammelbare `$50`-Scheine.
  - `ar_stunts_records.gd`: Airtime/Big/Mega Air, Weit-/Hochsprung, Perfekte Landung, Drift, Donut, Beinaheunfall, Vollgas & Combo-Multiplikator (`×1.0`–`×5.0`).
  - `ar_hud_overlays.gd`: Runder **Tacho** (Flügelring, NOS, Schaden, Zu-Fuß-Badge), **5-Sterne-Fahndungsanzeige**, **Richtungs-Randpfeil**, Stunt/Combo-Leiste, Kontext-Button, **Waffenrad**, Missionskarte, **Garage & Tuning**, **Rekorde**.
  - `ar_audio_sfx.gd` & `save_isolation.gd`: Gepoolte Audio-Wiedergabe + isolierte Persistenz für Guthaben, Fuhrpark, Upgrades, Rekorde & Einmalprämien (`user://room_rallye_godot_exp_v1.json`).
- **Isolations-Hinweis:** Keine Classic-Datei (`ios/Runner/**`, `ios/DriveBotJolt/**`, `lib/**`, `ios/Podfile`, `ios/Runner.xcodeproj/project.pbxproj`, `codemagic.yaml`) wurde verändert.
