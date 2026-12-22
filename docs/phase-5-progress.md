# Phase 5 – Dynamic Missions and Open World Events

## Bestandsaufnahme (Ausgangszustand)
- Branch-Basis: `codex/fix-arkit-classification` bei Commit `033684f`.
- Neuer lokaler Arbeitsbranch: `feature/dynamic-missions`.
- Tatsächlich vorhandene Systeme:
  - Phase 1: Jolt 60 Hz (`SerializedJoltWorld`), Schäden (`RallyCarDamage`), Offroad/Terrain, Bodenkarte (`RallyFloorMap`), Stadtviertel (`RallyDistrict`), Verkehr (`RallyTraffic`).
  - Phase 2: Stunts & Combos (`RallyStunts.h`, `RallyStuntHUD`, `RallyRecords`).
  - Phase 3: Polizei & Fahndung (`RallyPursuit.h`, `RallyPoliceDirector`, `RallyPoliceAir`, `RallyWantedHUD`).
  - Phase 4: Flutter-Wirtschaft/Garage (`lib/features/garage/*`) + natives Bargeld (`RallyInventory`) + Tuning-Suffixe in `RallyChassis.h`.
- Lokale Windows-Toolchain: `git`, `node` (v26.15.0), PowerShell 5.1. Nicht vorhanden: `flutter`, `dart`, `swift`, `swiftc`, `clang`, `ruby`, `python` (nur WindowsApps-Stub), Xcode/macOS.

## Abschnitt 1 – Missionsarchitektur und Zustandsmaschine
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionMath.h` (neu): C11-Zustandsmaschine, Zeitlimit-Berechnung, Anti-Cheat-Plausibilität, Auftraggeber-Stufen, begrenztes 64-Einträge-Prämien-Ledger, Event-Sperrprüfung.
  - `ios/Runner/Runner-Bridging-Header.h`: `#import "RallyMissionMath.h"`.
  - `ios/Runner/RallyMissionConfiguration.swift` (neu): Zentrale Balancing- und Budget-Parameter.
  - `ios/Runner/RallyMissionDefinition.swift` (neu): Datengetriebener `RallyMissionCatalog` mit allen 10 Missionstypen, 3 Schwierigkeitsgraden, Renn-/Stunt-/Präzisionsvarianten und 4 Auftraggebern.
  - `ios/Runner/RallyMissionObjective.swift` (neu): Alle 21 wiederverwendbaren Zieltypen + optionale Bonusziele.
  - `ios/Runner/RallyMissionState.swift` (neu): Zustandsmaschine, Fehlergründe, Pausengründe, Laufzeitinstanz, Taxi-Bewertung, Telemetrie-Snapshot.
- **Testergebnisse:** Lokale Xcode/Swift/C-Compiler fehlen unter Windows; abschließende statische Node.js-Verifikation folgt in Abschnitt 10.
- **Bekannte Fehler:** keine.
- **Offene Aufgaben:** Abschnitte 2–10.
- **Nächster Arbeitsschritt:** Abschnitt 2 – Dynamische Platzierung und Erreichbarkeit (`RallyMissionPlacement.swift`).

## Abschnitt 2 – Dynamische Platzierung und Erreichbarkeit
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionPlacement.swift` (neu): Geometrie-Analyse mit festem Zellbudget (256 Zellen), Korridor-/Rampen-/Versteck-Erkennung, Erreichbarkeitsprüfung auf `RallyFloorMap`, Zeitlimit-Berechnung nach realem Fahrprofil, Präzisions-Layout nach Fahrzeugbreite/Wendekreis/Bremsweg, Relokalisierung bei AR-Änderungen.
  - `ios/Runner/RallyDistrict.swift`: Read-only Accessors (`missionFloorY`, `blockedCellCount`, `missionObstacles`, `missionBuildings`, `isBuildingIntact`) und `missionVisit` für Gebäudeinteraktion (2 s Aufenthalt).
  - `ios/Runner.xcodeproj/project.pbxproj`: `RallyMissionPlacement.swift` registriert.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 3 – Auftraggeber, Fortschritt, Generator und 3D-Marker.

## Abschnitt 3 – Auftraggeber und Missionsangebote
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionGiver.swift` (neu): Rico (Orange), Valentina (Pink), Frankie (Gold), Maya (Türkis) mit deutschen Dialogen, Begrüßungen, Erfolgs-/Fehlschlagsreaktionen, Initialen und Symbolen.
  - `ios/Runner/RallyMissionProgress.swift` (neu): Persistenter Store (`room_rallye.missions.progress.v1`) für Stufen (1–5), abgeschlossene Vorlagen, Wiederholungsvermeidung, Kosmetika und Prämien-IDs.
  - `ios/Runner/RallyMissionGenerator.swift` (neu): Raumgeometrie-gewichtete Missionsauswahl, Erreichbarkeitsprüfung aller Ziele, dynamische Rampen-Erkennung inkl. Bau-Hinweis.
  - `ios/Runner/RallyMissionVisuals.swift` (neu): Gepoolte, iOS-15-kompatible 3D-Marker (schwebend/rotierend unter Berücksichtigung von Reduce Motion), Pakete, Koffer, Schatz, NPC, Kegel-Pool (max. 8) und Zielringe.
  - `ios/Runner.xcodeproj/project.pbxproj`: 4 neue Swift-Dateien registriert.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 4 – `RallyMissionDirector` (Zustandsmaschine, Expresslieferung, Taxifahrt, Fahrzeugbeschaffung) & `RallyTraffic`-Markierung.

