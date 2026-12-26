# Coastal rendering

The driving view keeps the camera feed, tracking, hit tests and Jolt poses. One warm directional light belongs to the player anchor. The existing pressure window and Low Power Mode disable it. The game uses the same vehicles for driving and showroom inspection.

## Asset build

The project bundles the RallyAssets folder. The offline pass uses Python, usd-core and Pillow. It expects original Sculta palette exports. It deliberately skips already textured packages, so regenerate pristine models before changing the recipe. No app dependency is required.

1. Run `python ios/scripts/bake_coastal.py` after exporting cars, streets, shops and houses. The pass unwraps indexed surface islands onto padded atlas tiles. Scratch, dust, paint loss and oil patterns are seeded by swatch. Diffuse color uses sRGB. Normal, metalness and roughness use raw data. The same recipe covers the separate damage states and shards. Narrow facets and curved islands can show stretching.
2. Run `python ios/scripts/build_coastal_bay.py` for the separate one-mesh workshop. This regenerates its source geometry before the material pass. The workshop uses a larger atlas and emissive window, monitors and rings.
3. Run `python ios/scripts/check_coastal.py 3b0ed92` from the repository root to verify USD packages, linked textures, UV ranges and geometry against the original revision. Omit the revision to check just the current packages. Use a matching baseline after intentional geometry changes.

## Showroom

The rotating vehicle sits at tyre height above a static service deck. A low warm key casts directional shadows. Cyan fill and emissive surfaces approximate bounced light. This is raster lighting, without ray-traced global illumination. The window is an authored view. The showroom Metal pass uses bright samples for bloom and screen-space light shafts. It adds drifting dust, edge color separation and grain. Reduce Motion freezes animated effects. Low Power Mode and serious or critical thermal states bypass the effects. If pipeline creation fails, RealityKit retains its standard output.

## Acceptance on iPhone

Build the Runner scheme with Metal validation enabled. Verify the default library contains `rallyShowroomFinish`, including in the archive. Open and close the showroom repeatedly, rotate each vehicle, inspect wheel contact, paint seams, deck reflections and neon clipping. Toggle Reduce Motion and Low Power Mode. Look for an empty or discolored drawable.

In AR, inspect a close street, damaged vehicles, police lights, a fracture, cash and mission rings under bright and dim light. Check fine detail at oblique angles, color bleeding at distance and legibility of the existing HUD. Compare frame times, texture residency and physical memory with the same route on the previous build. Repeat after a simulated memory warning. No device performance or visual acceptance is implied by USD validation.
