# Room Ralley Grand Prix V3

Integration branch feature/grand-prix-v3 combines PR 145 (bdabb74) with main (f1a47f8).
The default remains legacy until the race path is ready. Remove the roomRalley.grandPrix.v3 preference for rollback. Never migrate legacy scores into championship points.

1. Swift campaign, slots, scoring and mission chains implemented. Connect to garage and AR director.
2. Keyframe checks implemented. Extend native room atlas with privacy, depth and motion checks and bounded mesh snapshots.
3. Planner and geometry tests passed. Persist circuits off the main thread and integrate Godot.
4. Six-car simulation running. Connect scene, controls and results.
5. Effects and gap selection implemented. Connect HUD and visuals.
6. Basic coastal scene implemented. Integrate room surfaces and tune lighting.
7. Racing HUD implemented. Wire portal, results, AR return and podium.
8. Run regression, stress and device checks, then one PR and one TestFlight build.
