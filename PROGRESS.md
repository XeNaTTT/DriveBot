# Integration

Flutter SavedWorlds delegates slots to Swift RRSlots. ArRacingView runs RealityKit, Jolt, story and portal. RallyRoomAtlas exports local geometry to RallyDigitalView and Godot Web. PR 145 adds slot isolation, story and shared models. Main adds takeover, surface patches and storefronts. Merged both on a separate branch. The knife uses shoulder pivots alongside the animated driver and needs visual verification.

Godot 4.7.2 headless passed contract, controls, drive, living_room, missions, pause, portal, room_boundary_test, room_vehicles, salvage and story. gameplay failed in-place takeover at the PR parking bays. Switching to main bays with clearance checks passed gameplay, room_vehicles, salvage and living_room. view requires a rendering display.

# Phase 1

GrandPrixCampaign.swift implements separate mission and build states, race identity, ranking and unlocks. GrandPrixController.swift writes per-slot JSON atomically with file protection. Both are in Runner.xcodeproj. tools/grand_prix/campaign.swift passed on Swift 6.1.2 Linux with four races, crash restart, DNF, duplicate prevention, records and championship reset. Run with swiftc ios/Runner/{GrandPrixCampaign,GrandPrixController,TrackGenerationPipeline}.swift tools/grand_prix/campaign.swift -o /tmp/gptest then /tmp/gptest.

Not connected to the active game yet. iOS SDK, physical AR testing and Flutter checks pending. No TestFlight build requested.
Godot visuals passed. view timed out awaiting frame_post_draw in headless mode.

# Phase 2, keyframe selection

RoomCaptureService.swift, RallyRoomAtlas.swift, ArRacingView.swift and Runner.xcodeproj add opt-in motion, exposure, sharpness and depth checks before perspective correction. Vertical patches are skipped in GP mode to reduce screen capture. Segmentation is checked when available. Existing RallyMeshSnapshot already copies and validates vertices, indices and classifications synchronously. RallyScanGuide already toggles native scene understanding. Swift syntax parsing passed. No device claim. Remaining work includes scan deletion, mesh-derived racing surfaces and performance measurements.

# Phase 3, planning

TrackGenerationPipeline.swift reconstructs a connected floor component, smooths a polar room envelope, ranks six candidates and marks unsupported segments for virtual decking. TrackValidator checks the closed seam, length, grade, turning clearance and nonlocal spacing. tools/grand_prix/tracks.swift passed 400 deterministic layouts including reversed input order, connected rooms, sparse floors and malformed input after correcting the scale bound for 2x2 cells. These are geometric tests only. Physical road, portal gating, persistence and Web loading remain.

# Phase 4, race simulation

godot/scripts/gp/circuit.gd decodes bounded JSON coordinates and samples arc distance. race_session.gd simulates staggered starts, laps, lane control, slipstream, jumps, drift and contacts. tools/grand_prix/stress.sh feeds Swift fixtures to godot/tests/grand_prix.gd. Initial JSON round type mismatch corrected. First 200 courses reached the finish. Scene and controls pending. This uses constrained arcade motion along the course, not full rigid-body driving.

# Phase 5, effects

items.gd and race_session.gd add timed zones, two slots, roulette, eleven effects, towing and gap weights. gp_items.gd passed activation, cooldown, cleanup, shield and distribution checks. NPC stress rerun started. Visual feedback, toll wallet settlement and balance tuning pending.

# Phases 6–7, Godot scene

game.gd and scan_world.gd route GP payloads to race_director.gd, track_view.gd and race_hud.gd. Procedural deck, rails, coloured sky, lamps, existing cars, buildings, touch controls and map added. Both stress runs finished 2400/2400, slowest 136.86 s without items and 139.01 s with items. gp_scene.gd exposed missing House_ prefixes and unused legacy nodes. After correcting both, startup, acceleration and node release passed without reported errors or leaks. No display or device review yet. Native bridge and standings pending.

# Phase 7, native integration

GrandPrixWorld.swift connects the selected vehicle and slot, sequential booth and driving objectives, background planner, protected descriptor, Web payload and return. ArRacingView.swift gates legacy missions and portal. RallyDigitalView.swift routes start/finish and sends the authoritative standings to race_director.gd. GrandPrixCampaign now defaults on, with explicit false for legacy. Swift sources parse on Linux and the campaign test passes. Godot 4.6.3 controls, drive, missions, GP scene and item tests passed after fixing lazy legacy HUD initialization. iOS SDK compilation, device tests, advanced presentation and race tuning pending. Objective counts within a mission currently restart after interruption.

