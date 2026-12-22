# Gameplay Physics V3

Baseline bcf3355, clean worktree, Native Game Core V2. No Room-Rally-Physik.patch found. The reported vector comparison was already corrected component by component. Keep the extents explicitly typed. Swift parsing on Windows does not verify Apple SDK types.

Jolt runs serial fixed 60 Hz with up to four substeps. Race opponents already use dynamic constraints. Street traffic used MoveKinematic and independently wrote RealityKit poses. The contact listener sampled centre velocities only for the player. Floor-classified triangles were skipped and all horizontal planes could become solid rectangles. At 100% damage the frame returned before walking and the app disabled interaction. None of these observations proves the cause of the historical CoreRE or mesh crashes. Retain owned mesh snapshots, MainActor publication and the persistent diagnostic ring.
