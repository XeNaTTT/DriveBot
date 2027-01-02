# Room Rallye im Hauptspiel

Vor dem lokalen iOS-Build auf macOS `bash ios/scripts/build_world.sh` ausführen. Codemagic erledigt das im IPA-Workflow. Der erste Lauf lädt Godot 4.6.3 und die Exportvorlagen mit SHA-512-Prüfung. Das generierte Offline-Paket liegt in RallyAssets/Digital. Es wird nicht eingecheckt. Es gibt keine zweite Bundle-ID.

## Ablauf

Der gemeinsame Zähler verwendet den lokalen Gesamtwert der Rekorde. Stunts, Verfolgungen, einmalig abgerechnete Missionen und Drift-Turbos in Godot (+150, höchstens einmal pro zwei Sekunden) speisen ihn. Vollgas bleibt ein Geschwindigkeitsrekord. Die dauerhafte Freischaltung beginnt bei 10.000. Ein gerichteter Ebenendurchgang mit Bodenkontakt öffnet die lokale Godot-Webansicht. ARKit pausiert und kehrt ohne absichtlichen Weltreset zurück. Der cyanfarbene Bogen wird nach sechs digitalen Metern scharf. Bei WebKit-Abbruch oder über ‹ AR ist ein Ausstieg möglich.

RallyRoomAtlas verfolgt zusammenhängende bestätigte 8-cm-Zellen, gesperrte Flächen und Engstellen entlang des Kamerawegs. Eine offene Tür ist eine geometrische Schätzung. Bei fehlender Verbindung geht das Taxi in die zeitfreie Erkundung zurück. Der Pfeil führt zum nächsten Wegstück. Geschlossene Türen, die der Scan noch nicht erfasst hat, können nicht zuverlässig erkannt werden.

Die App speichert je Stadt eine lokale ARWorldMap mit bis zu 8192 Bodenzellen, 256 Durchgängen und 128 vereinfachten Oberflächen. Der erste Speicherpunkt benötigt ein platziertes Fahrzeug, bestätigten Boden und den ARKit-Kartenstatus extending oder mapped. Weitere Speicherpunkte folgen bei geeigneter Qualität alle 25 Sekunden. Bei Speicherdruck pausiert die Sicherung. Ein Abbruch kann die letzten Änderungen kosten. AR-Karten und Godot-Karten liegen in getrennten, vom Backup ausgeschlossenen Ordnern. Kamerabilder werden nur im Speicher für grobe Flächenfarben ausgewertet. ARWorldMap enthält sensible räumliche Merkmale. Keine Standortabfrage.

Beim AR-Start eine Stadt wählen und den ursprünglichen Bereich langsam zeigen. Nur nach normalem Tracking mit dem passenden Kartenanker wird die Stadt geladen. Nach 25 Sekunden ohne Treffer erneut wählen. „Neue Welt erstellen“ vergibt eine eigene ID. Adressen, eingesammelte Ladenbelohnungen und zerstörte Gebäude gehören zur Stadt. Punkte, Garage und Story-Fortschritt bleiben spielerweit. Aktive Fahrten, laufende Missionsziele und NPC-Positionen werden neu berechnet. Frühere Godot-Exporte ohne ARWorldMap bleiben im Menü abrufbar. Beim Durchfahren des Portals wird der aktuelle Nachbau für diese Stadt exportiert. Das Fahrzeug behält im Nachbau seine Spielzeuggröße. Acht Zentimeter in AR entsprechen zwölf Spieleinheiten in Godot.

### Wohnungsnachbau und Ladebild

