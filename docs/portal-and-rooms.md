# Room Rallye im Hauptspiel

Vor dem lokalen iOS-Build auf macOS `bash ios/scripts/build_world.sh` ausführen. Codemagic erledigt das im IPA-Workflow. Der erste Lauf lädt Godot 4.6.3 und die Exportvorlagen mit SHA-512-Prüfung. Das generierte Offline-Paket liegt in RallyAssets/Digital. Es wird nicht eingecheckt. Es gibt keine zweite Bundle-ID.

## Ablauf

Der gemeinsame Zähler verwendet den lokalen Gesamtwert der Rekorde. Stunts, Verfolgungen, einmalig abgerechnete Missionen und Drift-Turbos in Godot (+150, höchstens einmal pro zwei Sekunden) speisen ihn. Vollgas bleibt ein Geschwindigkeitsrekord. Die dauerhafte Freischaltung beginnt bei 10.000. Ein gerichteter Ebenendurchgang mit Bodenkontakt öffnet die lokale Godot-Webansicht. ARKit pausiert und kehrt ohne absichtlichen Weltreset zurück. Der cyanfarbene Bogen wird nach sechs digitalen Metern scharf. Bei WebKit-Abbruch oder über ‹ AR ist ein Ausstieg möglich.

RallyRoomAtlas verfolgt zusammenhängende bestätigte 8-cm-Zellen, gesperrte Flächen und Engstellen entlang des Kamerawegs. Eine offene Tür ist eine geometrische Schätzung. Bei fehlender Verbindung geht das Taxi in die zeitfreie Erkundung zurück. Der Pfeil führt zum nächsten Wegstück. Geschlossene Türen, die der Scan noch nicht erfasst hat, können nicht zuverlässig erkannt werden.

Die Karte speichert höchstens 8192 Bodenzellen und 256 Durchgänge sowie Abholung und Ziel lokal. Frühere Koordinaten werden nie als aktuelle AR-Ziele verwendet. Wenn Platz ist, wird der vorherige Scan in Godot als eigener angrenzender Bereich angeschlossen. Die digitale Welt interpretiert die Grundrisse als Straßen mit 12 m pro Zelle. Höhen und Möblierung werden nicht rekonstruiert. Ein vollständiger Neustart setzt keine laufende Fahrt fort. Die Godot-Welt nutzt einen eigenen Camper und Touch-Eingaben. Das AR-Inventar bleibt in der pausierten Sitzung.

## Mitgeliefertes Wohnzimmer

Im iOS-Profilmenü der Garage öffnet „Wohnzimmer“ ohne Anmeldung, AR-Scan oder Mindestpunktzahl eine mitgelieferte Godot-Welt. Der Raum misst 5 × 5 m. Ein Meter entspricht 30 Spieleinheiten, der Camper ist damit ein rund 19 cm langes Modellauto. Der Wagen kann auf dem Parkett um die Sitzgruppe und unter dem Couchtisch hindurchfahren. RESET bringt ihn an den Start, „‹ Menü“ zurück zur Garage. Das Wohnzimmer belegt keinen Speicherplatz in der Liste der eigenen Scans.

## Gespeicherte Godot-Welten

Nach der ersten Godot-Meldung `ready` speichert iOS die betretene Karte lokal in Application Support/RallyWorlds-v1. Gleiche Zellmengen teilen sich einen Eintrag. Die ursprüngliche Reihenfolge bleibt für die Gebäude erhalten. Die Welten sind wie die Rekorde gerätebezogen und auch für Gäste verfügbar. Im Profilmenü der Garage startet „Godot-Welt 1“ direkt am Portal mit aktuellem Punktestand. Rückportal und „‹ Menü“ führen zur Garage.

## Abnahme auf dem iPhone

- Bei einer frischen Installation das Wohnzimmer über das Profil öffnen, fahren, zurückkehren und erneut öffnen. Die erste eigene Welt muss weiterhin „Godot-Welt 1“ heißen.
- Vor dem ersten AR-Portaleintritt und nach abgebrochenem Laden darf kein neuer Scan-Eintrag erscheinen. Zwei verschiedene Welten betreten, App neu starten, beide über das Profil ohne AR öffnen und jeweils zur Garage zurückkehren.

- Bei 9999 Punkten kontrollieren, dann eine Wertung sichern. Portal, Ton, Richtung und erneute Freischaltung nach Neustart prüfen. Seitlich vorbeifahren, anschließend mittig hindurchfahren.
- Turbo auslösen, Rückportal durchfahren, Punktestand, AR-Ursprung, Sammelobjekte und Steuerung vergleichen. Zehn Übergänge mit Instruments prüfen.
- Taxi im ersten Raum starten, offene Tür langsam scannen, Tracking unterbrechen und wiederherstellen, Ziel anfahren und halten. Mit geschlossener Tür wiederholen. Nach Erfolg Weiter antippen. Fehlerfall mit erneutem Versuch prüfen.
- Zwei Handbremsdrifts innerhalb von drei Sekunden stabilisieren und Funken an beiden Hinterrädern sowie ×1,5 prüfen. Vollgas allein darf keine Combo starten. Bei reduzierter Bewegung bleiben die Funken aus.
- Kamera bei gleichbleibendem Abstand heben. Die Höhe darf die Fassadenstufe nicht ändern. Speicherverbrauch mit vielen Fahrzeugen und Bruchstücken messen.