## Abschnitt 4 – Kurier-, Taxi- und Fahrzeugmissionen
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionDirector.swift` (neu): Ereignisbasierter Missions-Director mit vollständiger Zustandsmaschine (`AVAILABLE`, `OFFERED`, `ACCEPTED`, `ACTIVE`, `PAUSED`, `COMPLETED`, `FAILED`, `CANCELLED`), allen 21 Zieltypen, bewusster Bestätigung, Anti-Cheat, AR-Relokalisierung, Expresslieferung, Taxifahrt (inkl. Trinkgeld-Bewertung) und Fahrzeugbeschaffung.
  - `ios/Runner/RallyTraffic.swift`: `isMissionVehicle` und `colorName` ergänzt; Schutz gegen `trimDistant` und Zerstörung durch Waffen.
  - `ios/Runner.xcodeproj/project.pbxproj`: `RallyMissionDirector.swift` registriert.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 5 – Polizei-Hooks (`RallyPoliceDirector.swift`) für Geldtransport & Fluchtwagen sowie AR-Robustheit.

## Abschnitt 5 – Verfolgungs- und Transportmissionen
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyPoliceDirector.swift`: `isPursuitSystemAvailable`, `escapedLastPursuit`, `bustedLastPursuit` und `triggerMissionPursuit(stars:at:)` ergänzt – volle Wiederverwendung der bestehenden Fahndungs-KI.
  - `ios/Runner/RallyMissionDirector.swift`: Lebenszyklus-Pausenmethoden für Trackingverlust, AR-Unterbrechung und Hintergrundwechsel sowie `verifyRequiredSystems(_:)`.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 6 – Integration in `RallyRace.swift` (Rennen, Zeitfahren, Sprint, Checkpoint) und Stunt-/Rampen-Logik.

## Abschnitt 6 – Renn- und Stunt-Challenges
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyRace.swift`: `suppressStandaloneVictoryPrize`, `missionVariant`, `startMissionRace(course:variant:in:)`, Solo-Modus ohne NPCs für Zeitfahren/Sprint/Checkpoint-Challenges, Fortschritts-Getters und Unterdrückung doppelter Siegesprämien.
  - `ios/Runner/RallyMissionDirector.swift`: `notifyNewRampDetected(_:)` für dynamisch im laufenden Betrieb gescannte Rampen.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 7 – Feinschliff für Schatzsuche, Pannenhilfe und Präzisionsfahren (Rückwärts-Einparkprüfung, Kegel-Treffer-Erkennung).

## Abschnitt 7 – Schatzsuche, Pannenhilfe und Präzisionsfahren
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionState.swift`: `hitConeIndices` für eindeutige Kegel-Kollisionserfassung.
  - `ios/Runner/RallyMissionDirector.swift`: `repairProgressFraction`, `activePrecisionLayout`, `checkPrecisionConeHits(at:vehicleRadius:)` ohne zusätzliche Jolt-Bodies sowie Ausrichtungsprüfung für Rückwärts-Einparken.
  - `ios/Runner/RallyMissionVisuals.swift`: `toppleCone(at:)` mit Berücksichtigung von Reduce Motion.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 8 – Spontane Open-World-Ereignisse (`RallyWorldEventDirector.swift`).

