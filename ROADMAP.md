# Room Ralley Grand Prix V3

Integration branch feature/grand-prix-v3 combines PR 145 (bdabb74) with main (f1a47f8).
The default remains legacy until the race path is ready. Remove the roomRalley.grandPrix.v3 preference for rollback. Never migrate legacy scores into championship points.

1. Swift campaign, slots, scoring and mission chains implemented. Connect to garage and AR director.
2. Keyframe checks implemented. Extend native room atlas with privacy, depth and motion checks and bounded mesh snapshots.
3. Planner and geometry tests passed. Persist circuits off the main thread and integrate Godot.
4. Implement six-car Godot sessions, AI, controls and finish.
5. Add pickups, counters, cooldowns and gap-dependent selection.
6. Bake surfaces and coastal lighting within Web limits.
7. Wire portal, results, AR return and podium.
8. Run regression, stress and device checks, then one PR and one TestFlight build.
