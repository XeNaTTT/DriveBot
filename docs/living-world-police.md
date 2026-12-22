# Phase 3 – Stadtverkehr und Fahndung

Grundlage von `feature/living-world-police` ist `7a79c7a` einschließlich Gameplay Physics V3 (`947047f`) und Stunts. Der Quellstand entspricht dem Baum von `main` bei `81b6708`. Beim Branchwechsel war die Arbeitskopie sauber. Keine neuen Abhängigkeiten, Serverdaten, Änderungen an App-ID, Signing oder Veröffentlichungsworkflow.

## Zuständigkeiten und Dateien

* `ios/Runner/RallyPursuit.h` enthält die kamerafrei testbaren Regeln, Grenzen und die Zustandsmaschine. `Runner-Bridging-Header.h` bindet sie ein.
* `ios/Runner/ArRacingView.swift` verwendet den bestehenden DisplayLink, den Simulationsplan und die Szenengeneration. `RallyPoliceDirector.swift` verwaltet Einheiten, Routen, Wahrnehmung, Sperren und Einsätze. Szenenänderungen laufen auf dem MainActor. Die vorhandene Bodenkarte von RallyDistrict liefert Höhen und bestätigte Zellen. Es gibt keinen zusätzlichen AR-Mesh-Leser.
* `ios/Runner/RallyPoliceModels.swift` und `RallyVehicleVisual.swift` verwenden drei eigene BAY-PD-Aufbauten mit vorhandenen Radaufhängungen und Jolt-Profilen. Streife, Interceptor und SUV messen 39, 35 und 50 mm. `RallyPoliceAir.swift` steuert den kinematischen Hubschrauber mit wiederverwendbarem Kegel und Lichtfleck.
* `ios/DriveBotJolt/Sources/DriveBotJolt.h`, `DriveBotJolt.mm` und `ios/Runner/SerializedJoltWorld.swift` transportieren Unfallverursachung und Kollisionspartner. Die Serienwarteschlange verwaltet weiterhin alle dynamischen Fahrzeuge. Die Polizei übergibt Gas, Lenkung und Bremse. Jolt liefert die Posen. Bei fehlerhafter Ausgabe eines einzelnen Verfolgers wird dessen ID über die vorhandene NPC-Fehlerbehandlung isoliert.
* `ios/Runner/RallyTraffic.swift` teilt die Verkehrskapazität, berücksichtigt Einsatzkorridore und pausiert fahrfähige Unfallgegner kurz. `RallyRace.swift` grenzt die Rennphasen ab. `RallyRecords.swift` sichert Zusatzpunkte im Stunt-Konto. `RallyWantedHUD.swift` vereint Anzeige und begrenzte Tonwiedergabe. `ios/Runner.xcodeproj/project.pbxproj` registriert die vier neuen Swift-Dateien.
* `test/rally_pursuit.c`, `ios/scripts/run_portable_physics.sh` und `ios/RunnerTests/RunnerTests.swift` ergänzen die Regressionstests.

## Spielregeln

| Sterne | Ab Punkten | Verbergen | Maximale Besetzung bei geeigneter Fläche |
| --- | ---: | ---: | --- |
| 1 | 100 | 6 s | Streife |
| 2 | 250 | 10 s | Zwei Wagen, einer fährt voraus |
| 3 | 450 | 15 s | Drei Wagen, Flanke oder mobile Sperre |
| 4 | 700 | 20 s | Vier Wagen einschließlich SUV |
| 5 | 1.000 | 25 s | Vier Wagen und höchstens ein Hubschrauber |

Erstmalige erfolgreiche Übernahme eines fremden Autos +100, selbst verursachter schwerer Unfall +40, erneutes Rammen innerhalb von 7 s +50, Polizeitreffer oder Sperrendurchbruch +100, Zerstörung eines Polizeiwagens +150, abgefeuerter Schuss +80, abgebrochene Anhaltung nach mehr als 1,3 s und Flucht über 0,09 m/s +50 mit 12 s Sperrzeit. Ein einzelner Schuss bleibt unter der ersten Sternschwelle. Die Zuordnung vergleicht am stärksten Kontakt die Normalanteile beider Punktgeschwindigkeiten. Erforderlich sind mindestens 0,24 m/s Annäherung, eigener Anteil über 0,16 m/s und Vorsprung über 0,035 m/s. 0,85 s Abstand zwischen gewerteten Aufprallen. Das ist bei Kettenunfällen eine Näherung.

