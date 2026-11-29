# Room Rallye · Native Game Core

## Ausgangspunkt und Messverfahren

Rückfallstand ist 6dec41d. Die historische iPhone-Messung bei 7f119ea ergab 638 RealityKit-Entities, 28 Jolt-Bodies, 48 Collider-Publikationen im letzten Messintervall und 366 MiB residenten Speicher. Aktuelle Builds messen phys_footprint. Ein einzelner Messpunkt liefert weder ein Speicherlimit noch die Dauer einzelner Frames.

| Ausführung und Besitz | Arbeit im Ausgangsstand |
|---|---|
| Flutter UI-Isolate | Auth, Garage, Auswahl, Plattformansicht und Navigation. Der Rennkanal meldet WASTED. Ein Diagnosetimer sendet alle zwei Sekunden einen Puls. Weitere Abonnements in Standort, Auth und allgemeinem HUD gehören zur App-Oberfläche. |
| ARKit auf Main | Kamera, Tracking, Plane-/Mesh-Delegates. Die Spielansicht besitzt eine Session und pausiert sie beim Abbau. Es gibt zusätzlich eine AR-Vorschau und die separate Garage mit einer RealityKit-Update-Subscription. |
| CADisplayLink auf Main | Schwaches Ziel. Die Spielansicht koordiniert Bewegung, NPCs, Interaktion, Sichtbarkeit und HUD. CoreMotion liefert Neigungswerte unabhängig. Die Tracking-Gnadenfrist, WASTED-Anzeige, Warnungsaggregation und visuelle Effekte verwenden einmalige verzögerte Aktionen. |
| Jolt-Queue und native Worker | SerializedJoltWorld serialisiert Eingaben und Ausgaben. DBJoltWorld besitzt Allocator, Jobs, Bodies, Constraints und Step-Listener. Vier Gegner und der Spieler teilen eine dreidimensionale Welt. SI-Einheiten, Y nach oben, Fahrzeuglängsachse Z. |
| Mesh- und Rennplanung | Kopieren validierter AR-Buffer auf Main, Dekodierung auf Utility-Queue, Veröffentlichung an Jolt. Rennstrecken und Distanzranking benutzen eine serielle Planungsqueue und Generationstoken. |
| Diagnose | Separater Timer und serielle Dateiqueue, begrenztes Sessionjournal, MetricKit und lokaler Crashreporter. Prozessweite Lifecycle-Observer werden im AppDelegate entfernt. Szenen- und UIKit-Objekte werden auf Main mutiert. |

Das Repository umfasst darüber hinaus Android-Einbettung, Flutter-Domänen und Mock-Repositories, Backend-Migrationen, Werkzeuge und Build-Pipeline. Keines dieser Module führt einen zweiten Rennsolver aus. RealityKits Scene-Understanding-Collider sind für Sweeps von Fußgänger, Verkehr und Bauplatzprüfung in Benutzung. Das Abschalten der Query-Geometrie würde diese Funktionen beschädigen. Fahrzeugkräfte, Drift, Radkontakt und Aufrichtung liegen bei Jolt. Fehlender Radkontakt allein ist zulässig.

Konkrete Kostenstellen im Quellstand sind die Aktualisierung des Richtungs-HUD und der KI auf jedem Display-Tick, neuer Rauch-Meshaufbau pro Partikel, wiederholte Dekorationsressourcen und Geometriekopien für abgelehnte bzw. nicht referenzierte Vertices. Die AR-Mesh-Queue hat zwei belegbare Plätze, unter Druck einen. Das ist getrennt vom historischen Publikationszähler. Die serielle Jolt-Queue allein begrenzt die Zahl eingereihter Eingabebefehle nicht.

Der persistent exportierbare Messpunkt erfasst mittleres/maximales Displayintervall, Prozess-CPU relativ zu einem Kern, FPS, Meshaufträge, Footprint und die vorhandenen Entity-/Body-Kategorien. Das Signpost „Room Rallye frame“ misst die Arbeit des Main-Callbacks. RealityKit verwaltet seine Metal-Command-Buffer. GPU-Zeit und Draw Calls werden beim Gerätelauf mit Metal System Trace bzw. GPU Frame Capture gemessen. MetricKit liefert zusätzlich die verfügbaren aggregierten GPU-Metriken. Geräteabnahme und Budgetkalibrierung stehen aus.
