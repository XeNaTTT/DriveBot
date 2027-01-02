# Room Ralley Grand Prix V3

Integration branch feature/grand-prix-v3 combines PR 145 (bdabb74) with main (f1a47f8).
Grand Prix is enabled by default. Set the roomRalley.grandPrix.v3 preference to false for legacy mode. Never migrate legacy scores into championship points.

1. Swift campaign, slots, scoring and mission chains implemented. Connected to garage status, AR placement and booth.
2. Keyframe checks implemented. Bounded mesh snapshots, depth and motion checks included. Device privacy review pending.
3. Planner and geometry tests passed. Protected descriptors feed Godot. Mesh floor sampling and coverage replanning added.
4. Six-car simulation running. Scene, controls and results exercised through bridge harness.
5. Effects and gap selection implemented. HUD and effect visuals connected.
6. Basic coastal scene implemented. Furniture and small swatches connected. Tune lighting and verify placement on device.
7. Racing HUD implemented. Portal, results and AR return wired. Podium rendered under Xvfb.
8. Flutter, Swift domain, headless race stress and offline Web checks passed. Release review and physical device checks remain.