Der erste Einsatz beginnt am Tatort. Beobachter prüfen Richtung, Reichweite (76 cm am Boden, 94 cm in der Luft), rekonstruierte Oberflächen, vertikale AR-Ebenen, Gebäude und Fahrzeughüllen. Die Kameraprojektion dient der unauffälligen Platzierung. Kurze Abtastlücken überbrückt die letzte Sichtung bis 0,29 s ohne Übernahme verborgener Koordinaten. Nach Sichtverlust folgt die Anfahrt zur letzten Sichtung, ab 1,6 s die Umgebungssuche. Sichtkontakt setzt die Suchzeit zurück. Unbeobachtete Fahrzeugwechsel ändern das gespeicherte Ziel nicht.

Die Polizei bremst vor Fußgängern. Festnahme erfordert etwa 3 s Sicht eines nahen Bodenfahrzeugs unter 10,1 cm Abstand und Spielertempo unter 0,027 m/s. Ein- und Ausstiegsanimationen zählen nicht. Nach GESTELLT wird die offene Combo verworfen und das reparierte Auto auf geprüftem Boden oder am letzten Stützpunkt mit erneuter Jolt-Kontaktprüfung eingesetzt. Schlägt die Vorbereitung fehl, greift der vorhandene Physikfehlerpfad. Die AR-Session bleibt bestehen. Ein Gebäudebesuch löscht keine Fahndung. Bei Countdown, Rennen und Ergebnis pausiert die Fahndungsuhr. Nach dem Rennen bleiben die Sterne erhalten, das Suchfenster beginnt neu und die Einsatzplanung wartet eine Sekunde.

Eine beobachtete Flucht bringt 100 Punkte pro höchstem Stern plus 25 je volle 10 s, höchstens zehn Zeitintervalle. 45 s Sperre gegen schnelles Wiederholen. Weitere Boni sind Fluchtsprung +200, Sperrendurchbruch +250, knappe Flucht +150 und Fahrzeugwechsel +150. Die Boni werden je Typ begrenzt und gehen direkt in die dauerhafte Stunt-Gesamtsumme. Geld, Combo-Multiplikator und Rennwertung bleiben unabhängig.

## Arbeitsgrenzen

* Jolt 60 Hz, Entscheidungen bis 15 Hz, HUD bis 10 Hz. Pro Entscheidung eine Bodensichtprobe und abwechselnd eine Luftsichtprobe. Zusätzliche kurze Freiraumprüfungen für Fahrwege und Flugvolumen. Keine zweite Spielschleife.
* Bis 12 Straßenfahrzeuge inklusive Polizei. Vier dynamische Verkehrsplätze werden zwischen Zivilverkehr und Polizei geteilt. Die separate Rennbesetzung bleibt erhalten. In 13 × 13 Zellen zu 8 cm gelten 6, 32, 72 und 136 bestätigte Zellen als Untergrenzen für einen bis vier Wagen. Einsatzversuche frühestens alle 0,55 s mit höchstens 32 Kandidaten. Abstand zum Spieler über 22,5 cm, auf Streife über 36 cm.
* Höchstens 96 expandierte Zellen je lokaler Suche. Frühestens nach 0,12 s eine gemeinsame Neuplanung, je Einheit mindestens 0,34 s. Engstellen und Steigungen erhalten zusätzliche, begrenzte Höhenprüfungen. Nach 0,82 s Stillstand unter Fahranforderung folgt ein kurzer Rückwärtsversuch und eine Alternativroute. Eine mobile Sperre besteht aus einem vorhandenen quer anfahrenden Wagen. Sie benötigt über 34 cm Vorlauf und eine überprüfte Umfahrung. Maximal 7 s Standauftrag, 12 s Abstand zwischen Aufträgen.
* Drei Modellvorlagen, vier unbeschädigte Reserveaufbauten, ein wiederverwendbarer Hubschrauber mit 6,5 cm Prüfradius, über 20 cm benötigter Freiraum, 70 cm Lichtreichweite. Zwei Sirenen, ein Rotor, begrenzte Signale. 32 Ereignis-IDs und maximal fünf ausstehende Bonusmeldungen.
* Bei Speicherwarnung oder ernster thermischer Belastung gilt das bestehende 30-s-Fenster. Modellreserven und entfernter Zivilverkehr werden abgebaut, Licht und Ton reduziert, entfernte Verfolger bevorzugt entfernt. Zielgrenze zwei Polizeiwagen, eine Sirene, kein neuer Hubschrauber, Planabstände 0,28 und 0,85 s. Die Zahlen sind Konfigurationsgrenzen. Gerätemessungen stehen aus.

## Tatsächlich geprüft unter Windows

