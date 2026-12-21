# Room Rallye miniature district

The Flutter garage embeds a non-AR RealityKit showroom and forwards the selected profile to the race. The race keeps its existing world-coordinate Jolt chassis and independent wheel transforms. The district derives miniature dimensions from a 6.5 m vehicle displayed at 50 mm (1:130). Ocean District, Downtown and Palm Heights appear incrementally on stable, scanned floor. Further exploration can add shopping, entertainment and motor districts. World-space cell coordinates seed each neighborhood's orientation and lot positions. Rectangular bounds from each building supply a static Jolt collision mesh and walking clearance. Reset removes the district and its colliders. Buildings keep their original world-space anchors. Walking, entry, pickup and return transitions run on the native game view. Collected equipment belongs to the current placement and resets with the vehicle.

## Street layout

Each stable row has 3–7 independently anchored addresses. The planner tries
several directions facing the player, then shorter rows down to three. Every
third row bends by 0.11 rad per frontage. A seed varies setbacks, shop slots,
styles and floor counts. Paving meets at shared seams. The real floor remains
the driving surface. Building slots are 85 mm apart at game scale.

One address owns one building and one oriented Jolt box. The fixed lot index
also addresses the entrance, reward, collision recipe and demolition state.
Only residences fracture. Unloading the visuals preserves that state. All 17
residential variants have matching fracture assets. Up to two nonadjacent shop
slots per row rotate through NOS, police siren, motorcycle, wings and rocket
launcher. A repeated storefront cannot charge twice for an owned item.

Planning considers at most 18 cells and 40 candidate rows per 420 ms. The
planner counts addresses within 1.5 m of the scan focus against a local budget
of 36. A separate cap of 108 planned addresses bounds the session. Each address is checked
again at spawn. Moving traffic, tracking loss, pressure or a new race may
delay individual addresses. The smallest row needs three supported footprints
and a clear approach, so a small or fragmented scan can remain empty.
Check a narrow room, a bend, a race crossing a planned site and a return after
demolishing a house beside a shop on device.

## Exploration and street interactions

When the camera leaves the player behind, exploration follows the camera and
queries the floor ahead. The first 49 cells are sampled twice before the outer
ring. Tracking and the previous district stay in the same AR session. A new
area needs stable floor measurements and space for at least three addresses.

The 24 mm vehicle interaction band follows all four sides. Traffic waits for
a nearby pedestrian. A separate car action remains available by shop doors.
The in-game wheel selects the free sword and rifle or the purchased launcher.

Blue Patrol sells a $150 siren, enabled on entering a vehicle and toggleable
while driving. The light bar and loop stop on exit or interruption. Ordinary
traffic ahead pulls toward the nearest clear shoulder. Race competitors keep
their existing rules. Sunset Moto sells one $250 bike per placement. The bike
appears outside only with a verified space. Its two visible wheels use four
narrow Jolt contacts for arcade stability. The siren follows the player.

On device, leave a parked car in the first room, scan the floor through a
doorway, return, then check shop markers, collision and memory. Test entry
from each side, blocked bike delivery, riding and parking, siren on/off,
interruption, reduced motion and a congested street with no safe shoulder.

## Asset manifest