RallyRoomAtlas wertet beim Durchfahren bis zu 128 nahe ARKit-Flächen aus. Position, Drehung und Maße werden relativ zur Portalzelle in Metern gespeichert. Bei normalem Tracking prüft die App ungefähr alle 0,8 Sekunden, ob eine erkannte Fläche ausreichend groß und frontal im Kamerabild liegt. Sie entzerrt je einen quadratischen Bildausschnitt für den Boden und bis zu 16 weitere Flächen und speichert ihn als JPEG mit 256 × 256 Pixeln in der lokalen Weltdatei. Die App speichert weder vollständige Kamerabilder noch Video. Die Weltdateien haben iOS-Dateischutz und sind vom Backup ausgeschlossen. Bei Stromsparmodus oder Speicherdruck pausiert die Aufnahme. Für eine gute Abdeckung die Mitte der Flächen vor dem Durchfahren des Portals kurz im Bild halten. Verdeckungen oder Spiegelungen können im Ausschnitt sichtbar bleiben. Godot baut aus den Daten Holzböden, Wände, Fenster, Tische, Sitzmöbel und Schränke. Bei fehlender Klassifizierung schätzt die App den Möbeltyp aus der Höhe. Godot kachelt die Fotos auf den vereinfachten Geometrien und schätzt feine Normalen aus Helligkeitsunterschieden. Fehlende Aufnahmen ersetzt das Spiel durch vorbereitete Materialien. Ältere Karten enthalten keine Fotos. Für Fototexturen ist ein neuer Scan nötig. Nicht gescannte oder verdeckte Möbel können fehlen. Die Höhe der Tischplatte ermöglicht das Durchfahren, die Beine sind Hindernisse. Die Routenplanung überspringt blockierte Zellen. Die Story behält ihre tropische Einfahrt. Ältere Karten ohne Flächendaten öffnen weiterhin ihre Straßenwelt.

Beim Laden zeigt RallyDigitalView das Sonnenuntergangsbild der Garage. Der Balken folgt den gelesenen Bytes von WebAssembly und Spielpaket bis 95 %. Erst Godots Meldung `ready` schließt ihn ab. Mit ‹ AR lässt sich der Ladevorgang abbrechen.

### Drift in Godot

Bei Vorwärtsfahrt DRIFT gedrückt halten, im kleinen Sprung einlenken und den Bogen mit der Neigung steuern. Gegenlenken öffnet den Bogen. Lenken nach innen lädt schneller. Das Motorrad fährt eine engere Linie. Die Hinterräder zeigen bei 42, 90 und 150 Ladungseinheiten blaue, orange und violette Funken. Beim Loslassen am Boden startet ein Turbo für 0,7, 1,2 oder 1,8 Sekunden. Bremsen bricht den Drift ab.

## Mitgeliefertes Wohnzimmer

Im iOS-Profilmenü der Garage öffnet „Wohnzimmer“ ohne Anmeldung, AR-Scan oder Mindestpunktzahl eine mitgelieferte Godot-Welt. Der Raum misst 5 × 5 m. Ein Meter entspricht 30 Spieleinheiten, der Camper ist damit ein rund 19 cm langes Modellauto. Der Wagen kann auf dem Parkett um die Sitzgruppe und unter dem Couchtisch hindurchfahren. RESET bringt ihn an den Start, „‹ Menü“ zurück zur Garage. Das Wohnzimmer belegt keinen Speicherplatz in der Liste der eigenen Scans.

## Gespeicherte Godot-Welten

Nach der ersten Godot-Meldung `ready` speichert iOS die betretene Karte lokal in Application Support/RallyWorlds-v1. Gleiche Zellmengen teilen sich einen Eintrag. Die Reihenfolge des Scans bestimmt die Wohnhäuser. Für Läden sucht das Spiel vom Portal aus erreichbare Straßenränder. Die Welten sind wie die Rekorde gerätebezogen und auch für Gäste verfügbar. Im Profilmenü der Garage startet „Godot-Welt 1“ direkt am Portal mit aktuellem Punktestand. Rückportal und „‹ Menü“ führen zur Garage.

## Fahrzeuge, Aufträge und Fortschritt

Im Stand führt „Aussteigen“ in den Fußmodus. Über „Ausrüstung“ wählt man ein eingesammeltes Werkzeug. Nahe einem Fahrzeug wird „Übernehmen“ angeboten. Bei einem Laden erscheint der Artikel mit Preis. Die fünf Läden bieten NOS, Motorrad, Sirene, Flügel und Raketen an. Beim Start über die Garage gilt das Inventar für die aktuelle Fahrt. Beim Portalstart bucht die App Käufe im Inventar der laufenden AR-Sitzung. Geld, Punkte und Auftragsfortschritt bleiben lokal gespeichert.

