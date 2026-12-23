# Godot vs. Classic – 15-Minuten-Performance-Vergleich

## Vergleichbare Metriken

| Metrik | Classic (`RallyDiagnostics` / `RallyLog`) | Godot Exp (`GodotDiagnosticsSampler` / `PerfDiagnostics`) |
|---|---|---|
| **Durchschnittliche FPS** | `fps` (1-s-Intervall) | `fps` (`Engine.get_frames_per_second()`) |
| **Framezeit mean / max** | `frameMeanMs` / `frameMaxMs` | `frame_mean_ms` / `frame_p95_ms` / `frame_max_ms` |
| **Speicher (`phys_footprint`)** | `RallyLog.memoryMB` / `peakMiB` | `physFootprintMiB` / `peakFootprintMiB` + `static_mem_mib` |
| **Speicherentwicklung** | Messpunkte alle 3 min + Rückkehrpunkt | Messpunkte alle 3 min + Export via `RESET` (`godot_exp_perf_report.json`) |
| **CPU-Belastung** | `processCPUPercent` (`rrProcessCPUSeconds()`) | `processCPUSeconds` (`clock()`) + Time Profiler |
| **GPU-Belastung** | Metal System Trace / GPU Frame Capture | Metal System Trace / GPU Frame Capture |
| **Physikkörper** | `Bodies=` / `constraints=` / `floors=` | `physics_bodies` (`StaticBody3D` + Caravan + Walker) |
| **Sichtbare Objekte** | `Entities=` | `visible_objects` |
| **Thermischer Zustand** | `ProcessInfo.thermalState.rawValue` | `thermalState` (0..3) |
| **Tracking-Unterbrechungen** | `Tracking`-Ereignisse im Journal | `tracking_interruptions` (`GodotARKitBridge`) |
| **Initialisierungsdauer** | `[Placement] 01` → `10` | `init_duration_ms` (`PerfDiagnostics` + `GodotDiagnosticsSampler`) |

## 15-Minuten-Testprotokoll (identisches iPhone & Raum)
1. **Vorbedingungen:** Dasselbe iPhone (iOS 15+, empfohlen LiDAR), identische Raumbeleuchtung, Flugmodus oder stabile Hintergrundlast, Starttemperatur abkühlen lassen (`thermal = 0`), Akku ≥ 50 %.
2. **Minute 0–2:** Startzeit bis zum ersten bestätigten Tracking-Frame notieren. Boden flächig scannen, Wohnmobil platzieren.
3. **Minute 2–7:** Kontinuierliches Fahren (Gas, Bremse, Rückwärtsfahrt, Kurven, Kollisionen mit realen Hindernissen, optional Rampe/Sprung).
4. **Minute 7–9:** 5× Aussteigen und Wiedereinsteigen sowie 2× In-Place-Reset (kein `ARSession`-Neustart).
5. **Minute 9–11:** App kurz in den Hintergrund und zurück holen; Tracking kurz verdecken → prüfen, dass kein Safe-Mode-Fehlalarm ausgelöst wird.
6. **Minute 11–15:** Weiterfahren am Ausgangspunkt; abschließenden Messpunkt exportieren und mit Minute 2 vergleichen (Speicher-Delta, p95/max Framezeit, `thermalState`).
7. **Absturz-Wiederherstellung testen:** Bei Bedarf experimentellen App-Prozess vor Tracking-Bestätigung zwangsbeenden → beim nächsten Start muss das Safe-Mode-Panel mit dem deutschen Hinweis und `CLASSIC-MODUS WIEDERHERSTELLEN` erscheinen.
8. **Speicherisolation prüfen:** Nach beiden Läufen Classic öffnen und bestätigen, dass Guthaben, Garage, Missionen, Rekorde und Lenkung unverändert sind.

> Hinweis: Da unter Windows kein macOS/Xcode/iPhone verfügbar ist, liegen noch keine realen Gerätemesswerte vor. Zielwerte für 60 Hz sind Framezeiten ≤ 16,67 ms ohne ansteigenden Speichertrend.
