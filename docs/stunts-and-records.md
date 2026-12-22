# Stunts und persönliche Rekorde

Die [Fahndung in Phase 3](living-world-police.md) ergänzt direkte Stunt-Boni und beschreibt das Verhalten von Combos bei einer Festnahme.

Ausgangspunkt ist Gameplay Physics V3 auf 947047f. Branch feature/stunts-and-records. Die Arbeitskopie war beim Wechsel sauber. Die Fahrzeugabstimmung, Jolt-Integration, Rennplatzierung und Spielwährung bleiben unverändert.

## Datenfluss

Phase 1 lieferte pro Ausgabe Position, Tempo, vier Radtransformationen, Anzahl der Bodenkontakte, seitlichen Schlupf, Flugphase, Landegeschwindigkeit, stärksten Treffer und NPC-Zustände. Die Ausgabe fasst bis zu vier 60-Hz-Schritte zusammen. Für Rotationen, Kontaktseiten und kurze Flugphasen muss jeder einzelne Schritt ausgewertet werden.

DriveBotJolt.mm liest nach jedem integrierten Schritt zusätzlich die vier Kontaktbits, gemittelte Bodennormale, lineare und Winkelgeschwindigkeit, Kontrollhilfe, Gas, NOS und die dynamischen Nachbarn. Beschleunigung wird über die Geschwindigkeitsänderung geprüft. RallyChassis.h liefert beiden Pfaden dieselben Boxmaße. Die Beobachtung ändert keine Kräfte, Collider oder Eingaben. RallyStunts.h enthält Konfiguration, Detektor, Wertung und Combo ohne Apple-Frameworks. Die Jolt-Welt besitzt genau einen Beobachter für das Spielerfahrzeug. Bis zu acht dynamische Nachbarn dienen ausschließlich der Erkennung knapper Begegnungen.

Ein festes Ausgabefeld mit 24 Plätzen bündelt Ereignisse über höchstens vier Schritte. Nur ausgefüllte Einträge erzeugen Objective-C-Ereignisse. SerializedJoltWorld übernimmt kompakte Werte in unveränderliche Swift-Strukturen. Der bestehende Display-Link zählt die Punkte hoch. Das native HUD prüft seine Position im vorhandenen 10-Hz-HUD-Takt. Es nutzt Safe Area, sichtbare Bedienelemente, Randpfeile und die Projektion von Fahrzeug und aktuellem Tor. Sind alle drei Positionen belegt, bleibt die Anzeige ausgeblendet. Die Startampel hat Vorrang. Es gibt keine zusätzlichen AR-Abfragen für Geometrie, Timer, Textmeshes oder Bodies.

## Abstimmung und Punkte

Alle Distanzen sind reale Meter im AR-Koordinatensystem. Ein Fahrzeug ist etwa 5 cm lang. Die Ausgangswerte für die Erkennung stehen in RallyStunts::Configuration. Die Messung erfolgt in ganzen 60-Hz-Schritten.

| Manöver | Erkennung | Basispunkte |
| --- | --- | --- |
| Airtime, Big Air, Mega Air | 12, 30, 60 kontaktlose Schritte. Absprung ab 0,12 m/s aufwärts oder fahrend über eine Kante. Ohne Aufwärtsbewegung muss die Landung mindestens 2 cm tiefer liegen. | Nur höchste Stufe mit 100, 250 oder 500 plus 150 pro Sekunde oberhalb der jeweiligen Schwelle |
| Weitsprung | Horizontale Verschiebung vom letzten Stützpunkt bis zum ersten Aufsetzen, ab 5 cm | 540 pro Meter, 100–1.000 |
| Hochsprung | Höchstes Y relativ zum Absprung, ab 1,2 cm | 3.100 pro Meter, 100–750 |
| Drift | Mindestens 0,16 m/s, 15° seitliche Abweichung, Schlupfsignal ab 0,055, Bewegung und mindestens zwei Radkontakte für 0,35 s. Abschluss nach 0,10 s Stabilisierung | 640 pro Meter plus 100 mal Summe aus mittlerem Winkel in rad und mittlerem Tempo in m/s plus Dauer in Ticks, 50–1.000 |
| Donut | 360° kontinuierlich unter Driftbedingungen, keine zweite Driftwertung für denselben Kreis | 150 geteilt durch Wiederholungsnummer, mindestens 15 |
| Frontflip, Backflip, Barrel Roll | Ganze Umdrehungen um lokale X- oder Z-Achse | 500, 500 oder 600. Doppelter Überschlag 1.200, jede weitere volle Umdrehung 500 |
| Luftdrehung | Größte zusammenhängende Drehung um Welt-Y, 180°, 360°, 540°, 720° | Nur höchste Stufe mit 150, 300, 500 oder 800 |
| Zweiradfahrt | Nur linkes oder rechtes Radpaar, mindestens 0,35 s und 0,16 m/s, kein Motorrad | 700 pro Meter plus Ticks, 100–500 |
| Beinaheunfall | Bewegter dynamischer NPC ab 0,035 m/s, Relativtempo ab 0,23 m/s, positive Boxlücke unter 1,6 cm, anschließend mindestens 5 cm vorbei, ohne erkannten Kontakt | 200 einmal je Begegnung |
| Perfekte Landung | Sechs stabile Schritte, mindestens drei Räder, Ausrichtung zur Bodennormalen mit Skalarprodukt ab 0,95, unter 2,4 rad/s, über 0,07 m/s weiterfahren, Landegeschwindigkeit höchstens 1,05 m/s und normaler Treffer unter 0,12 m/s | 250 |
| Vollgas | Mindestens 94 % des Profilziels, bei NOS vom 1,5-fachen Ziel. Gas über 70 %, mindestens drei Radkontakte. Erneut bereit unter 55 % des Normalziels | 50 |