* 167 Prüfungen in C11 mit Zig cc, darunter 100 wiederholte Verfolgungen, Suchzeiten aller Stufen, Verdeckung, Sichtwiederkehr, Wechsel, Anhaltung, Durchfahrts- und Fluggrenzen sowie Druckbudgets. Die Wiederholungen prüfen den Zustand und den begrenzten Ereignisspeicher. Sie messen keinen RealityKit-Speicher.
* 47 Stunt-Prüfungen und der portable V3-Fahrtest mit dem im Projekt festgelegten Jolt-Stand bestanden. Der Fahrtest enthält keine iOS-Polizeiszene.
* 231 Flutter-Tests bestanden. Flutter-Analyse meldete 30 Hinweise, keine Warnungen oder Fehler. Ruby-Kompatibilitäts- und Integrationstests mit konfigurierten C/C++-Compilern bestanden (19 + 10 Tests, 270 Assertions).
* 40 Swift-Dateien mit Tree-sitter syntaktisch geprüft, Shell-Syntax des portablen Testskripts geprüft. Kein Apple-SDK-Typcheck, kein Xcode-Archiv, kein ausgeführter XCTest und kein iPhone-Lauf in dieser Umgebung.

## Abnahme auf macOS und iPhone

1. Nach Freigabe des Branchs für CI in Codemagic die Commit-ID vergleichen, Flutter-Analyse und Tests wiederholen. Auf macOS mit dem festgelegten Jolt-Checkout `bash ios/scripts/run_portable_physics.sh` ausführen. Im eingerichteten Codemagic-Projekt `bash ios/scripts/run_gameplay_tests.sh` mit dem konfigurierten Simulator ausführen. RunnerTests zu Modellwiederverwendung, gemeinsamem Budget, HUD und Jolt-Kontakt prüfen. Getrennte Läufe mit `RALLY_SANITIZER=address` und `RALLY_SANITIZER=thread`. Main Thread Checker in Xcode. Gerätearchiv ohne Veröffentlichung erstellen, UUID und dSYM archivieren.
2. Auf einem LiDAR-iPhone eine große freie Fläche, Sofa, Tisch, Wand und einen Durchgang vollständig scannen. Eine zivile Übernahme auslösen, einen Treffer durch einen NPC abwarten, selbst rammen und gezielt schießen. Schwellen mit der Tabelle vergleichen. Normales Driften bleibt straffrei.
3. Spieler hinter Sofa und Gebäude verbergen, Telefon bei unverändertem Fahrzeug drehen. Suchbalken beobachten, kurz herausfahren, dann komplett verborgen bleiben. In Deckung und im Sichtfeld wechseln, zu Fuß fliehen und ein Gebäude besuchen. Anhaltung erst kurz abbrechen, dann bis GESTELLT stehen bleiben. Danach Steuerung, Schaden, Rekorde und AR-Ursprung prüfen.
4. Bei drei bis fünf Sternen Sperre umfahren und durchbrechen. Unter dem Tisch niedrige Durchfahrt testen. Bei fünf Sternen Fluggrenzen und Kegel an Wand, Schrank und Dach überprüfen. In engem Raum und ohne Mesh-Unterstützung muss das Bodenspiel weiterlaufen. HUD in beiden Querformaten, Tonrichtung und Ausblendung prüfen.
5. Mindestens 30 Minuten mit mehreren Rennen, Stunts, Festnahmen, Rückkehr aus dem Hintergrund, Trackingverlust und erneuten Platzierungen spielen. Für die Langzeitabnahme auf 60 Minuten verlängern. Bei Rennen auf vier Gegner und pausierte Fahndung achten. Speicherwarnung separat in der Entwicklungsumgebung simulieren. Mit Instruments die Intervalle „Pursuit decisions“, „Jolt step and encode“, CPU, Framezeiten, Allokationen und physische Speicherbelegung vor und nach gleichartigen Zyklen vergleichen. Sterne, aktive Polizei, Luftunterstützung, isolierte Einheiten, Bodies und Warnungen im Protokoll prüfen.

Offen bleiben insbesondere die Verlässlichkeit unvollständig rekonstruierter Hindernisse, enge oder mehrstöckige Räume, Routen bei dichtem Verkehr, die tatsächliche Luftfreiheit, das Timing von Festnahmen und die Kosten der Szenenabfragen. Ein lokaler Umfahrungstest beweist keine freie Route durch den ganzen Raum. Die Lichtprojektion ist ein visueller Effekt. Weder 60 FPS noch dauerhafte Absturzfreiheit sind belegt.