| Resources under ios/Runner/RallyAssets | Origin and import |
| --- | --- |
| compact, sport, offroad USDZ | Project-authored lofted coachwork, enamel and UV liveries. One model-space unit spans the vehicle, including its separate runtime bumpers. Keep four independent wheel pivots. |
| SunsetDriver.usdz | Original Sculta player with articulated limbs, 11,168 triangles and one palette. |
| StreetDriver.usdz | Previous 2,260-triangle Sculta suit for pedestrians and displaced NPCs. |
| RallyPilot.usdz | Adapted CesiumMan skinned mesh and walk cycle, copyright 2017 Cesium, CC BY 4.0. New suit texture and materials replace the original logo. Attribution ships in CREDITS.txt. [Source model](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/CesiumMan) · [License](https://creativecommons.org/licenses/by/4.0/) |
| Shop0–Shop4 USDZ | Project-authored garage, tech shop, equipment store, hangar and rocket shop. Model metres, Y up, entrances face +Z. Roof and EntryDoor are independently addressable. |
| Item0–Item4 USDZ | Project-authored pressure vessel, energy blade, pulse emitter, wing module and rocket launcher. Model metres, Y up. |
| boost, pickup, pulse WAV | Original short synthesized mono cues at 22.05 kHz. |

Export USDZ with embedded textures, metres and Y up in Blender 4.5. Export armatures and animation for the pilot. Add replacements under the existing Xcode folder reference. Verify names, bounds, body orientation and skin animation on import. Building and item visual meshes do not enter Jolt as triangle colliders.

## Changed code and verification

- AppDelegate.swift, ArRacingViewFactory.swift and ar_racing_screen.dart register, display and rotate the showroom and handle selection.
- RallyVehicleVisual.swift and RallyWalker.swift load the bundled meshes and attach animation and equipment.
- RallyDistrict.swift owns scale, footprint checks, anchors and automatic doorway visits. RallyInventory.swift owns item identity, equipment, installation, fuel and deployment state.
- ArRacingView.swift connects mode-dependent controls, carried items, sounds, cosmetics, contact snapshots and stationary surface marks.
- DriveBotJolt.h and DriveBotJolt.mm apply optional engine and airborne changes on the physics queue. Runner.xcodeproj/project.pbxproj bundles the resources and builds both new Swift modules.
- RunnerTests.swift covers asset loading, placement clearance, scale, transport, gear switching, boost and landing. ar_racing_ios_compatibility_test.rb tracks the central scale expression. The original pedal and geodesy cases remain in the full suite.
- codemagic-testflight.md records baseline and split-workflow timings.

On a physical iPhone verify portrait and landscape gestures, visibility and grounding of every miniature, all five doorway visits, hand alignment during the walk cycle, reflections, sound, scene reconstruction on furniture, relocalization, boost distance, jump and landing, and sustained frame timing. Compare driving without upgrades with the installed reference. Simulator measurements cannot establish physical-device performance or art direction.

The showroom gesture test in test/features/ar_racing/ar_racing_screen_test.dart verifies slow drags in both directions. Offline OpenUSD validation loaded all 12 packages, checked metres and Y-up axes, confirmed embedded PNG liveries on all three coachwork meshes and the pilot, and found 48 skeletal rotation samples. The Windows Flutter suite and Ruby contracts run separately from macOS XCTest and on-device checks.

A level-floor probe using pinned Jolt measured the compact, family and expedition profiles over a 15-second steady interval. Mean unassisted speeds were 1.038, 1.048 and 1.029 m/s. With an unlimited test supply of NOS these reached 1.565, 1.572 and 1.549 m/s, respectively. The final drive changes only during boost. Positive drive torque tapers near the calibrated speed ceiling. Gameplay uses the normal 10-metre fuel supply.

## Pilot and automatic building visits

The compiled resource remains ios/Runner/RallyAssets/RallyPilot.usdz. The previous package contained 4,672 triangles. The new skinned mesh contains 7,336 (+57.0%), measured from the exported USD face indices. It retains the original rig and 48 rotation samples. New facial contours, ears, eyes, brown ponytail, shaped waist, T-shirt hem, sneaker soles and laces give the pilot a distinct silhouette. The turquoise fabric uses an embedded texture. The jeans, ivory shoes, hair and skin use separate materials. The existing 1.80 m scale reference, AR lighting and walking collision hull remain in use. RightHandGrip tracks the original right wrist and carries the selected item.

Each shop has named Entry and Exit points. In front of the door, within 3.4 full-size metres at 1:130, the walking HUD offers **Betreten**. The pilot approaches, crosses the threshold and disappears. The wait starts on the actual entry frame. After two seconds the pilot walks back out, receives the item once and returns to manual control. The overhead item disappears and the entrance marker turns green. Tracking interruption restores the last safe pre-visit position, visibility and walking mode without granting an item. Reset clears the visit and inventory. The five shop items are NOS, laser sword, virtual rifle, aircraft wings and rocket launcher.

Local verification included re-import and rendering of the shipped USDZ with Blender, OpenUSD geometry and animation inspection, and Ruby integration checks. Native XCTest adds entrance direction, radius, floor tolerance, waiting, exit position and duplicate reward coverage. The existing RealityKit loading test includes the pilot asset. On an iPhone verify actual skinning and hand alignment, entrance reachability in a furnished room, control recovery after tracking loss, and automatic NOS and wing installation after returning to the camper.
## Living district

On confirmed clear floor, RallyDistrict samples up to twelve candidate cells every 450 ms. RallyTraffic keeps up to 48 invisible stops. Every third accepted stop can add a street car, even before the first building appears. Five existing cars within 45 cm suppress another floor spawn there. Lot bays also supply traffic. The fleet shares a limit of twelve street vehicles across both sources. Four race opponents use separate Jolt chassis.

Drivers prefer nearby free destinations and periodically consider longer trips. The fleet rotates update priority, admits at most one local replan and two live probes per update, and spaces floor-route requests by at least 120 ms. Traffic checks player, walker and race positions before moving. Car takeover uses the same ownership and physics handoff for both spawn sources.

The Marina Cabrio, Bay Pickup and Ocean Sedan use reusable procedural bodies, independent wheels and visible seated drivers. Each profile supplies its own chassis size, mass, torque, brake response, steering, speed limit and impact resistance. The district combines the original functional storefronts with new frontage, venue signs, palms, parking stripes, pumps and lighting.

On foot, approach the left door of a stationary car and tap **Fahrzeug übernehmen**. The target reserves its controls during the 2.4-second exchange. After floor contact is confirmed the active chassis, inputs, wheel transforms and indicator switch together. The previous car stays parked. Damage, remaining NOS and installed wings belong to the individual car. The pilot keeps collected equipment. Displaced drivers remain visible after stepping away. Reset removes the fleet and its physics actors.

AR session callbacks use the main queue. Mesh capture validates CPU-accessible buffers and copies the packed bytes before background decoding. Mesh updates allow one pending decode per anchor and discard obsolete results after anchor removal.

### Session map and streaming

RallyFloorMap accepts an 8 cm cell after two consistent floor observations. Each lot needs a clear footprint. Seeded locations survive streaming. Frontages of different rows keep at least 19 cm between building centers and preserve the approach to each door. The real floor connects the buildings. Traffic chooses a free destination, validates a direct corridor or searches adjacent supported cells, and checks the next segment against live geometry, pedestrians and vehicles.

The asphalt renderer, lane markings, inter-district graph, queued road generation and Xcode source entry were removed. Scenery beyond 3 m is detached and rebuilt within 2.6 m. Functional anchors persist. In Native Game Core 2.0 lot colliders unload beyond 3.8 m from all gameplay interests and reload within 2.8 m using the same ID and bounds. The existing limits are 16,384 floor cells, 12 neighborhoods, twelve traffic cars and six regular walkers. Four additional Jolt vehicles participate in a race.

### TestFlight incident 47D0C969 and checkpoint racing

Build 20261126195526 trapped on thread 16 in DriveBotJolt while integrating velocity, through Body::AddPositionStep at Body.h:365. The earlier mesh read fault occurred in a different component. The older QuadTree trap also had a different immediate call site. The new log does not identify the body or the expression of the three assertions on that source line.

The bridge commanded kinematic actors to reach each target in one 1/60 s step. Publishing targets was limited to 30 Hz and the integrator could perform four fixed steps in one frame. Jolt retained the velocity after the first step. With four steps per sample the position error reverses sign and approximately triples before the next correction. A Windows A/B run with the pinned Jolt source, finite targets near 1 cm and four fixed steps produced infinity at sample 82 and NaN at sample 83 (zero-based). Resetting actor velocities after the target step gave zero measured target error over 4,800 steps. This reproduces the invalid position tested on the reported source line. Attribution of the specific device incident still requires device confirmation.

The same serialized physics queue handles player and four rival chassis, all constructed by CreateRallyVehicle with four suspension wheels. Native control inputs are checked for finiteness. The bridge reads mesh scalars with alignment-independent copies and rejects incomplete triangles and invalid indices. ARKit mesh decoding continues to consume owned snapshots, with up to two pending jobs. Enabled Jolt assertions log their expression and source location.

RallyDistrict now samples around the placement target or vehicle, then around visible floor while the camera explores farther away. Building starts during aiming on verified floor. The planner checks floor coverage for the proposed street before committing its layout. Missing shop resources now use a procedural facade while preserving the entrance and reward. The optional scan display reports sampled areas, blocked cells, candidates, lots, attached buildings, loaded shop templates and tracking. Its cell overlay is removed when hidden.

RallyRace plans a course on a snapshot of supported floor and rechecks the start boxes and gate openings before staging. Stop on the player marker facing its arrow to start the countdown. The four rivals have distinct pacing, braking distances and preferred lines. They aim for free space across the opening, ease their inputs, yield to crossing traffic and check the space behind them before reversing. A round-robin scheduler staggers route and obstacle updates. Jolt supplies all rival movement and rollover recovery.

Only the next player gate is visible. Its pink emissive arch spans 18.4 cm, or 12.4 cm when space is limited, and stands 7.8 cm high. The finish has a turquoise frame, checkerboard beam, FINISH sign and ten reusable particles. Gate crossings interpolate the vehicle segment against the opening and allow a small lateral margin based on chassis width. The race HUD centers rank, time and gate progress in the landscape safe area, with a constrained gap to the vehicle readout and settings on the right. Race replay, local best times, tracking pause and free driving remain available.

For this update, the Windows Flutter suite passed all 229 tests. The Ruby suites passed 28 tests and 254 assertions, including the compiled swept gate and tire checks. Flutter analysis reported 30 existing deprecation notices. All 22 Swift files passed syntax parsing. The native XCTest cases for floor traffic, line choice, braking, gate placement and landscape HUD layout require Xcode.

For device acceptance, scan an empty area before generating lots and watch multiple cars depart. Explore a second room and acquire one vehicle. Run several races with traffic present, check all four grid positions, braking at bends, overtaking, yielding, recovery and replay. Cross near both posts at boost speed and on a diagonal. Confirm that only the next gate is visible, that the finish effect clears, and that the controls stay readable on a compact landscape iPhone in both orientations. Measure frame time on a furnished course with a populated fleet.

The native implementation touches DriveBotJolt.h/.mm, ArRacingView.swift, RallyDistrict.swift, RallyWorld.swift, RallyTraffic.swift, RallyDirectionHUD.swift, RallyRace.swift, RallyGateMath.h, the Runner bridging header and Xcode target membership. Regression coverage is in RunnerTests.swift, drivebot_jolt_integration_test.rb and rally_indicator_math_test.c.

### Historical verification before road removal

- 229 Flutter tests passed. Flutter analysis reported 30 existing deprecation notices.
- 25 Ruby integration and compatibility checks passed with 236 assertions. The suite compiled and ran the production C gate intersection checks, including a high-speed crossing, reverse crossing, misses and invalid input.
- A standalone pinned-Jolt run using the vehicle construction logic exercised five vehicles for 108,000 fixed steps, equivalent to 30 simulated minutes. It completed 100 creations/removals. A separate placement and traffic run exercised 19,200 collider replacements.
- Seven Swift files passed syntax parsing. Twelve source USDZ archives passed integrity checks and the Xcode Resources phase includes the asset folder. An archived iOS bundle, Apple SDK type checking, native XCTest and on-device rendering still require macOS or an iPhone.
- The normal Codemagic workflow is unchanged. For extended native coverage set RALLY_STRESS=1 in the Xcode Test action and run RunnerTests/testFourOpponentChassisShareThePlayerWorldAndCanRestart. Production frame time and peak memory need measurement with Instruments.

### Physical-device acceptance

- Place the car on a small clear patch. Compare scanned area, candidate count and attached building count before and after walking to a second room. Verify the first visible house, model scale and real obstacle clearance.
- Start on bare floor, drive through the rings with NOS, interrupt tracking during countdown and racing, and test replay and free driving. Verify all four physical opponents, off-screen progress, traffic interactions, finish placement and stored best time.


- Scan an L-shaped room with furniture and an initially unscanned hallway. Confirm traffic waits for a supported passage, follows the floor into the next room and leaves narrow doorways clear. Revisit each district after a tracking interruption and check lot positions, rewards, traffic and memory.
- Compare the downtown tower heights, spacing, parking and open floor with Ocean District and Palm Heights. Exercise NOS on open floor and acquire an NPC after it crosses a district boundary.

- Scan a furnished room with and without scene reconstruction. Observe several departures, off-screen trips, parking and repeat departures. Block a lane with the player vehicle, then clear it. Check following distance, edge support and route recovery.
- Acquire each profile, return to the camper, then repeat. Check driver exit, immediate steering, four-wheel floor contact, active-car indicator, damage, NOS balance, wings and held items. Visit the four shops and use the existing equipment.
- Interrupt tracking during the approach, exchange, physics preparation and return to driving. Check that input recovers and the active car has one controller. Reset while a mesh or vehicle update is outstanding.
- Run for at least 30 minutes with moving traffic, repeated camera turns, changing mesh anchors and multiple vehicle exchanges. Capture frame times and memory with Instruments and check device crash logs for the reported mesh access fault.

### Road-free build and physical-device acceptance

The current incidents have no crash log. Inspection found another ARKit consumer in ArKitView that passed Metal buffers to SceneKit and copied face bytes without checking length. It now uses the same validated snapshot as the racing view. Vertices, indices and transform values are decoded from owned bytes. Oversized anchors and degenerate triangles are rejected. Mesh work holds a slot through the serialized Jolt update. Identical mesh snapshots and sub-millimetre changes to floor centers skip collider replacement. Each new lot installs its own bounded collider once. These changes reduce transient allocation and geometry work. CPU time, GPU time and peak resident memory still require device measurement.

Compared with the earlier four-shop implementation, rewards had become dependent on particular districts and lot ordinals. A nearby vehicle could also intercept the interaction. Only designated street addresses receive inventory items. The entrance follows the model facade and the actor position determines proximity. Shop visits take precedence over vehicle takeover and can be repeated. Interruption restores the visible walker at its starting point.

Vehicle construction and the four opponents share the Jolt tire impulse callback. At the 50 mm vehicle scale the front steering angle and wheelbase give curvature; squared speed times curvature gives lateral demand. The tire limit uses the suspension impulse, contact friction, longitudinal slip and side slip. The rear tires lose slightly more lateral grip. The compact, family and expedition chassis use vertical center-of-mass offsets of −0.4, +2.5 and −1.8 mm respectively; expedition lateral grip is multiplied by 1.12. The pitch/roll limit is π. A tipped chassis with a supporting static contact can receive roll torque below 0.08 m/s, with steering magnitude at least 0.18 and signed drive magnitude at least 0.10. The torque is damped against roll rate and limited to 0.18 times chassis mass in N·m. Racers select steering and drive for recovery. Grounded upright driving and flight receive no recovery torque.

Tracking limitations have a 350 ms grace period. Session interruption or unavailable tracking pauses immediately. Recovery uses the existing poses and resets the race clock baseline. Settings can export the session journal and crash reports. Entity and physics counts are sampled every ten seconds of driving. The current report format and retention are documented in [Room Rallye crash diagnostics](room-rallye-crashdiagnose.md).

Files affected include ArKitView, ArRacingView, RallyDistrict, RallyWorld, RallyTraffic, RallyRace, RallySteeringPanel, the removed RallyRoadVisual, the Xcode project, DriveBotJolt.h/.mm, RallyTires.h, RunnerTests, the Ruby compatibility suite and rally_tires_test.cpp.

Windows checks for this revision: 229 Flutter tests passed. Flutter analysis returned 30 pre-existing deprecation notices. The Ruby suites passed 28 tests and 254 assertions, including compiled indicator and tire/recovery tests. An isolated pinned-Jolt floor probe held an inverted chassis for 120 fixed steps without input and recovered after steering and throttle. This probe does not exercise ARKit or UIKit.

Device acceptance is pending. Drive for at least 30 minutes across multiple rooms, generate multiple districts, repeat all five shop visits, enter and leave vehicles, and take over several NPC cars. Repeat races, compare tight turns with and without NOS, induce side and roof landings, then recover with forward and reverse input. Interrupt tracking during walking, visiting, countdown and racing. Export the report after relaunch and record build number and observed behavior. Native XCTest, Xcode compilation and device measurements require Apple hardware.

### TestFlight 1.1.1 · Build 20261129072354 · Befund und Abnahme

Untersucht wurde der Quellstand `7f119ea2f99c301d2b4f96225516e0cb0c99f33f`. Die vier Renngegner, frei fahrender Verkehr und nach unten offene Tore waren bereits in diesem Build enthalten.

**Fehler 16.** Flutter erzeugt die native Spielansicht. Während der Fahrt laufen Neigungssteuerung und Pedale über Swift und die serielle Objective-C++-Bridge in Jolt. Im vorliegenden Fehlerpfad hatte Swift das Chassis und vier Radtransformationen bereits erfolgreich dekodiert. Null stützende Radkontakte bei einer Chassishöhe von mehr als 25 mm unter der ursprünglichen Platzierung lösten anschließend einen generischen NSError aus. Der Export ergänzte −1, 0,0, null ausgegebene Räder und ungültige Transformationen als Ersatzwerte. Die reale Schrittzahl, Fluglage und Ursache des Höhenverlusts lassen sich daraus nicht rekonstruieren. „step.encode-state“ war die letzte protokollierte erfolgreiche Operation.

Beim Expedition Beast stimmen Masse (95 g), Motordrehmoment (0,008 N·m), Lenkwinkel (26°), Federweggrenzen (2–6,5 mm), Federfrequenz (4,2 Hz) und Dämpfung (0,75) im gemeldeten Build mit seinem Vorgänger b35ee55 überein. Gegenüber 0679756 gehören der abgesenkte Schwerpunkt (−1,8 mm), die höhere Seitenhaftung (Faktor 1,12) und die Freigabe der Rollbewegung zur beabsichtigten Fahrzeugabstimmung. Ein auf dem Gerät bestätigter letzter stabiler Build ist unbekannt.

Die Bridge begrenzt den Nachlauf auf vier feste Schritte zu 1/60 s. Ein Aufruf mit null Zeit liest den Zustand. Fehlende Radkontakte sind während der Fahrt zulässig. Vier gültige Räder, finite Geschwindigkeiten, eine gültige Rotation und die vollständige Zuordnung der Radtransformationen sind vor der Darstellung erforderlich. Fehler 16 erfordert nun eine Querung der Unterseite eines bekannten Boden-Colliders innerhalb seiner Fläche auf der zuletzt bestätigten Unterstützungshöhe. Ein gültiger Zustand sowie die letzte aufrechte und mit mindestens drei Rädern abgestützte Position bleiben für das aktuelle Fahrzeug gespeichert. Die Wiederherstellung eines defekten Spielerfahrzeugs entfernt dessen Constraint, Step-Listener und Body und baut das Fahrzeug an der sicheren Position neu auf. Pro Platzierung sind drei Versuche mit mindestens 15 Sekunden Abstand zulässig. Bei ausgeschöpftem Budget, ungeeignetem Untergrund oder Weltfehler bleibt der manuelle Reset verfügbar.

**Speicherdruck.** Der frühere Speicherwert verwendete resident_size. Die 48 Meshupdates waren Veröffentlichungen im letzten Messintervall. 638 Entities und 28 Bodies waren Summen. Es fehlen historische Zahlen je Kategorie, das Gerätebudget und ein Instruments-Trace. Aus diesen Zahlen lassen sich weder die Anzahl unterschiedlicher UIKit-Zustellungen noch Speicheranteile einzelner NPCs oder Stadtteile ableiten. Jede Spielansicht registrierte einen Observer. Der alte Handler schrieb pro Callback den ganzen Diagnosepuffer und gab sofort die Slots möglicherweise noch laufender Mesharbeit frei. Der Display-Link hielt die Zielansicht bis zur Invalidierung fest. Das waren konkrete Verstärker für redundante Arbeit und Ressourcenbindung.

Ein prozessweiter Observer zählt Zustellungen und hält Spielansichten schwach. Der Bericht bündelt Warnungen über zwei Sekunden und schreibt beim Export ausstehende Warnungen. Ein abrupter Prozessabbruch kann die letzte Gruppe kosten. Ein schwaches Display-Link-Ziel unterbricht die frühere Bindung. Die damals verwendete Historie mit 96 Einträgen enthielt phys_footprint aus TASK_VM_INFO in MiB, den höchsten gemessenen Wert, aktive Schleifen, Observer und ausstehende Timer, Entity-Gruppen, Bodenkörper, bewegliche Akteure, Fahrzeug-Constraints, übrige statische Meshkörper, NPCs und Grundstücke. Messwerte während der Fahrt werden alle zehn Sekunden erfasst. Physischer Footprint ist ein Prozesswert. Die Attribution geteilter Meshes, Materialien und Metal-Ressourcen erfordert Instruments.

Fassaden teilen Fenster- und Gesimsgeometrie je Gebäudetyp. Entfernte Grundstücke wechseln über eine einfache Silhouette zur entladenen Ansicht. Eingangs- und Ausgangsmarker, Belohnungszuordnung und Kollisionskörper hängen am logischen Grundstück. Eine Warnung verlängert die reduzierte Qualität um 30 Sekunden. Neue Grundstücke, zusätzliche Verkehrserzeugung und Rauch pausieren. Entfernte unbeteiligte Autos und ungenutzte Vorlagen werden freigegeben. Eigene, validierte AR-Geometriekopien bleiben bis zur Verarbeitung auf der seriellen Jolt-Queue begrenzt. Normal sind zwei Aufträge gleichzeitig zulässig, bei Speicherdruck einer. Veraltete Aufträge können ihren Slot erst nach Abschluss freigeben.

Bei einem ungültigen Renngegnerzustand enthält die erste fehlerhafte Operation die Fahrzeug-ID. Der betroffene Gegner kann einmal pro Rennen an seiner letzten gültigen horizontalen Position auf kartiertem Boden neu aufgebaut werden. Die Renn-KI prüft bei kreuzenden Fahrwegen die engste Annäherung im Vorschaufenster. Unter Speicherdruck sinkt die Frequenz der Wegberechnung für das Klassement. Das aktive Tor bleibt sichtbar. Das beidseitige Zielflaggenmuster verwendet ein gemeinsames Mesh für die schwarzen Felder. Nicht benötigte Torvarianten und Schlussfunken können freigegeben werden.

**Automatisierte Prüfung unter Windows.** 229 Flutter-Tests bestanden. Flutter Analyze meldete 30 bestehende Deprecation-Hinweise. Die Ruby-Suite bestand 28 Tests mit 254 Assertions und führt auch die kompilierten C/C++-Prüfungen für Reifen und Aufrichthilfe aus. Der isolierte Jolt-Test hielt das Fahrzeug ohne Eingabe 120 Schritte auf dem Dach und prüfte die Aufrichtung mit Lenken und Gas. Ein separater Jolt-Stresstest übte 108.000 Schritte mit fünf Fahrzeugen und wiederholten Fahrzeugabbau. Beide Programme laufen außerhalb der iOS-Bridge. Die Swift-Dateien wurden auf Syntax geprüft. Die nativen XCTest-Fälle umfassen unter anderem Warnungsserien, Observer, bodenlose Offroad-Fahrt, unterbrochene Zeitschritte, ungültige Räder und Quaternionen, Wiederaufbau, Grundstücksabbau, Rennwiederholungen sowie gleichzeitige Geometrie- und Physikarbeit.

**Offene Abnahme auf Apple-Hardware**

1. Runner samt RunnerTests mit Xcode bauen, XCTest ausführen und dann denselben Commit als Release auf einem iPhone mit LiDAR testen. Modell, iOS-Version und Build mit dem Diagnoseexport festhalten.
2. Mindestens 30 Minuten fahren. Mit Instruments (Allocations, VM Tracker, Metal) Platzierung, weitere Stadtteile, freien Verkehr, Rennstart und Rennende markieren. Nach zehn Rennen und mehrfacher Neuerstellung zu demselben Standort zurückkehren. Footprint, Peak, Entity-Gruppen, Body-/Constraint-Zahlen und verbleibende Meshaufträge vergleichen.
3. Einzelne und wiederholte Speicherwarnungen auslösen. Bei mehreren geöffneten und geschlossenen Spielansichten Registrierungen, Zustellungen und Freigabe überprüfen. Eine künstliche Warnung prüft den Handler. Für die reale Druckursache zusätzlich Geräteprotokolle und gegebenenfalls Jetsam-Bericht sichern.
4. Expedition Beast springen, mit Flügeln gleiten, seitlich und auf dem Dach landen lassen und mit Eingabe aufrichten. Tracking und App während Platzierung, Countdown und Fahrt unterbrechen. Auf vier Radzustände bei null Kontakten, verwertbare Fehlerdaten, sichere Wiederaufnahme und Kollisionsabdeckung achten.
5. Alle fünf Geschäfte nach Entladen und Rückkehr betreten, NPCs übernehmen, mehrfach durch dieselben Tore fahren und beide Seiten des Zieltores prüfen. Die sichtbare Qualität der Fernstufe und die Häufigkeit neu geladener Geometrie mit dem TestFlight-Build vergleichen.