Die kürzeste relative Quaternion-Drehung wird mit der Winkelgeschwindigkeit abgeglichen. Der dominierende Achsenanteil zählt pro Schritt einmal. Komplexe schräge Mischrotationen können dadurch konservativ bewertet werden. Kleine Unterbrechungen zählen nicht als Sprung. Die erste Berührung beendet die Streckenmessung, die Wertung wartet auf eine stabile Landung. Eine harte aufrechte Landung darf den Sprung behalten und den Perfekt-Bonus verlieren.

Die Combo wartet 180 Schritte nach dem letzten Erfolg. In der Luft und beim Driften hält die Uhr an. Faktor = min(5, 1 + 0,5 × (Anzahl − 1)). Die gerundete Summe der Basispunkte mal Faktor wird einmal bei Ablauf gutgeschrieben. Ein schwerer Treffer ab 0,49 m/s normaler Schließgeschwindigkeit, eine gestützte Kipplage oder eine misslungene Landung verwirft die offene Combo. Einzelrekorde für bereits abgeschlossene Tricks bleiben erhalten. Es gibt keine Umrechnung in Spielgeld.

## Speicherung und Unterbrechungen

RallyRecords hält pro Kennzahl einen Bestwert mit Datum, Modell und verfügbaren Upgrade-Angaben. Strecke und Punkte sind fahrzeugübergreifende Summen. Combo-Größe, Multiplikator und Combo-Punktzahl gelten erst nach Sicherung. Ein kleines JSON-Dokument unter rally.personal.v1 in lokalen UserDefaults wird bei Ereignissen, Unterbrechungen und während der Fahrt in Fünf-Sekunden-Abständen bei Änderungen aktualisiert. Bei abruptem Prozessende können die letzten nicht gespeicherten Meter oder Tempospitzen fehlen. Keine Cloud, kein Konto. Die Übersicht ist über Einstellungen im Spiel und das iOS-Profilmenü vor dem Scan erreichbar. Flutter sendet dafür nur ein Öffnungskommando.

Die Generation entwertet ausstehende Resultate bei Spielmodus-, Session- und Trackingwechsel. Nach einer Unterbrechung sind 18 stabile Schritte zur Freigabe erforderlich. Zeitsprünge über 100 ms, nicht endliche Werte, unplausible Verschiebung, Wechsel der Body-ID und aktive Aufrichthilfe verwerfen Messungen ohne Crash-Meldung. Die Prüfung kann eine physikalisch plausible, aber fehlerhafte AR-Oberfläche nicht sicher von einem echten Hindernis unterscheiden. Volle Ereignisse bleiben von der Rennwertung getrennt.

## Reproduzierbare Prüfung

