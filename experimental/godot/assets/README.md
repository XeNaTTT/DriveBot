# Experimental Godot Assets

This directory intentionally does NOT duplicate existing binary `.usdz`, `.wav`, or `.png` assets from `ios/Runner/RallyAssets/`.

Use `experimental/godot/scripts/prepare_godot_assets.py` to copy compatible audio/texture files (`*.wav`, `tread.png`) and optional Sculta `.glb` exports into `experimental/godot/project/assets/` during manual experimental builds.

Classic production assets under `ios/Runner/RallyAssets/` remain strictly read-only.