In der Küstenstadt stehen die fünf Läden an beiden Seiten des Boulevards. Das Schild über dem Eingang zeigt den Preis. Zu Fuß an die grüne Bodenmarkierung gehen und den Artikel antippen. NOS kostet 50 Dollar, das Motorrad 250, Sirene und Flügel je 150 und die Rakete 300. Auf kleinen Scans teilen sich zwei Geschäfte bei Bedarf eine Straßenkante.

Für einen Messerschlag ein fremdes Fahrzeug aus kurzer Distanz ansehen und „Messer“ antippen. Drei Treffer zerstören den Wagen. Ein Geldbündel bleibt am Boden liegen und bringt beim Darüberlaufen oder Darüberfahren einmalig 50 Dollar. Nach 34 Sekunden verfällt es. Das Fahrzeug kann nach 35 Sekunden wieder erscheinen, wenn der Platz frei ist. Eigene Fahrzeuge, Missionsobjekte und Läden werfen kein Geld ab.

„JOBS“ öffnet die zehn Auftragsarten. Das iOS-Spiel übergibt die 30 Vorlagen aus RallyMissionCatalog mit Titel, Stufe, Prämie und Fahndungssternen. Die nächste Auswahl zeigt Varianten und gesperrte Stufen. Rampenaufgaben und Rennen mit vier Gegnern stehen im Wohnzimmer zur Verfügung. Beim Abschluss prüft iOS die Auftrags-ID und die Stufe und zahlt über RallyMissionRewards aus. Freie Fahrt kann nach 90–180 Sekunden eines von sechs zeitlich begrenzten Ereignissen auslösen.

Godot nutzt eigene Fahrphysik, Wegpunkte, Verkehrs- und Verfolgungslogik. Insbesondere findet die Taxifahrt zwischen digitalen Zielpunkten statt. ARKit-Erkundung, die vollständige native Gegnerstrategie, alle Gebäudebesuche und die Jolt-Schadenssimulation sind nicht identisch abgebildet. Der Sprungrekord gilt in der digitalen Sitzung.

## Modellimport und Tests

Die Binärdateien in `godot/data/ar` werden mit `python3 tools/export_ar.py` aus den USDZ-Dateien unter `ios/Runner/RallyAssets` erzeugt. Dafür werden usd-core und numpy benötigt. Die erzeugten Dateien gehören ins Repository. Der iOS-Build verwendet sie offline. Die Positionsdaten und Normalen bleiben erhalten, die Dreiecksreihenfolge und UV-Achse werden an Godot angepasst. Zusammengefallene Texturkoordinaten der Fahrzeugenden werden innerhalb derselben Lackfläche neu projiziert. Räder, Motorrad und Polizeifahrzeuge folgen den prozeduralen Vorlagen aus Swift. Godot baut sie mit eigenen Meshes auf.

Der Build führt zusätzlich `tests/gameplay.gd` aus. Dieser Test prüft Modelle, die zehn Auftragsabläufe mit simulierten Positionen, Abbruch, Zeitlimit, Ausrüstung, Hubschrauber, Fahrzeugwechsel und Trümmer. `tests/salvage.gd` prüft die Trefferphase, Fahrzeugzerstörung, Abholung zu Fuß und im Wagen sowie Ladenstandorte und Käufe. iOS verbucht pro fortlaufender Abholnummer im WebView eine feste Summe. Beim Gerätetest Geld einsammeln, die Karte wechseln, einkaufen und nach der Rückkehr in AR den Kontostand überprüfen.

## Abnahme auf dem iPhone

- Je ein Fahrzeug über Garage und Portal starten, aussteigen, einen Shop nutzen und ein anderes Auto übernehmen. Nach der Rückkehr Geld und Ausrüstung kontrollieren.
- Eine Lieferung abschließen, den App-Start wiederholen und die einmalige Auszahlung und Auftraggeberstufe prüfen. Ein Rennen und einen Auftrag abbrechen und die unveränderte Prämie kontrollieren.

