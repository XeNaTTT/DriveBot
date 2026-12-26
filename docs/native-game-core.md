# Room Rallye · Native Game Core

## Platzierung und Bodenverlust

Das Spielerfahrzeug startet mit π Radiant in RealityKit und Jolt. Bei einer
Übernahme gilt weiterhin der Winkel des übernommenen Autos. Die Lenkung
startet pro Spielansicht invertiert. Die Empfindlichkeit bleibt gespeichert.

Bei vier Radkontakten speichert die Ansicht die letzte unterstützte Pose und
bis zu zwölf Punkte mit mindestens 4 cm Abstand. Ohne Radkontakt löst eine
Abwärtsbewegung mehr als 7,5 cm unter der tieferen von Start- und letzter
Kontaktfläche die Rettung aus. Zusätzlich bleibt die Prüfung auf Durchdringen
einer Bodenplatte aktiv. Die letzte Pose bleibt während der Prüfung sichtbar.
Jolt muss an der Ersatzposition wieder alle vier Räder am Boden bestätigen.
Nach höchstens drei Suchdurchläufen folgt die manuelle Platzierung. Eine
Sekunde stabile Fahrt gibt das Versuchslimit wieder frei.

Auf dem iPhone beide Querformate, Scan bei hellem Boden, Abfahrt von einer
Rampe, mehrfaches Überfahren der Scangrenze und einen Fahrzeugwechsel prüfen.
Auch die Wiederaufnahme nach einem Trackingverlust am Rand testen.

## Freie Missionsflächen, Fahrhilfen und Effekte

Die Missionsplanung prüft Treffpunkte, Ziele, Pylonen und Tore gegen Gebäude.
Umgekehrt bleiben reservierte Flächen beim Ausbau der Straßen frei. Die
Treffpunkte liegen vor der Fassade, die eigentlichen Türen bleiben unverändert.

Bei anhaltendem Bewegungswunsch und weniger als 9 mm Bewegung sucht das Spiel
nach 1,8 s zu Fuß, 2,6 s am Steuer oder 4,5 s im Verkehr eine nahe Ersatzfläche.
Zeitlücken ab 320 ms unterbrechen die Messung. Die Suche prüft höchstens acht
Kandidaten mit AR-Boden, Freiraum und Wandprüfung. Ohne bestätigte Fläche
wartet sie auf einen weiteren Versuch. Jolt prüft beim Spieler zusätzlich den
Radkontakt. Auf dem iPhone Stillstand ohne Eingabe, enge Ecken, Trackingpause,
Rennstart und das Weiterfahren nach einem Versetzen prüfen.

DRIFT steuert den Handbremseingang von Jolt. Nur belastete Hinterräder mit
Seitenschlupf zeichnen Spuren. Maximal 80 Spursegmente und 56 Rauchsegmente
werden wiederverwendet. Rauch verblasst innerhalb von drei Sekunden pro Segment.
Auf dem Gerät mehrere Schüsse und Drifts hintereinander sowie Abbruch der
Berührung beim Öffnen der Einstellungen prüfen.

Codemagic prüft den Metal-Compiler, lädt bei Bedarf die Xcode-Komponente
MetalToolchain und kompiliert RallyShowroom.metal vor dem Archivieren zur Probe.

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

Der persistent exportierbare Messpunkt erfasst mittleres/maximales Displayintervall, Prozess-CPU relativ zu einem Kern, FPS, Meshaufträge, Footprint und die vorhandenen Entity-/Body-Kategorien. Das Signpost „Room Rallye frame“ misst die Arbeit des Main-Callbacks. Weitere Intervalle markieren „Explore district“, „Traffic and scenery“, „Race tick“, „Decode room mesh“ und „Jolt step and encode“. RealityKit verwaltet seine Metal-Command-Buffer. GPU-Zeit und Draw Calls werden beim Gerätelauf mit Metal System Trace bzw. GPU Frame Capture gemessen. MetricKit liefert zusätzlich die verfügbaren aggregierten GPU-Metriken. Geräteabnahme und Budgetkalibrierung stehen aus.

## Zuständigkeiten nach der Migration

