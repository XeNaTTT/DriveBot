# Phase 5 – Dynamic Missions and Open World Events

## Architektur

Das Missionssystem ist vollständig modular aufgebaut und integriert sich ereignisbasiert in die bestehende Native-Game-Core-Architektur (60 Hz Jolt, 15 Hz KI-/Missionsentscheidungen, 10 Hz HUD-Takt, keine zweite Game Loop, keine zweite AR-Session).

| Komponente | Datei | Aufgabe |
|---|---|---|
| C11-Mathematik & Regeln | `ios/Runner/RallyMissionMath.h` | Zustandsübergänge, Zeitlimits, Anti-Cheat, Auftraggeber-Stufen, 64-Einträge-Ledger, Event-Sperre |
| Konfiguration | `ios/Runner/RallyMissionConfiguration.swift` | Zentrale Balancing-, Belohnungs- und Suchbudget-Parameter |
| Datenmodell & Katalog | `ios/Runner/RallyMissionDefinition.swift` | 10 Missionstypen, 3 Schwierigkeiten, Varianten, erweiterbarer Katalog |
| Zieltypen | `ios/Runner/RallyMissionObjective.swift` | 21 kombinierbare Zieltypen & optionale Bonusziele |
| Laufzeitzustand | `ios/Runner/RallyMissionState.swift` | Lebenszyklus, Taxi-Bewertung, Telemetrie-Snapshot |
| Platzierung | `ios/Runner/RallyMissionPlacement.swift` | Geometrie-Analyse (256-Zellen-Budget), Erreichbarkeit, Rampen, Präzisions-Layout |
| Auftraggeber | `ios/Runner/RallyMissionGiver.swift` | Rico (Orange), Valentina (Pink), Frankie (Gold), Maya (Türkis) |
| Fortschritt | `ios/Runner/RallyMissionProgress.swift` | Persistenz unter `room_rallye.missions.progress.v1` |
| Generator | `ios/Runner/RallyMissionGenerator.swift` | Raumgeometrie-angepasste Angebotsauswahl |
| Steuerung | `ios/Runner/RallyMissionDirector.swift` | Zustandsmaschine, Anti-Cheat, AR-Relokalisierung |
| Spontane Ereignisse | `ios/Runner/RallyWorldEventDirector.swift` | 6 freiwillige Open-World-Events (90–180 s Takt) |
| Belohnungen | `ios/Runner/RallyMissionRewards.swift` | Einmalauszahlung + Flutter-MethodChannel-Payload |
| 3D-Visuals | `ios/Runner/RallyMissionVisuals.swift` | Gepoolte iOS-15-sichere Marker, Pakete, Koffer, Schatz, Kegel (max. 8) |
| HUD | `ios/Runner/RallyMissionHUD.swift` | Missions-HUD, Angebotskarte, Ergebnis-/Retry-Overlay, Event-Toast |

## Zustandsmaschine

`AVAILABLE → OFFERED → ACCEPTED → ACTIVE ↔ PAUSED → COMPLETED / FAILED / CANCELLED`

- Maximal **1 aktive Hauptmission** gleichzeitig.
- Maximal **3 Missionsangebote** in der Spielwelt.
- Niemals automatischer Start durch Vorbeifahren – erst bewusste Bestätigung über `AUFTRAG ANSEHEN` → `ANNEHMEN`.
- Bei Trackingverlust, Hintergrundwechsel, Einstellungsmenü oder Angebotsansicht friert die monotone Missionsuhr ein.

## Auftraggeber & Stufen

- **Rico (Orange, R):** Pannenhilfe, Fahrzeugbeschaffung.
- **Valentina (Pink, V):** Rennen, Zeitfahren, Sprint, Checkpoint-Challenge, Stunts, Präzisionsfahren.
- **Frankie (Gold, F):** Geldtransport, Fluchtwagen, riskante Fahrzeugbeschaffung.
- **Maya (Türkis, M):** Expresslieferung, Taxifahrt, Schatzsuche.
- Stufen: L1 (0), L2 (3), L3 (8), L4 (15), L5 (25) abgeschlossene Missionen.

## Implementierte Missionstypen

1. Expresslieferung (750 $ + 250 $ Zeitbonus)
2. Taxifahrt (500 $ + bis 300 $ Trinkgeld)
3. Fahrzeugbeschaffung (1.500–3.000 $, Schadensabzug, geschützte Missionsfahrzeug-ID)
4. Geldtransport (2.500 $ + 500 $ schadensfrei, 2-s-Gebäudebesuch + Verfolgung)
5. Fluchtwagen (2.000 $, 2–3 Sterne über bestehendes Polizeisystem)
6. Rennen, Zeitfahren, Sprint & Checkpoint-Challenge (750–2.500 $, ohne doppelte Rennprämie)
7. Stunt-Challenge (500–2.000 $, alle 7 Varianten, dynamische Rampen-Erkennung)
8. Schatzsuche (1.250 $ oder kosmetische Felge, Signalton/Leuchten)
9. Pannenhilfe (600 $, Reparatur-Timer ~2,2 s)
10. Präzisionsfahren (900 $ + 400 $ fehlerfrei, Slalom/Einparken/Tore/Zielbremsung)

## Performance- & Stabilitätsgarantien