- Bei einer frischen Installation das Wohnzimmer über das Profil öffnen, fahren, zurückkehren und erneut öffnen. Die erste eigene Welt muss weiterhin „Godot-Welt 1“ heißen.
- Vor dem ersten AR-Portaleintritt und nach abgebrochenem Laden darf kein neuer Scan-Eintrag erscheinen. Zwei verschiedene Welten betreten, App neu starten, beide über das Profil ohne AR öffnen und jeweils zur Garage zurückkehren.

- Bei 9999 Punkten kontrollieren, dann eine Wertung sichern. Portal, Ton, Richtung und erneute Freischaltung nach Neustart prüfen. Seitlich vorbeifahren, anschließend mittig hindurchfahren.
- Turbo auslösen, Rückportal durchfahren, Punktestand, AR-Ursprung, Sammelobjekte und Steuerung vergleichen. Zehn Übergänge mit Instruments prüfen.
- Taxi im ersten Raum starten, offene Tür langsam scannen, Tracking unterbrechen und wiederherstellen, Ziel anfahren und halten. Mit geschlossener Tür wiederholen. Nach Erfolg Weiter antippen. Fehlerfall mit erneutem Versuch prüfen.
- Zwei Handbremsdrifts innerhalb von drei Sekunden stabilisieren und Funken an beiden Hinterrädern sowie ×1,5 prüfen. Vollgas allein darf keine Combo starten. Bei reduzierter Bewegung bleiben die Funken aus.
- Kamera bei gleichbleibendem Abstand heben. Die Höhe darf die Fassadenstufe nicht ändern. Speicherverbrauch mit vielen Fahrzeugen und Bruchstücken messen.

## THE OTHER SIDE · Kapitel 1 – Das unbekannte Signal

Auf iOS beginnt die Story in der freien AR-Fahrt. Nach der Platzierung erscheint auf erreichbarem Boden eine pinke Telefonzelle mit STORY-Schriftzug. Fahre oder gehe bis auf 13,5 cm heran und tippe auf **☎ STORY**. Während eines Rennens, einer Mission, einer Missionsvorschau oder einer Verfolgung ist der Anruf gesperrt. Die drei Karten erlauben Start oder Fortsetzung in derselben AR-Sitzung. Zu Fuß kehrst du danach zum Fahrzeug zurück. Nach Kapitelabschluss entfällt die Zelle.

Das Portalsymbol rechts vom Punktestand leuchtet bei Freischaltung gelb. Eine Festnahme in AR oder Godot kostet das gesamte Bargeld, die gekaufte Ausrüstung einschließlich Motorrad und 500 Punkte bis mindestens null. Storyfortschritt und freigeschalteter Portalzugang bleiben erhalten.

Das freie Taxi erhält 20 Sekunden mehr Zeit (in Godot regulär 110 Sekunden). In AR wird das entfernteste geprüfte Ziel jenseits eines Durchgangs bevorzugt. In den ersten acht Sekunden nach Abholung gilt ein Mindestabstand von 1,60 m, danach reichen bei wenig Platz wieder 88 cm. In Godot zählt das am weitesten auseinanderliegende Paar der Route.

Der normale Garagenstart bleibt freie Fahrt und behält die bisherige Portalfreigabe. Die Story übernimmt während der Fahrt die Zielanzeige und unterdrückt neue freie Missionsangebote. Zum Wechsel zur freien Fahrt zurück in die Garage gehen.

| Auftrag | Ablauf | Einmalige Gutschrift |
| --- | --- | --- |
| GHOST SIGNAL | Drei verschiedene Sender der Reihe nach anfahren. Der Riss zeigt eine lokale RealityKit-Kulisse. | 2.000 |
| THE PASSENGER | Zum Fahrgast fahren und 0,65 Sekunden anhalten. Nach der Fahrt am Ziel erneut anhalten. Der Koffer enthält den Schlüssel. | 3.000 |
| BREAK THROUGH | Fünf Torflächen durchqueren. Jedes Tor lädt 20 Prozent. Nach der Öffnungssequenz selbst durch das Portal fahren. | 5.000 am fünften Tor |

