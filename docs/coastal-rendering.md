# Coastal rendering

The driving view keeps the camera feed, tracking, hit tests and Jolt poses. One warm directional light belongs to the player anchor. The existing pressure window and Low Power Mode disable it. The game uses the same vehicles for driving and showroom inspection.

## Asset build

The project bundles the RallyAssets folder. The offline pass uses Python, usd-core and Pillow. It expects original Sculta palette exports. It deliberately skips already textured packages, so regenerate pristine models before changing the recipe. No app dependency is required.

1. Run `python ios/scripts/bake_coastal.py` after exporting cars, streets, shops and houses. The pass unwraps indexed surface islands onto padded atlas tiles. Scratch, dust, paint loss and oil patterns are seeded by swatch. Diffuse color uses sRGB. Normal, metalness and roughness use raw data. The same recipe covers the separate damage states and shards. Narrow facets and curved islands can show stretching.
2. Run `python ios/scripts/build_coastal_bay.py` for the separate one-mesh workshop. This regenerates its source geometry before the material pass. The workshop uses a larger atlas and emissive window, monitors and rings.
3. Run `python ios/scripts/check_coastal.py 3b0ed92` from the repository root to verify USD packages, linked textures, UV ranges and geometry against the original revision. Omit the revision to check just the current packages. Use a matching baseline after intentional geometry changes.

## Showroom

The rotating vehicle sits at tyre height above a static service deck. A low warm key casts directional shadows. Cyan fill and emissive surfaces approximate bounced light. This is raster lighting, without ray-traced global illumination. The window is an authored view. A non-interactive UIKit gradient adds warm and cool edge tones above the standard RealityKit output. TestFlight build 20261227081336 trapped during post-process registration in the showroom. Keep the renderer free of custom callbacks in all power modes.


## Acceptance on iPhone

Build the Runner scheme with Metal validation enabled. Open and close the showroom repeatedly, rotate each vehicle, inspect wheel contact, paint seams, deck reflections and neon clipping. Toggle Reduce Motion and Low Power Mode. Look for an empty or discolored drawable.

In AR, inspect a close street, damaged vehicles, police lights, a fracture, cash and mission rings under bright and dim light. Check fine detail at oblique angles, color bleeding at distance and legibility of the existing HUD. Compare frame times, texture residency and physical memory with the same route on the previous build. Repeat after a simulated memory warning. No device performance or visual acceptance is implied by USD validation.

## Digital world · Miami 1976

![Godot coastal road running in Compatibility mode](miami-coast.png)

The Godot coast and scanned streets use a striped sunset, ink contours, halftone dots and a warm directional key with blended shadow splits. Palm crowns share one curved mesh per city. The living room keeps its own daylight, wet-road effects stay outdoors and a skyline fills the window. The imported bodywork keeps its AR geometry. Wheel, upholstery and palm meshes have more subdivisions without matching increases to collision complexity.

Run `python3 tools/miami_maps.py` with NumPy and Pillow to regenerate the two seamless 512 px textures. The fixed seed keeps the noise stable across builds. The surface map stores cavity occlusion, roughness and atmospheric noise in RGB. The tangent-space normal map uses the same height field. Imported meshes with normal maps generate tangents once when their cached mesh is built.

WebGL and Mobile integrate six fog samples along the depth-limited view ray. Forward+ selects native volumetric fog and SSAO. WebGL uses material AO and a car contact approximation. The reflection camera shares the existing world and omits layer 20 to avoid feedback. The road assumes a flat plane at y=0. Its 320 px wide reflection updates every third frame and pauses under sustained slow frames. Fast turns can briefly show outdated reflections.

Run the eight Godot checks in `ios/scripts/build_world.sh` before export. For visual QA use the Compatibility renderer, then check the WKWebView export on an iPhone. Inspect the car contact at the window, portal arrival, sky gradients and mirror alignment in turns. Measure GPU frame cost and memory on the device. Headless checks do not compile GPU programs or measure WebGL performance.
