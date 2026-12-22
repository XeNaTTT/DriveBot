# Gameplay Physics V3

Baseline bcf3355, clean worktree, Native Game Core V2. No Room-Rally-Physik.patch found. The reported vector comparison was already corrected component by component. Keep the extents explicitly typed. Swift parsing on Windows does not verify Apple SDK types.

Jolt runs serial fixed 60 Hz with up to four substeps. Race opponents already use dynamic constraints. Street traffic used MoveKinematic and independently wrote RealityKit poses. The contact listener sampled centre velocities only for the player. Floor-classified triangles were skipped and all horizontal planes could become solid rectangles. At 100% damage the frame returned before walking and the app disabled interaction. None of these observations proves the cause of the historical CoreRE or mesh crashes. Retain owned mesh snapshots, MainActor publication and the persistent diagnostic ring.

## Umsetzung und Befunde

- Kollisionen. Die Physikqueue verwaltet bis zu vier dynamische Verkehrsfahrzeuge neben Spieler und vier reservierten Rennplätzen. Aktivierung um Spieler und Teilnehmer bei 55 cm, Freigabe ab 67 cm, unter Druck 35/47 cm. Die Kapazitätsgrenze kann näher gelegene Fahrzeuge priorisieren. Die Übergabe enthält UUID, Pose und beide Geschwindigkeiten. Der Schaden gehört zum StreetCar. Außerhalb des Radius klingt der letzte Impuls vereinfacht aus. Die nächste Auswahl bleibt bei belegter Physikqueue als ein einzelner Auftrag vorgemerkt. Zu Fuß werden die dynamischen Verkehrsplätze freigegeben.
- Jolt löst Stöße selbst. Die Normalkomponente der relativen Geschwindigkeit am Kontaktpunkt liefert die Trefferstärke. Oberhalb 0,24 m/s pausiert der NPC-Antrieb für rund eine halbe Sekunde. Im synthetischen Gegenverkehr konnten sich kleine Karosserien mit einem Kollisionsschritt durchdringen. Zwei interne Kollisionsschritte pro 60-Hz-Tick bestanden die getesteten Anfahrten. Die Obergrenze von vier nachgeholten Ticks bleibt bestehen.
- Schaden. Neue Kontakte über 0,045 m/s zählen höchstens einmal pro 250 ms und Fahrzeug. Der stärkste Treffer je Ausgabe bestimmt die Zone. Stufen ab 20/40/70/90/100 Prozent. Die Front nutzt vorbereitete Modelle, weitere Zonen nutzen lokale Markierungen und Verformungen an der Hülle. Achsen bleiben getrennt. Leistung ab 40 Prozent reduziert, bei 100 Prozent gesperrt. Aussteigen, Wechsel und Reset bleiben erreichbar. Persistenz gilt für die Lebensdauer des Fahrzeugs in der Sitzung. Vollständig entfernte Fahrzeuge haben keinen dauerhaften Speicherstand.
- Fahrwerk. Meter, Sekunden, Kilogramm, +Y oben und +Z vorwärts. Die sieben Profile in RallyChassis.h bestimmen unter anderem Masse, Schwerpunkt, Federung und Antrieb. Der interne Name sport gehört zum Family Cruiser. Die niedrige Ersatzbox kippte am Rampenauslauf nach vorn. Fünffache Nickträgheit korrigiert dies im Test. Wanken und Gieren bleiben frei. Die Übersetzung berücksichtigt den Miniatur-Radradius, NOS schaltet auf das abgestimmte Ausgangsdrehmoment zurück. Die Geschwindigkeitsregelung reduziert Gas und begrenzt keine Stoßgeschwindigkeit.
- Die Reifen berücksichtigen Schlupf, geschätzte Kurvenlast und Federimpuls. Die Aufrichthilfe verlangt eine Kipplage, geringe Geschwindigkeit und bestätigten statischen Kontakt. Wechselndes Lenken erzeugt einen kurzen zusätzlichen Drehmomentimpuls. Die Flugzustände trennen kurze Lücken, Sprung, Fall, Landung und Kipplage. Erst mehr als 180 Ticks ohne Stütze, über 20 m Fallhöhe und weniger als -10 m/s vertikal lösen den Verlustpfad aus. Vier Räder können null Kontakte haben.
- Terrain. Kopierte Dreiecke behalten klassifizierte Böden und Steigungen. Mit Rekonstruktion dient der triangulierte Grundriss der Basisfläche als zusätzliche Stütze. Millimeterraster und Indizes gehen in den Änderungsvergleich ein. Ohne Rekonstruktion bleiben einfache Bodenplatten. LiDAR-Lücken, überlappende Ebenen an Absätzen und dünne oder glänzende Möbel bleiben Risiken. Es werden keine nicht erkannten Hindernisse erfunden.
- Rückmeldung. Kontaktabhängige Töne, Haptik und kurze Funken am Metallkontakt. Spieler und nahe NPCs teilen sich acht Rauchpartikel. Bei Druck pausieren neue Rauchpartikel. Die AR-Kamera bleibt unverändert. Kein neues HUD. Die zweite Kollisionsauflösung, zusätzliche Radtransformationen und dynamische Nachbarn kosten Rechenzeit. Physik läuft seriell, Fahrentscheidungen mit 15 Hz und HUD mit 10 Hz.