| Teil | Besitzer und Übergabe |
|---|---|
| Spielsession | `RallyGameWorld` hält Phase, Spielermodus, Inventar und Schaden. Die Plattformansicht besitzt genau einen solchen Zustand und verbindet Eingaben, AR-Lifecycle, Gebäudeinteraktion und natives UIKit-HUD. |
| Takt | `rrPlanFrame` entscheidet pro Display-Tick über fällige Arbeiten. Bei 60 Bildern/s erhält die Gegner-KI 15 Entscheidungen/s, das Richtungs- und Tempo-HUD 10 Aktualisierungen/s. Torüberquerungen verwenden weiterhin die Bewegungsstrecke. CoreMotion überschreibt den letzten Steuerwert. Jeder Jolt-Auftrag bekommt eine unveränderliche Kopie. |
| Physik und Darstellung | `SerializedJoltWorld` ist die serielle API für Spielphysik. Jolt integriert höchstens vier Schritte zu 1/60 s. Ein Aufruf mit null Zeit liest den Zustand. `RallyRenderSystem` prüft Chassis, vier Radmatrizen und Modellmaßstab vor der ersten Änderung an der Darstellung. Begegnungen mit Fußgängern und normalen Verkehrsautos verwenden kinematische Körper. |
| Raumkarte | `RallyFloorSlab` und `RallyFloorColliders` stellen horizontale AR-Flächen als feste Platten dar. Die Entfernung wird bis zur gedrehten Fläche gemessen. Die 2,5D-Karte hält befahrbare Höhenzellen. Sperrzellen, Baukörper und Sweeps begrenzen Durchgänge. Für unregelmäßige reale Hindernisse bleiben lokale Dreiecke erhalten. |
| Verkehr und Rennen | `RallyTraffic` besitzt die Flotte, `RallyRace` den Rennfortschritt und die vier Gegner. Lokale Umwege und Bodensuche teilen jeweils ein globales Zeitbudget. Das Routing liest eine Kopie der Raumkarte bei Bedarf. Bühnenaufbau, Rangliste, aktuelle Tore und Fußgänger verwenden die bestehenden Systeme. |
| Stadt und Ressourcen | `RallyDistrict` hält Lage, Nutzung, Eintrittstiefe, ID und Kollisionsboxen jedes Grundstücks unabhängig von der aktiven Darstellung. Silhouette, Detailmodell und Jolt-Collider haben eigene Ladeabstände. Nahe Rennwagen halten Grundstückskollisionen auch außerhalb des Sichtfelds aktiv. |
| Flutter und Diagnose | Auswahl, Einstellungen und Navigation außerhalb der Fahrszene bleiben in Flutter. Die Fahranzeige war bereits nativ. Im aktiven Diagnoselauf sendet Dart alle zwei Sekunden einen Puls. Die native Gegenprobe läuft bei gesunder Verbindung alle 30 Sekunden und bei verspätetem Puls früher. Gesendet werden Zustandswechsel, kompakte Ereignisse und Diagnoseproben. Pulszahl, Probenzahl und letzte bestätigte Roundtrip-Zeit stehen im Sessionjournal. |

