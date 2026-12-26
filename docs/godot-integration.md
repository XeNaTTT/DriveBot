# Two Worlds · Phase 2

Basis ist origin/main 101a7f8 einschließlich 9b381f8 (PR 132). Der andere Worktree experiment/godot-ar-engine (eec2a66) bleibt separat. Seine ARKit-GDExtension, Shader für Kamerabilder und zweite Rekonstruktion würden den Ressourcenbesitz duplizieren. Die digitale App verwendet keine Kamera. Die drei Fahrzeug- und Gebäudepfade sind getrennt. AR lädt weiterhin die USDZ-Module, der alte Godot-Versuch hat eigene prozedurale Modelle, Digital nutzt vorhandene GLBs aus art_pipeline. Keine USDZ-Konvertierung nötig.

## Entscheidung für zwei Prozesse

[Godot 4.6.3 stable](https://godotengine.org/download/archive/4.6.3-stable/) mit Mobile, Metal auf iOS und GodotPhysics3D. Der [iOS-Build](https://github.com/godotengine/godot/blob/4.6.3-stable/platform/ios/SCsub) erstellt zwar libgodot. Der [Einstieg](https://github.com/godotengine/godot/blob/4.6.3-stable/platform/ios/main_ios.mm) ruft global Main::setup auf. Das geprüfte Exporttemplate liefert ein App-Projekt mit eigener Laufzeit. Für diese Kombination ist keine unterstützte Sequenz zum wiederholten Einhängen eines CAMetalLayer in eine fremde [Flutter Platform View](https://docs.flutter.dev/platform-integration/ios/platform-views), Trennen und erneuten Initialisieren nachgewiesen. Siehe auch [Vorschlag zum nativen Fenster](https://github.com/godotengine/godot-proposals/issues/14435). GDExtension erweitert einen laufenden Godot-Prozess. Eine eigene Objective-C++-Einbettung oder ein zweites Jolt im Runner wurde deshalb vermieden.

Die Garage ist die Wechselgrenze. In der Flutter-App bleiben Fahrzeugauswahl, Profil und die native AR-Ansicht. ArRacingView besitzt die ARSession, RealityKit, Display-Link und Sensoren. Beim Abbau beendet die bestehende Implementierung Bewegung, Fahrzeug und Render-Loop, pausiert die Session und entfernt Anchors auf Main. Native Game Core V2 liefert den festen Takt an SerializedJoltWorld. Die neue Bridge verweigert den Start bei registrierter AR-Ansicht. Sie fasst weder ARMeshGeometry noch CoreRE-Objekte an. Keine Änderungen an ArRacingView, RallyChassis, RallyTires oder DriveBotJolt 5.6.0.

Die experimentelle Garage sperrt Eingaben für die Übergabe. Swift speichert Auswahl und Startmarker, sichert Rekorde und öffnet ausschließlich roomrallye-digital-v1://drive ohne Daten im URL. Ohne installierte App bleibt die AR-Garage nutzbar. Eine erfolgreiche iOS-Zustellung bestätigt nur die Übergabe. Der Host startet beim nächsten Öffnen immer in der Garage, liest die Auswahl und löscht den Marker. Bei einem Abbruch ruft er Godot niemals selbst erneut auf. Godot besitzt eine zweite Startsperre, speichert den Zustand im eigenen Container und pausiert Physik und Rendering im Hintergrund. Zurück über den iOS-App-Umschalter. Kein automatischer Prozesswechsel nach einem Crash der anderen App, kein Austausch von Scandaten, Konten oder Live-Posen. Split-Screen ist für dieses iPhone-Target nicht vorgesehen.

## Start und Signatur

1. Im Apple Developer Team QLQ959FUNR das Testgerät registrieren und die zusätzliche App-ID de.driveassistant.ar.digital anlegen. Zwei [Ad-Hoc-Profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile) mit dem iPhone und demselben Distributionszertifikat erstellen. Die AR-ID de.driveassistant.ar braucht ihre bisherigen Entitlements. Testdaten vor Installation sichern, da die AR-ID dieselbe bleibt.
2. Unter [Codemagic Code Signing Identities](https://docs.codemagic.io/yaml-code-signing/signing-ios/) die Referenzen rally_distribution, rally_ar_adhoc und rally_digital_adhoc konfigurieren. Zertifikat mit privatem Schlüssel nur im Signing-Dienst hinterlegen.
3. Auf experimental/godot-integration-v1 manuell ios-godot-experimental starten. Der Job prüft SHA-512 der CLI und Templates, generiert die Daten, prüft Import und Tests, exportiert Digital.xcodeproj, signiert beide Apps separat und archiviert IPAs, Logs und dSYMs. Keine Veröffentlichung. Vorhandenes TestFlight-Signing ist kein Ad-Hoc-Profil. Der Godot-Cache ist nach 4.6.3 getrennt, der Jolt-Cache nach 5.6.0 mit Commitprüfung.
4. Beide IPAs z. B. mit Apple Configurator installieren. Digital zuerst direkt öffnen. Dann über den App-Umschalter zu Room Rallye und in der Garage oben SPIELWELT wählen. AR WORLD öffnet das bekannte Spiel. DIGITAL WORLD – BETA öffnet den Sunset Van. Eine andere AR-Fahrzeugauswahl bleibt für die Rückkehr gespeichert.
5. Lokal in Xcode für den experimentellen Runner ENABLE_GODOT unter Active Compilation Conditions setzen und Flutter mit --dart-define=ENABLE_GODOT=true bauen. Im Standardbuild sind beide Flags aus. Godot ist kein Flutter-Asset und keine Runner-Linkabhängigkeit.

## Lokaler Lauf

Mit Godot 4.6.3 im PATH aus dem Repository ausführen.

```sh
python3 tools/sync_digital.py
godot --headless --path godot --import
godot --headless --path godot --script tests/contract.gd
godot --headless --path godot --fixed-fps 60 --script tests/drive.gd
godot --headless --path godot --script tests/pause.gd
GODOT_TEST_BIN="$(command -v godot)" flutter test --dart-define=ENABLE_GODOT=true test/game_engine_test.dart
godot --path godot
```

WASD, Leertaste für Drift, Umschalt für NOS und R zum Zurücksetzen. Auf iOS Neigung mit INV und Empfindlichkeit, alternativ Pfeile. Bremse halten schaltet unter 0,35 m/s auf Rückwärts. Bei Tempo über 20,8 m/s mit Gas einlenken, DRIFT halten und bei weiterem Gas loslassen. Die Stufengrenzen, Dauer, Mindesttempo und Boni werden mit tools/sync_digital.py aus RallyTires.h übernommen. VehicleBody3D und vier VehicleWheel3D bilden ein eigenes Fahrmodell mit begrenzter Drehmomenthilfe. Fahrgefühl und Reifenkräfte sind nicht identisch mit Jolt.

## Datengrenze

shared enthält JSON Schema v1 und Beispiele. Rechtshändig, +Y oben und +Z Fahrzeugfront, Quaternion xyzw normiert, Meter, m/s und rad/s. Die digitale Szene nutzt reale Fahrzeuggröße. Für eine spätere AR-Umrechnung gilt 0,05 m AR pro 6,5 m digital, Faktor 130 für lokale Positionsdifferenzen und Lineargeschwindigkeit. Rotation um den jeweiligen Portalanker ist separat zu definieren. Schäden und NOS sind Anteile, Turbodauer und Ladung 60-Hz-Ticks. Der Import prüft Endlichkeit, Norm, Wertebereiche, Fahrzeugkennung und Szenengrenzen. Der Prototyp begrenzt die eingegebenen Weltobjekte zusammen auf 64. Lediglich die gemeinsame Testdatei wird verarbeitet. Portale sind reine Daten.

## Nachweise unter Windows

- Godot 4.6.3 7d41c59c4 importiert und im Mobile-Renderer über Vulkan auf Vega 11 visuell geprüft. Fahrtest mit Sprung, Landung und 62 qualifizierten Drift-Ticks bis Turbo 1. Synthetische Prüfung aller drei Stufen, Bremsen, Rückwärts, NOS, Reset, ungültiger Zustände und Startsperre. 20 Pause-/Resume-Zyklen. Keine iPhone-Messwerte.
- flutter analyze --no-fatal-infos --no-pub ohne Fehler, Hinweise zum Flutter-Material-Import. Flutter 243 Tests einschließlich JSON-Roundtrip mit Godot, separat 3 Tests mit Flag und 20 gemockten Übergaben. 30 Ruby-Kompatibilitäts- und Bridge-Tests erfolgreich. Native Hosttests für Spieltakt, Richtung, Verfolgung, Stunts und Jolt-Fahrstrecke erfolgreich. Bestehender Fehler in test/rally_missions.c Zeile 26. Die 18-s-Untergrenze in RallyMissionMath.h verhindert bei der kurzen Strecke eine strikt absteigende Zeit. Test und Formel unverändert.
- [iOS-Export](https://docs.godotengine.org/en/4.6/tutorials/export/exporting_for_ios.html) auf Windows bis Digital.xcodeproj mit PCK, iOS-Framework, URL-Schema und beiden Querformaten erfolgreich. Xcode-Archiv, Signaturen, Produktion ohne Flag, Codemagic und iPhone-Betrieb sind offen. Swift-Syntax allein ersetzt keinen Xcode-Build.
- FPS schaltet die Diagnose ein. Angezeigt werden geglättete Framezeit, FPS, Godot-Allocator (Release kann 0 liefern), Draw Calls, aktive 3D-Physikobjekte und Ladezeit. Der Swift-Kanal diagnostics liefert separat Host-Footprint, Thermik, Übergaben und letzten Startfehler. Keine Annahme über den RAM des anderen Prozesses. Die digitale App begrenzt auf 60 FPS und nach anhaltend langsamen Frames auf 30 bis zum Neustart.