## Tests auf dem Windows-Host

Flutter test --no-pub bestand mit 230 Tests. Flutter analyze meldete 30 Hinweise. Beide Ruby-Suiten bestanden zusammen mit 29 Tests, 270 Assertions, ohne Fehler oder übersprungene Tests. Die Verträge prüfen jetzt den bereits bestehenden Kauf inklusive Kontostand und die ausgelagerte Chassis-Erzeugung. 33 Swift-Dateien wurden mit Tree-sitter syntaktisch geprüft. Das ist keine Prüfung der SDK-Typen. Bash-Syntax des portablen Startskripts geprüft.

Portable Strecke mit Jolt e77f175595e64cb44218cc9d9d56fc365ad0e36a, RallyPhysicsSystem.cpp und echtem Chassis-Konstruktor. Windows, Zig C++, C++17, NDEBUG, keine Optimierungsflags, Single-Thread-Job-System. Separat kompilierte Objekte und Testprogramm ausgeführt. Auf macOS/Linux mit passendem Checkout über JOLT_ROOT und bash ios/scripts/run_portable_physics.sh reproduzierbar.

| Profil | Soll normal m/s | Spitze normal m/s | Spitze NOS m/s |
| --- | ---: | ---: | ---: |
| compact | 0.780 | 0.789 | 1.280 |
| sport | 0.900 | 0.909 | 1.438 |
| offroad | 0.660 | 0.670 | 1.092 |
| convertible | 0.885 | 0.899 | 1.465 |
| sedan | 0.728 | 0.740 | 1.202 |
| pickup | 0.645 | 0.657 | 1.083 |
| motorcycle | 0.975 | 0.990 | 1.611 |

120 Ticks Beschleunigung, danach 45 mit Boost. Spitzen sind keine Dauergeschwindigkeiten. Maximale seitliche Geschwindigkeit im Fahrzeugraum 0,0116 bei 0,06 m/s und 0,2077 bei 0,82 m/s. Neun wach gehaltene Fahrzeuge auf einer ebenen Box, 600 Ticks, zuletzt 5,439 ms pro Tick. Dieser isolierte Mittelwert enthält weder Bridge noch ARKit oder Rendering. Keine Aussage zu Geräte-FPS, iPhone-Speicher oder Verbesserung gegenüber V2.