Die Messpunkte für Teilsysteme prüfen vor der Aufzeichnung, ob Signposts aktiv sind. Die Anzahl der Mesh-Handles zeigt, wie viele verschiedene Mesh-Ressourcen die gezählten ModelEntities referenzieren. [Apple OSLog](https://developer.apple.com/documentation/os/oslog/signpostsenabled) · [Apple MeshResource](https://developer.apple.com/documentation/realitykit/meshresource)

Die Übergabe an RealityKit rechnet Weltradmatrizen mit der inversen Chassismatrix in lokale Koordinaten um. Nur die Translation wird durch den visuellen Modellmaßstab geteilt. Die Physik arbeitet durchgehend in Metern und Sekunden. Der frühere Fehler 16 entstand nach erfolgreichem Encoding im Höhenvergleich der Swift-Ansicht. Die Angaben 4/0, −1 und 0,0 waren Ersatzwerte des damaligen Exports. Die vorhergehende Stabilitätskorrektur prüft die tatsächliche Querung einer Bodenplatte und behält vier Räder beim Springen bei. Der frühere Zugriff in ARMeshGeometry.vertex(at:) wurde bereits vor der Migration durch geprüfte Kopien ersetzt. Vorschau und Fahrszene verwenden jetzt denselben Snapshot-Typ. Die historischen Speicherwarnungen enthalten keine eindeutigen Notification-IDs. Wie viele Zustellungen das Gerät damals tatsächlich erzeugt hat, lässt sich rückwirkend nicht bestimmen. Der aktuelle prozessweite Observer zählt jede Zustellung und fasst Serien im Journal zusammen.

## Arbeitsbudgets

| System | Durchgesetztes Arbeitslimit |
|---|---|
| AR-Dreiecke | Bis zu 24 nahe Anchor-IDs (unter Speicherdruck 12), je ID die neueste angeforderte Geometrie. `environmentTexturing = .none` vermeidet wachsende HDR-Umgebungs-Cubemaps; `sceneUnderstanding.options` nutzt `[.occlusion, .collision]` (ohne `.receivesLighting`) und wirft `.occlusion` unter Speicherdruck ab. Zwei Slots vom validierten, eigenen Snapshot bis zur Jolt-Bestätigung, unter Druck ein Slot für neue Arbeit. Auswahl alle 0,30 s bzw. 1 s. Je Snapshot höchstens 65.536 Vertices und 131.072 Dreiecke. Maximal 2 MiB pro kopiertem Vertex- bzw. Klassifikationsbereich. |
| Bodenplatten | Regulär bis zu 48 nahe Platten. Ein Batch mit höchstens vier Installationen alle 0,25 s, unter Druck alle 0,5 s. Die nächste Veröffentlichung wartet auf Jolt. Die explizite Fahrzeugplatzierung reiht ihre Stützplatte sofort vor dem Fahrzeug ein. |
| Physik | Ein ausstehender Fahr-Schritt, ein ausstehendes Actor-Update mit maximal 30 Batches/s. Im vollen Rennen fünf Vehicle Constraints. Jolt ist für 4.096 Bodies initialisiert. Diese technische Kapazität dient nicht als mobiles Arbeitsziel. |
| Karte, Stadt und Navigation | Bis zu 16.384 Höhenzellen und 16.384 markierte Sperrzellen, zwölf Viertel. `RallyRoomDensity` begrenzt große Räume mobilfreundlich auf max. 22 lokale / 36 gesamte Grundstücke; `RallyMemoryGuard` drosselt ab 1.200 MiB, reduziert aktiv ab 1.500 MiB (Freigabe erst unter 1.000 MiB) und friert Stadtwachstum nach einer nativen Speicherwarnung sitzungsweit ein. Eine Bodensuche untersucht höchstens 4.096 Queue-Einträge. Für Verkehr höchstens ein neuer Bodenplan pro 350 ms, ein neuer lokaler Umweg pro 100 ms. Grundstückscollider laden innerhalb von 1,9 m und entladen ab 2,6 m Abstand zu allen Interessenpunkten. |
| NPCs und Effekte | Zwölf Verkehrsmodelle zuzüglich des ursprünglichen Spielerfahrzeugs. Vier separate Jolt-Gegner im Rennen. Höchstens acht aktive Rauchpartikel und acht freie Poolplätze. Schwere thermische Belastung oder eine native Speicherwarnung verlängern die reduzierte Qualitätsstufe um 30 Sekunden. |
| Meshes und Materialien | Höchstens 32 wiederverwendbare Schriftmeshes. Asset-Inventar vor der Migration 17 Dateien mit 2.109.867 Bytes, danach 18 Dateien mit 2.116.851 Bytes auf Datenträger. Eine Palmenkrone enthält acht Blätter in einem lokalen USDZ-Mesh. Die zwei Lamellenfassaden verwenden je Grundstück zusammen ein Mesh. Gebäude und Fahrzeugtypen teilen Vorlagen. Der Diagnosebericht zählt eindeutige Mesh-Handles und belegte Materialplätze der ModelEntities im Szenenbaum. |
| Physischer Speicher und GPU | Exportiert werden aktueller und höchster `phys_footprint`, Entities nach Gruppe und Body-Zahlen. Ressourcengrößen auf der GPU, Texturresidenz, Draw Calls und tragfähige MiB-Grenzen pro iPhone erfordern einen Geräte-Trace. Mehrere Instanzen können dieselben Texturen verwenden. |

## 3D-Modelle aus Sculta

Die sechs Baustile Ocean, Downtown, Palm, Motor, Market und Cinema decken 17 Kombinationen aus Viertel und Geschosszahl ab. `RallyDistrict` lädt ein USDZ pro verwendeter Kombination und klont die Vorlage. Die vier Funktionsläden behalten ihre separaten Shop-Assets. Die neuen Häuser bringen ihre Fassaden mit. Beim Entladen kann die Spielansicht die Vorlagen freigeben. Die logischen Grundstücke und ihre Eintrittspunkte bleiben bestehen.

Marina Cabrio, Bay Pickup und Ocean Sedan verwenden dieselben drei USDZ-Dateien im Verkehr und im Rennen. Die Karosserie ist im Modellraum einen Meter lang. `StreetModel.length` skaliert auf 35, 43 bzw. 39 mm. Die vier Rad-Meshes besitzen separate Drehpunkte mit lokaler Y-Achse in der Reihenfolge vorn rechts, vorn links, hinten rechts, hinten links. Der Fahrer bleibt für die Übernahme ein separat schaltbares Objekt. Kann RealityKit eine Vorlage oder deren Radnamen nicht laden, greift die bisherige prozedurale Darstellung.

Die Quelldefinitionen stehen in `ios/scripts/sculta_models.py`. Zum Neubau Sculta CLI 0.4.7 auf den Suchpfad legen und Python mit `usd-core==26.11` und `Pillow==12.2.0` verwenden. Der Aufruf `python ios/scripts/build_sculta_assets.py <Ausgabeordner>` erzeugt Sculta-Pipe, GLB, Vorschaubilder und USDZ. Erst nach der Prüfung aller Modelle werden die USDZ-Dateien nach `ios/Runner/RallyAssets` kopiert. Die App benötigt zur Laufzeit nur die USDZ-Dateien.

Die 20 zusätzlichen Modelle belegen zusammen 2.377.742 Bytes auf Datenträger. Ein Haus enthält ein Mesh mit 1.228 bis 3.148 Dreiecken, ein Fahrzeug fünf Meshes mit insgesamt 3.216 bis 3.588 Dreiecken. Jedes Modell verwendet einen eigenen 128 × 128 Pixel großen Farbatlas. Die lokale Prüfung verglich die transformierten Punkte der USDZ-Dateien mit dem GLB-Export und führte alle 30 verfügbaren OpenUSD-Validatoren aus. Auf dem iPhone sind Materialdarstellung, Radbewegung nach Übernahme, Ladezeiten, Speicherbedarf und Kollisionen beim Wiedereinblenden zu prüfen.

## Verifikation in der Windows-Entwicklungsumgebung

| Prüfung | Ergebnis |
|---|---|
| Flutter | 230 Tests bestanden. `flutter analyze --no-pub` meldete 30 vorhandene Deprecation-Hinweise zum Material-Import, Exitcode 1. |
| Ruby und portable C/C++-Tests | 29 Tests, 256 Assertions bestanden. Die Suite kompiliert und startet unter anderem die Tests für Taktung, Richtungsanzeige und Reifen. Die Taktprüfung fährt eine simulierte Stunde mit 216.000 Display-Ticks einschließlich separater Fälle für Pausen, Zeitrücksprung und ungültige Zeiten. |
| Standalone-Jolt auf Windows | Getrennte Vergleichsausführung mit fünf Fahrzeugen und einer synthetischen Bodenplatte. Baseline 108.000 Schritte in 11,65 s. Erweiterter Lauf mit Offroad und vier Gegnern, 216.000 Schritte in 22,07 s, 200 Erstellungen/Freigaben. Geprüft wurden Jolt-Update-Ergebnis, vier Räder, normierte Rotation, Position und lineare Geschwindigkeit. Zeiten umfassen den Prozessstart. Das Testprogramm verwendet die native Fahrzeugkonstruktion separat von der iOS-Bridge. |
| Diagnosesymbole und Asset | Zwei Python-Tests für das Symbolarchiv bestanden. Die Palmenkrone ließ sich byteidentisch neu erzeugen. Das 6.984-Byte-Archiv hat eine ausgerichtete unkomprimierte USDA-Datei, 144 Punkte, 80 Vierecke und gültige Indizes. OpenUSD 26.11 öffnete das USDZ und bestätigte die Bindung an den UsdPreviewSurface-Shader. Die visuelle Abnahme erfolgt auf dem Gerät. |
| iOS-Tests | Ergänzte RunnerTests prüfen kompakte Mesh-Indizes, Ausdehnung gedrehter Bodenplatten, vollständige Render-Publikation und zehn Entlade-/Ladezyklen mit identischen Collider-Daten und logischen Gebäudeeingängen. Alle 28 Swift-Dateien in Runner und RunnerTests wurden syntaktisch geparst. Die drei portablen C/C++-Tests liefen zusätzlich mit Address Sanitizer. Das Windows-Compilerziel unterstützt Thread Sanitizer nicht. Die vorhandenen Tests für Offroad, fehlenden Radkontakt, Tracking, Speicherwarnungen und parallele Mesh-/Physikarbeit bleiben im Xcode-Testziel. |

## Abnahme auf iPhone und macOS

1. Vom Rückfallstand und vom Migrationsbranch dieselbe Release-Konfiguration bauen. Gerät, SoC, iOS-Version, Build, Raum, Start-Footprint und thermischen Zustand notieren. Die RunnerTests im Simulator ausführen. `RALLY_STRESS=1` im Test-Scheme erweitert die fünf Fahrzeuge auf 40 Zyklen zu 5.400 Schritten. Address Sanitizer und Thread Sanitizer in getrennten instrumentierten Testläufen verwenden.
2. Auf einem iPhone 60 Minuten durchgehend spielen. Mehrere Viertel erkunden, zurückkehren und dieselben Funktionseingänge betreten. Fahrzeug übernehmen, mit NOS und Flügeln fahren, springen, umkippen und aufrichten. Mindestens zehn Rennen mit je vier Gegnern neu starten. App-Wechsel und Tracking-Unterbrechung gezielt markieren.
3. Mit Time Profiler und Signposts Main-/Jolt-Arbeit je Frame auswerten. In Metal System Trace bzw. GPU Frame Capture GPU-Zeit, Draw Calls und Texturen derselben Szene messen. Bei 60 Hz entspricht ein Frame 16,67 ms. p50/p95/p99, Aussetzer und Dauer des thermisch reduzierten Betriebs je Szenario festhalten. Einen zweiten Lauf ohne schwere Instrumentierung vergleichen.
4. Alle zehn Minuten und nach dem Rückkehrpunkt Footprint, Peaks, Entities, Mesh-Handles, aktive Bodies/Constraints, Warteschlangen, NPCs und Bridge-Zähler exportieren. In Allocations Generationen markieren. Nach Rennende müssen die vier zusätzlichen Constraints wieder verschwinden. Der Verlauf am gleichen Standort zeigt, ob Speicher dauerhaft anwächst.
5. Unter Speicherdruck reduzierte Partikel, verzögerte Generierung und weiter funktionierende Kollisionen, Renngegner und Tore beobachten. Nach Neustart den persistenten Bericht und später verfügbare MetricKit-Payloads mit dem richtigen Build korrelieren. Gemessene Gerätegrenzen nach Geräteklasse dokumentieren.

ARKit-Verfolgung, RealityKit-Rendering, Metal-Residenz, iOS-Build und Langzeitstabilität sind hier offen. Für FPS, Energieverbrauch und Speichertrend liegt kein Vorher/Nachher-Gerätemesspaar vor.

## Raketenwerfer und Schaden

Der fünfte erzeugte Sammelladen trägt das Schild ROCKET CLUB und verwendet Shop4. Nach dem Kauf für 300 Dollar hält die Figur den Raketenwerfer (Item4). Zu Fuß wechselt die Pfeiltaste zwischen eingesammelten Waffen. Die Flammentaste feuert in Blickrichtung der Figur. Es gibt keine Munitionsgrenze. Ein Projektil gleichzeitig, mindestens 0,85 s Abstand, Reichweite 2 AR-Meter. Die Flugbahn endet am nächsten Gebäudekasten oder einer erkannten vertikalen AR-Ebene. Freie AR-Dreiecke und NPCs sind keine Raketenziele.

Jolt meldet den stärksten seitlichen Chassiskontakt eines Simulationspakets. Die normale Annäherungsgeschwindigkeit in AR-m/s bestimmt den Schaden (68 Punkte pro m/s, 0,65 s Trefferpause). Unter 70 Health folgt dented, unter 40 Rauch und unter 30 wreck. Ab 0,48 m/s lösen sich Haube und Stoßstange. Ab 0,70 m/s kann der Wagen ein Wohnhaus zerstören. Diese Startwerte brauchen eine Abstimmung auf dem iPhone.

RallyDistrict hält die ursprünglichen Kastenindizes über das Streaming stabil. Nach einem Treffer entfernt es zerstörte Häuser aus Navigation und Jolt-Kollision bis zum Sitzungsreset. Die fünf Sammelläden bleiben zugänglich. RallyDestruction verwaltet maximal 48 kosmetische RealityKit-Körper und drei Explosionswolken. Eine gemeinsame Hilfsfläche auf Platzierungshöhe fängt Trümmer auf. Sie bildet keine Treppen oder weiteren Stockwerke ab. Nach sechs Sekunden beginnt das Ausblenden über 0,6 s. Bei Überlastung können ältere Teile früher verschwinden.

Shop0 bis Shop4 sind eigene Sculta-Modelle in AR-Metern. DistantFacade dient als Fernmodell und Ersatz bei Ladefehlern. Für diese sechs Modelle genügt python ios/scripts/build_damage_assets.py <Ausgabeordner> --shops-only.

Nach der Basisgenerierung mit build_sculta_assets.py immer auch python ios/scripts/build_damage_assets.py <Ausgabeordner> ausführen. Sculta erzeugt Grundmodelle und Schnittkörper. Der Python-Export verformt die Karosserien und gruppiert dieselben Hausdreiecke in ein intaktes Mesh oder zwölf benannte Shard-Objekte. Im App-Bundle behalten intakte Häuser ihren bisherigen Namen ohne Suffix. Die Räder bleiben separate bewegliche Teile im Spiel.

Auf dem iPhone alle fünf Läden besuchen, Waffen wechseln, nach Fahrzeugübernahme erneut schießen und die Treffer an gedrehten Häusern prüfen. Bei schnellen Kollisionen Haptik, Rauch, Trümmer, Bodenhöhe und den 0,2-s-Bildimpuls kontrollieren. Nach 6,6 s sowie nach Speicherwarnung und Neustart die Zahl der Effektkörper prüfen. Ladezeit der USDZ-Dateien beim ersten Einschlag in Instruments messen.


## Geld und Startausrüstung

Für neue Grundstücke zählt die zusammenhängende Fläche im Umkreis von zehn Rasterzellen. Missionen berücksichtigen bis zu acht Zellen pro Richtung und ziehen belegte Stellen ab. Unter 12 freien Zellen erscheinen keine Angebote, ab 12 eines, ab 140 zwei und ab 240 bis zu drei. Bereits erkundete Gebäude bleiben erhalten. Die Suche nach dem Gewehr prüft höchstens alle 0,65 Sekunden den verbundenen Scanrand innerhalb von 15 Zellen.

Jede neue Spielwelt startet nur mit dem Messer (interner Waffenplatz `.sword`). Das virtuelle Gewehr (`.blaster`) liegt kostenlos, aber deutlich leuchtend mit Lichtsäule und Bodenringen am äußeren Rand der stabil gescannten Bodenfläche bereit und kann dort eingesammelt werden. Der Waffenwechsel ist zu Fuß verfügbar, sobald mindestens zwei Waffen gesammelt wurden. Die Spielfigur hebt sich zu Fuß durch einen leuchtenden Bodenring, einen schwebenden Diamantmarker und beim Fallback durch kontrastreiche Rennkleidung optisch von NPCs ab.

Gebäude-, Verkehrs-, Fußgänger- und Missionsbudgets skalieren mit `RallyRoomDensity` anhand der stabil bestätigten Bodenfläche: Kompakte und kleine Räume erhalten weniger Objekte und maximal ein Missionsangebot (und bevorzugen randnahe Grundstücke, damit die Fahrfläche frei bleibt), mittlere Räume bis zu zwei und große Räume bis zu drei Missionsangebote.

Zwei Messertreffer oder drei Gewehrtreffer zerstören ein Verkehrsauto. Raketen wirken im Umkreis von 4,7 AR-Zentimetern. Das Spielerauto, übernommene leere Wagen und Renngegner bleiben geschützt. Drei grüne Scheine pro Auto sind zu Fuß je 50 Dollar wert. Bis zu 48 Scheine bleiben liegen. Ersatzverkehr erscheint frühestens nach zwölf Sekunden auf freiem Boden. NOS kostet 50, Flügel 150 und der Raketenwerfer 300. Der Kauf wird erst bei abgeschlossenem Besuch abgerechnet. Ein Weltreset löscht Geld und Käufe.

Auf dem Gerät den NOS-Laden aus mehreren Winkeln prüfen, nach dem Verlassen in alle Richtungen laufen und beim Drehen der Kamera das Dach beobachten. Spielerfahrzeug und Einblendungen berücksichtigen die iOS-Einstellung Bewegung reduzieren. Vor iOS 18 blenden nur die unterstützten PBR-Materialien ein.

## Gaspedal und Rennprämie

Mit NOS-Vorrat gibt die linke Pedalhälfte Gas mit Schub, die rechte normales Gas. Verschieben wechselt die Funktion. Bremsen unterbricht NOS, Loslassen beendet den Schub. Bei leerem Vorrat gibt die ganze Fläche normales Gas.

Platz eins bringt einmal pro Rennstart 250 Dollar in die aktuelle Spielwelt. Die Startaufstellung erhält bei einer Wiederholung eine neue ID. Die vier Gegner zielen auf Geraden auf 0,02 m/s mehr Geschwindigkeit. Bei kleinem Lenkwinkelfehler, wenig Schlupf und freier Strecke beschleunigen sie stärker. Kurvenlimits und Sicherheitsabstände bleiben erhalten. Die Abstimmung erfordert Vergleichsfahrten auf dem Gerät.

## Bremsen und Rückwärtsfahrt

Die Spielerbremse baut ihren Druck in den festen Jolt-Schritten über 0,22 s auf. Das maximale Drehmoment je Rad richtet sich nach Masse und Radradius. Die Handbremse bleibt beim normalen Bremsen frei. Die Renngegner behalten ihre bisherigen Bremswerte.

Unter 0,01 m/s beim Bremsen oder 0,004 m/s beim Ausrollen hält Jolt das Fahrzeug horizontal an. Dafür müssen mindestens drei Räder Kontakt haben, die Karosserie aufrecht stehen und die vertikale Geschwindigkeit gering sein. Der Haltezustand bleibt nach Loslassen bestehen. Er endet bei Antrieb, verlorenem Halt oder einem hinreichend großen horizontalen Stoß. Die Anzeige REVERSE folgt dem Haltezustand. Eine laufende Bremsbetätigung wechselt nie selbstständig die Fahrtrichtung. Erst ein neuer Druck fährt rückwärts.

Auf dem iPhone Bremswege mit und ohne NOS, Stillstand auf leicht geneigtem Boden, Übergang zu Reverse und erneutes Anfahren für alle Fahrzeugprofile prüfen.

Die vier Gegner stehen beim Start und Neustart paarweise 1,8 und 8,8 cm hinter der Spielermarkierung. Die mittlere Anfahrt bleibt frei. Während der Aufstellung und des Countdowns berücksichtigt der Verkehr die Ausfahrt als Hindernis. Die Planung prüft pro Abschnitt zuerst 72 cm in allen erlaubten Richtungen, danach 56, 40 und 32 cm. Auch zu früheren Toren und zum Start bleiben mindestens 30 cm Abstand. Auf sehr kleinen Bodenflächen kann dafür mehr Scanfläche nötig sein.

## Platzierung und Spieleranzeige

Der Scanring prüft alle 120 ms die Bildschirmmitte und acht Randpunkte auf derselben horizontalen ARKit-Fläche. Zum Platzieren braucht es normales Tracking, eine freie Mitte, eine Ausdehnung über 30 cm entlang beider Achsen und mindestens sechs passende Randpunkte. Drei aufeinanderfolgende Messungen müssen innerhalb von je 4,5 cm bleiben. Ein Pfeil markiert eine fehlende Richtung. Beim Tippen prüft die App den Treffer erneut. Das ist eine lokale Platzierungsprüfung, keine Aussage über die Vollständigkeit des gesamten Raums.

Die Kameraansicht enthält keine Mesh-, Steuerungs- oder Diagnoseeinblendungen. Support in den Einstellungen öffnet die bestehenden Diagnosefunktionen. Der Tacho zeigt die tatsächliche Geschwindigkeit des Miniaturfahrzeugs in km/h (m/s mal 3,6). Intern bleibt die Physik in SI-Einheiten.

Zu Fuß SPRINT bei Bewegung halten. Der Faktor beträgt 1,85. Fünf Sekunden Sprint leeren den Balken. Im Gehen oder Stehen lädt er in acht Sekunden vollständig auf. Nach Erschöpfung ist ab 30 Prozent ein neuer Druck möglich. Auf dem iPhone die Scanrichtung, Flächenwechsel, Unterbrechungen, den Platzierungstipp und gleichzeitiges Lenken und Sprinten prüfen.