- Windows mit lokalem Flutter-SDK. 231 Tests bestanden, einschließlich Öffnen der Übersicht im Gastmodus. Analyse mit 30 Hinweisen und ohne Fehler oder Warnungen.
- Zwei Ruby-Suiten mit 29 Tests, 270 Assertions, ohne Fehler oder übersprungene Tests. Bestehende portable Jolt-Strecke und Reifentests bestanden.
- test/rally_stunts.cpp mit Zig C++17 und den festgelegten Jolt-Headern, mit und ohne -O2 ausgeführt. 47 Prüfungen bestanden. 216.000 synthetische Ticks entsprechen einer Stunde bei 60 Hz. Auf diesem Host belegt Engine 736 Bytes und Output 440 Bytes laut sizeof. Das erfasst weder Stack-Temporärwerte noch Swift, UIKit oder den Gesamtspeicher der App.
- 36 Swift-Dateien syntaktisch geprüft. Die neuen XCTest-Fälle zu Speicherung, schlechteren Werten, Combo-Sicherung, Übersicht und HUD-Verdrängung sind unter Windows nicht ausführbar. Das portable Skript wurde auf Bash-Syntax geprüft. Auf macOS/Linux mit JOLT_ROOT auf dem gepinnten Checkout bash ios/scripts/run_portable_physics.sh ausführen.
- Auf Mac/Codemagic die bestehenden RunnerTests über ios/scripts/run_gameplay_tests.sh, gesonderte Sanitizer-Läufe und einen iOS-Archivbuild ausführen. Die Codemagic-Konfiguration blieb unverändert. Kein Nachweis für iOS-Build, tatsächlichen Speicherbedarf, 60 FPS oder Absturzfreiheit.

## Gerätetest

1. Im Profilmenü als Gast REKORDE öffnen. Platzhalter prüfen. Raum scannen, Auto platzieren und normal geradeaus fahren. Stillstand, leichtes Anfahren und kleine Unebenheiten dürfen keine Combo auslösen.
2. Vollgas halten, dann unter 55 % abbremsen und mit NOS beschleunigen. Pro Anlauf eine Wertung prüfen. Nach drei Sekunden ohne weiteren Trick müssen die Punkte genau einmal in der Übersicht stehen.
3. Eine stabile, gut gescannte Rampe mit und ohne Flügel anfahren. Flugzeit, höchste Stelle und Landepunkt mit einer markierten Strecke vergleichen. Nach sauberer Landung mehrere Kategorien, eine gemeinsame Combo und höchstens eine Rekordmeldung prüfen.
4. Eine schnelle Kurve mit Gegenlenken beenden, anschließend enge Kreise probieren. An einem fahrenden NPC knapp vorbeiziehen. Zum Vergleich anstoßen. Seitlich über eine niedrige Schräge fahren. Punkte für einen geparkten NPC oder Drehen auf der Stelle ausschließen.
5. Mit laufender Combo eine Wand streifen und danach frontal treffen. Nur offene Punkte dürfen verloren gehen. Anschließend Reset, Fahrzeugwechsel, Aussteigen, App-Wechsel und Trackingverlust während eines Tricks testen. Technische Abbrüche müssen still bleiben.
6. Rennen mit vier Gegnern in beiden Querformaten prüfen. Ampel, Tor, Randpfeile und Steuerung haben Vorrang. Nach Neustart die Rekorde ohne erneuten Scan öffnen und mit vorherigen Werten vergleichen.
7. Eine Stunde mit Rennen und freier Fahrt unter Instruments beobachten. Framezeiten, thermischen Zustand, Speicherwarnungen und RAM-Verlauf mit 947047f unter gleichen Bedingungen vergleichen. Auch unterschiedliche Geräte und Rampenhöhen testen, da die erreichbaren Flugzeiten und der reale Reifenschlupf noch nicht am iPhone kalibriert wurden.

## Geänderte Dateien

- ios/DriveBotJolt/Sources mit DriveBotJolt.h, DriveBotJolt.mm, RallyChassis.h und RallyStunts.h
- ios/Runner mit ArRacingView, SerializedJoltWorld, RallyRecords, RallyRecordsView, RallyStuntHUD, RallySteeringPanel, RallyDirectionHUD, RallyDiagnostics und RallyDiagnosticUI sowie RallyAssets mit bank.wav, best.wav, chain.wav und trick.wav
- ios/Runner.xcodeproj/project.pbxproj, ios/RunnerTests/RunnerTests.swift und ios/scripts/run_portable_physics.sh
- lib/features/ar_racing/application/rally_diagnostics.dart und lib/features/auth/presentation/auth_gate.dart
- test/features/auth/auth_presentation_test.dart und test/rally_stunts.cpp
- docs/gameplay-physics-v3.md und docs/stunts-and-records.md