# Phase 2 and 6 follow-up

ArRacingView now limits room archives to 256 MiB per slot and offers deletion of the selected archive, its digital world and associated track files. RoomCaptureService and RallyRoomAtlas create optional 8×8 colour swatches for observed furniture. GrandPrixWorld and TrackGenerationPipeline preserve landmark dimensions, pose, tint and room ID. track_view.gd furnishes the course with simplified solids and the measured palette. gp_scene passed with a textured table under Godot 4.6.3. Surface placement and deletion still require device verification.

# Phase 8, regression checkpoint

GrandPrixCampaign and GrandPrixWorld persist intermediate objective counts. tools/grand_prix/campaign.swift passed restart during each objective. Flutter 3.44.0 analyze clean, 221 tests passed after platform cleanup in world_menu_test.dart. Godot 4.6.3 passed contract, controls, drive, gameplay, living_room, missions, pause, portal, room_boundary_test, room_vehicles, salvage, story, visuals, gp_scene and gp_items with fixed FPS. Local Web release exported and tools/package_world.py succeeded (37,700,666 bytes WASM, 26,278,908 bytes PCK). Display capture, iOS type checking and physical device validation remain open.

# Phase 3 follow-up

RallyMeshSnapshot now samples classified floor triangles using their world normals during the existing bounded mesh decode. ArRacingView hands the atlas at most 48 patches of 256 cells. GrandPrixWorld merges these with plane observations, reports actual component/candidate/save progress, and replans after meaningful coverage growth. TrackGenerationPipeline still passes 400 deterministic fixtures. Swift syntax checked, no iOS runtime validation.

# Phases 4–7 follow-up

Blender 4.3.2 generated the original GrandPrixPalm.glb from art_pipeline/scripts/gp_palm.py. track_view, race_director, race_hud and race_session now include start camera, gantry, tunnel, service-lane split, turn-dependent lane distance, offroad drag, airborne rollover and safe recovery, damage variants, effect timers and trails. Godot 4.6.3 under Xvfb rendered the starting field and completed tests/view.gd. Scene smoke passed after the course changes. The roadway remains a constrained ribbon and the split uses lanes of that ribbon.

# Phase 7 and 8, bridge and presentation

GrandPrixController.swift now owns the JSON contract, validated transitions, award callback and summary. GrandPrixWorld delegates to it. tools/grand_prix/bridge.sh drives the actual Swift store and Godot director with local files in place of WKWebView. All four races returned results, credits fired once per race and replayed finishes were rejected. The director, track view and HUD add paint rewards, position feedback, haptics and animated standings with podium. Xvfb rendered the podium. Final dynamics stress with Godot 4.6.3 finished 2400/2400 in at most 145.42 s. Flutter 3.50.1 passed all 221 tests with 28 informational Material deprecations. Ruby integration tests passed 31 cases and 410 assertions including C/C++ helpers. No signed iOS or real AR run.

# Garage and local release verification

SavedWorlds, ArRacingScreen, WorldMenu and RallyDigitalView query the active local championship and display its race and points. Slot changes refresh the garage. Legacy digital destinations are hidden in GP mode. GrandPrixCampaign supports garage vehicle selection. RallyDistrict unlocks city content after the first driving task. AR preserves the original room archive separately from the small racing payload. Added garage refresh and tie-break tests.

Flutter 3.50.1 passed all 222 tests. Analyzer passed with the repository option --no-fatal-infos and 28 informational deprecations. Both Ruby suites passed again. Swift syntax parsing passed across Runner and the standalone Swift campaign tests passed. A clean archive of the race project passed 15 headless checks and offline release packaging with Godot 4.6.3. Tested race duration with held accelerator was 143–182 seconds on the bridge fixture. No physical device or ARKit performance claim.

Remaining deviations include lane-constrained racing, simplified silhouettes and 8×8 colour swatches, schematic item and mission visuals, limited route forks and no measured iPhone thermal or frame-rate results. Recheck interruptions, scan deletion, vehicle collisions, steering and return to AR on the signed device build. No automatic merge.