## Abschnitt 8 – Spontane Open-World-Ereignisse
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyWorldEventDirector.swift` (neu): 6 optionale Ereignistypen (Panne, verlorene Lieferung, Straßenduell, seltenes Fahrzeug, Mitfahrgelegenheit, Eil-Schatz), max. 1 gleichzeitig, 90–180 s aktive Abklingzeit, automatische Unterdrückung bei aktiver Mission/Rennen/Fahndung/Gebäudebesuch, Auto-Ablauf bei Ignorieren.
  - `ios/Runner.xcodeproj/project.pbxproj`: `RallyWorldEventDirector.swift` registriert.
- **Testergebnisse:** Ausstehend (Xcode/Swift nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 9 – HUD (`RallyMissionHUD`), `RallyMissionRewards`, `RallyDirectionHUD`, `RallyInventory`, `ArRacingView` und Flutter-Wirtschaftsanbindung.

## Abschnitt 9 – HUD und Wirtschaftsintegration
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/Runner/RallyMissionRewards.swift` (neu): Doppelte Einmalauszahlungs-Absicherung (C11-Ringpuffer + persistenter Store) sowie Flutter-Payload.
  - `ios/Runner/RallyMissionHUD.swift` (neu): `RallyMissionHUD` (Safe Area oben links), `RallyMissionOfferView`, `RallyMissionResultView` (Erfolg/Fehlschlag mit Haptik & Retry), `RallyWorldEventToast`.
  - `ios/Runner/RallyInventory.swift`: `awardMission(id:amount:)` mit begrenzter Prämienhistorie (256 IDs).
  - `ios/Runner/RallyDirectionHUD.swift`: Missions-Richtungspfeil in Auftraggeberfarbe mit Entfernungslabel.
  - `ios/Runner/ArRacingView.swift`: Ereignisbasierte Einbindung in bestehende 15-Hz-/10-Hz-Takte, keine neue Game Loop, Unterdrückung doppelter Rennprämien, AR-Pausen-/Reset-Hooks.
  - `lib/features/garage/domain/rally_economy.dart`: `RallyRewardReason.mission` und `RallyRewardReason.worldEvent`.
  - `lib/features/ar_racing/presentation/ar_racing_screen.dart`: `missionReward`-Handler auf dem bestehenden MethodChannel.
  - `ios/Runner.xcodeproj/project.pbxproj`: `RallyMissionRewards.swift` und `RallyMissionHUD.swift` registriert.
- **Testergebnisse:** Ausstehend (Xcode/Swift/Flutter nicht auf Windows installiert).
- **Bekannte Fehler:** keine.
- **Nächster Arbeitsschritt:** Abschnitt 10 – Automatisierte Tests (`RallyMissionTests.swift`, `test/rally_missions.c`, Flutter-Test), Dokumentation (`docs/dynamic-missions.md`) und lokale statische Verifikation.

## Abschnitt 10 – Tests, Performance und Dokumentation
- **Status:** abgeschlossen
- **Dateien:**
  - `ios/RunnerTests/RallyMissionTests.swift` (neu): 25 deterministische Unit-Tests für sämtliche Anforderungen aus Abschnitt 23 inkl. Taxi-Trinkgeld und Rampen-Erkennung.
  - `test/rally_missions.c` (neu): Portabler C11-Test für `RallyMissionMath.h` (Zustandsmaschine, Zeitlimits, Anti-Cheat, Auftraggeber-Stufen, 200 Wiederholungen auf begrenztem Prämien-Ledger, Event-Sperre).
  - `ios/scripts/run_portable_physics.sh`: `rally_missions.c` in die portable Physik-/Logik-Suite aufgenommen.
  - `test/features/garage/rally_economy_test.dart`: Einmalauszahlung und JSON-Roundtrip für `RallyRewardReason.mission` und `RallyRewardReason.worldEvent`.
  - `docs/dynamic-missions.md` (neu): Vollständige Systemdokumentation, Performance-Garantien und iPhone-/Codemagic-Abnahme.
  - `ios/Runner.xcodeproj/project.pbxproj`: `RallyMissionTests.swift` im Target `RunnerTests` registriert.
- **Tatsächlich ausgeführte lokale Prüfungen (Windows):**
  - Statische Node.js-Verifikation: **208/208 bestanden** (Klammer-/Syntax-Balance in 26 Dateien, keine `.classification ==/!=`, keine `generateCylinder`-Aufrufe, keine `print(`-Leaks, alle Ruby-Kompatibilitätsverträge aus `test/ar_racing_ios_compatibility_test.rb`, `project.pbxproj`-Referenzen & eindeutige IDs, alle 21 Zieltypen, 4 Auftraggeber, 10 Missionstypen, Bridging-Header, Secret-Check).
- **Nicht ausführbar unter Windows (für macOS/Codemagic offen):**
  - `flutter analyze --no-fatal-infos --no-pub` / `flutter test --no-pub` (Flutter/Dart nicht installiert)
  - `bash ios/scripts/run_portable_physics.sh` (`clang`/Jolt-Checkout fehlen lokal)
  - `ruby test/ar_racing_ios_compatibility_test.rb` (Ruby nicht installiert)
  - `bash ios/scripts/run_gameplay_tests.sh` / Xcode-Archivbuild / iPhone-Test (macOS/Xcode fehlen lokal)
- **Bekannte Fehler:** keine lokalen Verifikationsfehler.
- **Offene Aufgaben:** Codemagic-/macOS-Build, Ausführung von `RallyMissionTests.swift`, `rally_missions.c`, Flutter-Tests sowie iPhone-Gerätetest.