Der Director nutzt die bestehende Bildaktualisierung und den Wegbaum von RallyRoomAtlas. Die nächste Station wird aus den aktuell verbundenen Bodenflächen gewählt. Bei der Abholung haben befahrbare Gebäudeeingänge Vorrang. Fehlt ein Eingang, wartet der Fahrgast an einem erreichbaren freien Punkt. Nach dem Einsteigen sucht der Atlas einen Weg durch eine erkannte Tür. Nach 24 aktiven Sekunden darf er auch ein Ziel im selben Raum wählen. Die Fahrt hat kein Zeitlimit. Bei fehlender Fläche mehr freien Boden scannen. Torbreite und Auslauf werden mit RallyCourse geprüft. In kleinen Räumen darf eine Torposition wiederverwendet werden.

RallyRecords schreibt den Kapitelstand (Version 1) zusammen mit dem Gesamtwert in den bisherigen Rekordeintrag. Der Auszahlungsstand zählt die lückenlos abgeschlossenen Belohnungsstufen. Alte Einträge ohne Kapitel beginnen bei null Storyfortschritt. Die Mission ergibt sich aus den bestätigten Schritten. AR-Koordinaten gehören nur zur aktuellen Sitzung. Ohne normales Tracking pausieren Fortschritt und Haltezeit.

Erst die validierte Durchfahrt startet RallyDigitalView. Die lokale Webansicht erhält Fahrzeugprofil, auf die Ausfahrt begrenzten Winkel, umgerechnete Geschwindigkeit, NOS, Flügel, Sirene, Inventar, Punkte, Auftragsstufen und Kapitelenergie. Die Lackierung stammt aus dem jeweiligen Modell. Separate Lack- und Motortuningwerte sind im AR-Fahrprofil nicht durchgängig verfügbar. Die Ankunftstraße wird beim Storyeintritt ergänzt. Die gespeicherte Karte bleibt über das Profil ohne erneute Abschlusssequenz spielbar.

Nur das erste lokale WebKit-Ereignis `ready` nach Initialisierung der Steuerung schließt das Kapitel ab. Bei Abbruch, WebKit-Fehler oder 35 Sekunden ohne Bestätigung verwirft die Ansicht die wartende Bestätigung. Nach Rückkehr zu AR bleibt der bezahlte Portalzustand gültig.

### Prüfung auf dem Gerät

1. Auf einem neuen Profil und einem Profil mit bereits freiem Portal starten. Vor jedem Neustart einen Teilschritt abschließen und nach dem Neustart an einem anderen Ort scannen.
2. Fahrt mit und ohne erkannte Tür prüfen. Tracking vor einem Tor unterbrechen und nach Wiederherstellung durchfahren. HUD, Ton, Haptik und Sicht auf die Bedienelemente im Querformat prüfen.
3. Am fünften Tor Punktestand prüfen. Beim ersten Laden über ‹ AR abbrechen, erneut durchfahren und die einmalige Kapitelbestätigung prüfen.
4. Über das Rückportal weiterfahren und die gespeicherte Karte aus dem Profil öffnen. Spielzeit in mehreren Wohnungsgrößen und Speicherverbrauch auf dem Zielgerät messen.

Die automatischen Prüfungen ergänzen RunnerTests, den Flutter-Garagentest und `godot/tests/story.gd`. Das iOS-Buildskript führt den Godot-Test vor dem Webexport aus.

## Lenken und zu Fuß gehen in Godot

Das iPhone beim Einstieg im Querformat in der gewünschten Neutralstellung halten. **RESET** setzt das Fahrzeug zurück und kalibriert die Lenkung neu. **INV** kehrt die Lenkrichtung um. Die Taste **1.0×** ändert die Empfindlichkeit. Die beiden Bereiche rechts unten geben Gas mit oder ohne NOS.