- Keine zweite `CADisplayLink`-Schleife und keine zweite `ARSession`.
- Keine neuen Textmeshes pro Frame (nur 4 gecachte Initialen `R`, `V`, `F`, `M`).
- Maximal 8 gepoolte Präzisionskegel ohne zusätzliche Jolt-Bodies.
- Begrenzter Zell-Suchradius (max. 256 Zellen), begrenzter Prämienpuffer (64 C11 / 256 persistiert).
- Vollständige Berücksichtigung von `isReduceMotionEnabled` und Speicherdruck (`reduceResources()`).

## Prüfung auf macOS / Codemagic / iPhone

1. `bash ios/scripts/run_portable_physics.sh` (führt `rally_missions.c` mit aus).
2. `bash ios/scripts/run_gameplay_tests.sh` (führt `RallyMissionTests.swift` mit allen 25 Tests aus).
3. `flutter analyze --no-fatal-infos --no-pub` und `flutter test --no-pub`.
4. iPhone-Checkliste:
   - Zwei Räume unterschiedlich scannen → abweichende Angebote prüfen.
   - Angebot ignorieren (kein Autostart), danach bewusst annehmen.
   - Expresslieferung, Taxifahrt, Schatzsuche, Pannenhilfe, Präzisionsfahren und Renn-Challenge durchspielen.
   - Tracking kurz verdecken → Countdown pausiert sauber.
   - Buch+Pappe-Rampe scannen → Hinweis verschwindet und Sprung-Challenge wird angeboten.
   - 90–180 s frei fahren → spontanes Ereignis erscheint einmalig und ist optional.

## Godot-Modus – Sunset Rallye

Über **Missionen** startet die sechsteilige Kampagne. Nach Auftrag 1, 3 und 5 wird jeweils eine Herausforderung freigeschaltet. Die Schaltfläche für den Schwierigkeitsgrad wechselt zwischen Leicht, Normal und Schwer. Der erste Abschluss aller sechs Aufträge ergibt zusammen 11.000 Punkte. Wiederholungen verbessern Sterne und Rekorde. Nach dem Finale trägt der Camper goldene Akzente.

### Karten und Steuerung

- Liegt ein AR-Scan vor, bietet das Menü die Küstenstadt und die digitale Scan-Karte an. Während eines Story-Auftrags speichert **Speichern und Karte wechseln** den Abschnitt. Auf der neuen Karte den markierten Auftrag wählen und **Fortsetzen** drücken.
- Der Scan verwendet nur vom Ursprung aus über Kanten erreichbare Zellen. Die Wegweisung folgt einem kürzesten Pfad durch diese Zellen. Bei nur einer Zelle zwischen den Markern vorwärts und rückwärts fahren. Zum Anhalten BREMSE gedrückt halten. Sobald REVERSE erscheint, loslassen und erneut drücken.
- Für Drift und Beschleunigung wird auf der Scan-Karte ein freier Bereich von 5 × 9 Zellen um den Ursprung vorausgesetzt. Auf engeren Karten treten Präzisionstore an deren Stelle. Die Rampe bleibt der Küstenstadt vorbehalten. Während eines Auftrags ist die automatische Rückkehr durchs Portal ausgesetzt. Die native AR-Taste bleibt verfügbar.
- Im Stand **Aussteigen** oder E drücken. Der Stick links unten und WASD bewegen die Figur relativ zur Kamera. Nahe am Fahrzeug mit **Einsteigen** oder E zurückkehren. Fahrmissionen pausieren zu Fuß. RESET bringt Figur und Fahrzeug zum Start.
- Auftragskarten, Funk und Ergebnis halten Fahrzeug und Missionszeit an. Ein Reset setzt den Wagen zurück. Abbrechen verwirft den laufenden Abschnitt.

### Technik und Tests

Der Katalog in `godot/data/missions.json` enthält pro Schritt Zieltyp, Anweisung und Ortskennung. Die Reihenfolge der Aufträge bestimmt die gespeicherten IDs und die native Prämientabelle. Bestehende Einträge daher beim Erweitern an ihrem Platz lassen. MissionManager wertet die Fahrzeugdaten im vorhandenen Physiktakt aus. MissionPlacement erzeugt die Strecken. MissionHUD und MissionVisuals übernehmen Eingabe und Darstellung.

MissionProgress speichert einen aktiven Story-Auftrag, Sterne und Bestwerte in `user://campaign-v1.json`. In der iOS-Webansicht liefert `window.rallyCampaign` den Stand aus UserDefaults. Der Kanal `rally` empfängt `campaign:` mit JSON. RallyDigitalView prüft Reihenfolge und Sterne und schreibt die Erstprämie über RallyRecords gut. Turbo-Punkte laufen separat. Vor einem Kartenwechsel bleibt der prozentuale Zeitverbrauch erhalten.

Für die automatisierten Prüfungen im Projektordner ausführen

```sh
for test in contract drive controls pause portal missions; do
  godot --headless --path godot --fixed-fps 60 --script tests/$test.gd || exit 1
done
```

Auf iOS zusätzlich den Web-Export mit dem bestehenden Build-Skript erstellen. Mit einem Scan starten, einen Abschnitt abschließen, die Karte wechseln und fortsetzen. Nach dem ersten Sieg die Ansicht schließen und erneut öffnen. Sterne, Prämie, Wiederholung ohne weitere Prämie, Touch-Bedienung, Rückkehr nach AR und Bildrate am Gerät kontrollieren.