| Abnahme | Nachweis |
| --- | --- |
| 1–5 | Portable Strecke bestanden. Frontal, außermittig seitlich mit Gierbewegung, Heck, Massenvergleich, Kette. |
| 6–7 | Neuer XCTest testContactPanelsAndRestingDamage für fünf Zonen, Ruhekontakt, Sperrzeit und Totalschaden. Ausführung offen. |
| 8–10 | Zwei Kurvengeschwindigkeiten und physisches Aufrichten auf der Strecke bestanden. Reifen- und Lenkwechseltests bestanden. Feinsteuerung auf Gerät prüfen. |
| 11–16 | Steigung, Rollen, Absprung, Landung, Wand mit 1,35 und 1,65 m/s sowie Durchfahrt bestanden. Eingespeiste Anfahrgeschwindigkeiten und synthetische Körper. Der bestehende Offroad-XCTest prüft zusätzlich die Fehlercodes der Bridge. |
| 17 | Neuer XCTest testTrafficHandoffPreservesIdentityMomentumAndDamage inklusive Druckschwelle. Ausführung offen. |
| 18–20 | Zwölf Neustarts mit wechselndem Spielerprofil, vier mitfahrenden Autos und vollständigem Constraint-Abbau bestanden. Neuer XCTest testDynamicTrafficCollisionThenVehicleReplacement und bestehende Rennen-Tests auf Apple-Plattform ausführen. Die portable Startaufstellung prüft keine Renn-KI. |

## Apple-Abnahme vor Freigabe

1. Auf dem Mac oder in Codemagic Flutter-Abhängigkeiten und Pods mit dem bestehenden Lockfile installieren. CM_BUILD_DIR auf den Projektordner setzen. bash ios/scripts/run_gameplay_tests.sh mit vorhandenem iPhone-17-Simulator iOS 27.2 ausführen. Je ein separater Lauf mit RALLY_SANITIZER=address und RALLY_SANITIZER=thread. Main Thread Checker separat in Xcode. Swift-/Objective-C++-Interop, Audioressourcen und Release-Archiv samt zugehörigen dSYMs prüfen. Kein automatischer Upload.
2. Auf einem LiDAR-iPhone eine freie Bodenfläche, zwei breite Stuhlbeine, eine Wand und ein flach aufliegendes schräges Brett aus mehreren Blickwinkeln scannen. Zehn Minuten frei fahren. Gleiche Kurve langsam und unter Gas wiederholen, gegenlenken, Gas lösen, bremsen und vollständigen Stillstand prüfen. Rampe langsam, schnell, mit NOS und mit Flügeln fahren. Anstieg, freier Fall, Federung und Schaden bei harter Landung vergleichen. Ohne Gas bergab rollen lassen.
3. Verkehr frontal, seitlich und am Heck treffen. Kontakt halten und prüfen, dass der Schaden stehen bleibt. Abstand mehrfach über 70 cm erhöhen und zurückfahren. Identität, Beulen, Licht, Rauch und Räder prüfen. Auf Dach und Seite Lenken mit Gas, Rückwärtsfahrt und Wechselbewegungen versuchen. In der Luft darf keine Aufrichthilfe greifen. Nach Totalschaden aussteigen, Wagen wechseln und separat Reset testen.
4. Drei Rennen mit je vier Gegnern starten und beenden. Gebäude betreten und verlassen, den Raum wechseln, Tracking unterbrechen und App fortsetzen. 60 Minuten mit Instrumenten beobachten. Alle fünf Minuten physische Speichernutzung, Warnungen, Entities, Constraints, Mesh-Rückstau, Thermik und Framezeiten inklusive p95 gegen 16,67 ms protokollieren. Mit identischem Aufbau auf bcf3355 vergleichen. Bei Abbruch Diagnoseexport, Zeitpunkt, Build, dSYM-UUID und letzte Aktion sichern. Historische CoreRE- und ARMesh-Abstürze bleiben ungeklärt.

## Dateien

- ios/DriveBotJolt/Sources mit DriveBotJolt.h, DriveBotJolt.mm, RallyChassis.h und RallyTires.h
- ios/Runner mit ArRacingView, SerializedJoltWorld, RallyDistrict, RallyFloorColliders, RallyMeshSnapshot, RallyTraffic, RallyRace, RallyVehicleVisual, RallyWorld und RallyDestruction sowie RallyAssets mit crunch, landing, skid und tap
- ios/RunnerTests/RunnerTests.swift, ios/scripts/run_portable_physics.sh, test/rally_chassis_v3.cpp, test/rally_tires_test.cpp, test/ar_racing_ios_compatibility_test.rb und test/drivebot_jolt_integration_test.rb

## Phase 2

[Stunts, Combos und Rekorde](stunts-and-records.md) werden direkt im festen Physiktakt ausgewertet.