Beim Portaldurchgang nutzt die Webansicht die laufenden CoreMotion-Daten aus AR. Beim Start aus der Garage startet sie nach `ready` eine eigene Messung bis zum Schließen. Die native Seite verwendet dieselbe Orientierung und Totzone wie die AR-Lenkung. Es wartet höchstens eine JavaScript-Aktualisierung auf WebKit. Nach 300 ms ohne neue Messung geht die Lenkung auf neutral und der linke Analogstick erscheint. Tastatursteuerung bleibt verfügbar.

Im Stand **Aussteigen** oder **E** drücken. Den linken Stick in die gewünschte Richtung ziehen. Die Figur bewegt sich relativ zur Kamera und dreht sich in Laufrichtung. Der Ausschlag bestimmt das Tempo. **RENNEN** verbraucht Ausdauer. In Fahrzeugnähe mit **Einsteigen** oder **E** zurückwechseln. Das funktioniert in gescannten Räumen, im Wohnzimmer und an der Küste.

Geräteprüfung für beide Querformate und beide Einstiege durchführen. Neutralstellung, Sperrbildschirm, gleichzeitiges Gasgeben und Neigen, Fußmodus und Rückkehr nach AR prüfen. Der Godot-Test `tests/controls.gd` verwendet simulierte Messwerte.


## Abnahmetest für gespeicherte Räume

1. Auf LiDAR-Gerät das native Mesh beim Platzieren prüfen. Ohne Mesh-Unterstützung muss die Flächenplatzierung funktionieren.
2. Zwei Städte am selben Ort speichern, je einen anderen Laden besuchen und beide nach Kaltstart am ursprünglichen Ort prüfen. In einem fremden Raum darf ein fehlgeschlagener Abgleich keine bestehende Datei ersetzen.
3. Tracking kurz verdecken, dann wiederherstellen. Gebäudepositionen, Ladenstatus, Missionsziel und Verkehr prüfen. Nach einem Fahrzeugreset dieselben Adressen kontrollieren.
4. Eine Fläche mit fehlenden Zellen exportieren. Außenkante, Loch und Wand mit Höchstgeschwindigkeit und im Sprung testen. Im Godot-Verzeichnis zusätzlich `godot --headless --script tests/room_boundary_test.gd` ausführen.

## Modelle, Figur und Verkehr

Die editierbaren Blender-Dateien liegen in `art_pipeline/room_props`. Im Repository-Stamm erzeugt `blender -b -t 4 --python tools/room_props.py` aus den Modellbeschreibungen die Detailmodelle und die beiden mobilen Ausgaben. Vor eigenen Änderungen an den .blend-Dateien Kopien anlegen, da das Skript die Dateien neu erzeugt. Godot liest GLB aus `godot/data/props`. iOS lädt die entsprechende USDZ-Datei aus dem vorhandenen Bundle-Ordner RallyAssets. Portal und Telefon sind auf der Bodenebene zentriert. Das Gewehr liegt quer auf dem Boden. AR und Godot skalieren unabhängig voneinander. Die Spiellogik für Portal, Telefon und Fundstücke bleibt getrennt.

`blender -b -t 4 --python tools/driver_motion.py` baut aus dem bestehenden SunsetDriver-Mesh ein Skelett mit zwölf Knochen und exportiert Idle, Walk und Run. Die Material-ID aus dem Spiel bleibt erhalten. Die Gangart folgt der zurückgelegten Strecke. Bei Fahrzeugübernahme und Reset beachtet die gemeinsame Platzsuche schon belegte Positionen. Auf sehr kleinen Karten können weniger Gegner erscheinen.

In Godot die Tests `tests/room_vehicles.gd`, `tests/room_boundary_test.gd` und `tests/portal.gd` mit --headless --script ausführen. Auf dem iPhone zusätzlich Materialfarben, Modellgröße, Fahrzeugwechsel, Sichtbarkeit der Fundstücke und weiche Übergänge zwischen Gangarten prüfen.

## Spielstände und Freischaltungen

Im Weltenmenü der Garage startet „Neues Spiel“ nach Rückfrage einen eigenen lokalen Spielstand. Der ursprüngliche Spielstand behält seine alten Schlüssel und Verzeichnisse. „Spielstände“ wechselt zwischen den Partien. „Neue Welt erstellen“ behält Punkte und Story der aktiven Partie. „Scan kopieren“ übernimmt nach erfolgreicher AR-Ausrichtung nur den räumlichen Scan aus einer anderen Partie. Dabei entsteht eine neue Welt-ID.

Zum Gerätetest mit einem bestehenden Spiel Punkte sammeln, die Garage öffnen und „Neues Spiel“ zuerst abbrechen, dann bestätigen. Mit 0 Punkten einen Scan kopieren. Beim Einstieg sind das versteckte Gewehr und die Telefonzelle verfügbar. Nach den drei Signalen werden Stadt und Verkehr aktiv. Nach der ersten Ankunft durch das Portal erscheinen in AR einzelne Nebenaufträge. Ein abgeschlossener Nebenauftrag schaltet Rennen frei. Im digitalen Modus die Ausfahrt in Fahrtrichtung und den Rückweg durch das Tor prüfen. Nach einem App-Neustart beide Spielstände auf getrennte Punkte, Missionen, Geld, Räume und Kampagnen prüfen.
## Fahrzeugwechsel und Innenraum

Beim Übernehmen hält der Fahrer das Zielauto am Standort des Verkehrsfahrzeugs und übernimmt seine Ausrichtung. Der zurückgelassene Wagen bleibt dort, wo der Spieler ausgestiegen ist. RESET verwendet während der Fahrt den Übernahmeort. Beim erneuten Laden der Küstenstadt bleibt der Stellplatz des gespeicherten Autos frei. Die gespeicherten Fahrzeugprofile betreffen Autos, das Motorrad gehört zum Sitzungsinventar.

Die Tests `gameplay.gd` und `salvage.gd` prüfen den Wechsel nach mehreren Physikschritten, beim Reset und beim Laden der Küstenstadt. Die Verfolgung ist an ein befahrbares Routennetz gebunden. Auf der Küstenkarte gibt es geparkte Autos und Kampagnenfahrten, aber keine freie Polizeiverfolgung wie im Wohnzimmer. Ein dichtes Fußgängersystem und animierte Tür- und Einsteigesequenzen fehlen.

Für die Innenraummaterialien erzeugt `python3 ios/scripts/room_materials.py` mit NumPy, Pillow und DejaVu Serif Bold die Farb-, Normalen- und Rauheitskarten sowie die Buchrücken. Bei einem Neuimport Mipmaps aktiviert lassen. `visuals.gd` prüft auch einen JPEG-Testausschnitt auf Tisch und Boden. Auf dem iPhone eine neue Welt speichern und aus der Garage erneut öffnen. Die Holzmaserung und den Bezug mit dem Original vergleichen und zusätzlich eine alte Welt ohne Fotos starten.

## Bremsen, Verfolgung und Wohnungsdetails

Beim Bremsen bleibt der Wagen stehen, solange die Taste gedrückt ist. Zum Rückwärtsfahren im Stand loslassen und erneut drücken. Die Eingabe berücksichtigt auch zwei Berührungen innerhalb eines Physikschritts. Auf dem iPhone nach längerem Stillstand und mit gleichzeitiger Lenkung prüfen.

Streifenwagen bremsen vor dem Spieler ab und prüfen beim Lenken und Fahren ihre Kollisionsform. Drei Treffer mit Messer oder Gewehr, ein Raketentreffer oder ein harter Fahrzeugaufprall können den Streifenwagen zerstören. Treffer unterbrechen die Festnahme. Nach der Zerstörung endet die Verfolgung und ein Geldbündel bleibt zurück.

Das Wohnzimmer enthält eine Küchenzeile, Deckenlicht und eine Lichterkette. In gescannten Räumen bleiben Fototexturen erhalten. Wände ohne Foto erhalten eine der beiden mit `python3 ios/scripts/room_wallpaper.py` erzeugten Tapeten. Die Küche ist Teil des mitgelieferten Wohnzimmers.
