# Room Rally AR

Room Rally turns a real room into a playful augmented-reality race track. Pick
one of three caravans, scan the room and steer by tilting the phone like a
wheel. Detected furniture becomes a virtual obstacle; impacts slow the caravan
and increase its visible damage value.

## MVP architecture

- `features/ar_racing/domain` contains UI-independent caravan and race state,
  including normalized forward progress and perspective scaling.
- `features/ar_racing/application` abstracts phone motion input behind
  `MotionSteeringService`; widget tests use the mock implementation.
- `features/ar_racing/presentation` contains the garage, model selection and AR
  race composition. A rear three-quarter vehicle view shrinks and travels toward
  the room's vanishing point as it accelerates. The race now uses ARKit world
  tracking on supported iOS hardware and a live rear-camera view on other
  devices, with a high-contrast fallback when no camera is available.
- The app opens directly in the garage. Worlds and records are available in the local game menu without an account.

The race uses real accelerometer tilt input on iOS and Android and integrates it
into the caravan's lateral track position. Large hold-to-drive brake and gas
pedals control speed independently. On supported iOS devices ARKit enables
classified scene reconstruction and displays the detected room mesh; devices
without scene-reconstruction support still use plane detection and the live
camera fallback. Physics-based mesh collisions and persistent vehicle
deformation remain represented by deterministic collision controls.

## Run

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Use a physical iOS or Android device for motion sensors. Detailed classified
room meshes require a scene-reconstruction-capable iOS device (typically LiDAR).

## Local code navigation with SpannerCG

[SpannerCG](https://github.com/cloudspannerecosystem/spannercg) is an optional
development tool. Run these commands from the DriveBot root with Node.js
22.16+ and npm. The first invocation downloads the pinned CLI. With no
Spanner backend configured, it builds a local SQLite graph in the ignored
`.spannercg/` directory. No Google Cloud account or Docker service is needed.
If you already have a shared backend configured, check `status` before
indexing. Both `index` and `sync` can publish graph data to that backend.

```sh
npx -y @google-cloud/spannercg@0.1.19 status
npx -y @google-cloud/spannercg@0.1.19 index --no-store-source
npx -y @google-cloud/spannercg@0.1.19 explore "RallyWorldPortal RallyRoomAtlas"
```

Refresh the graph after a pull or a branch switch with
`npx -y @google-cloud/spannercg@0.1.19 sync --no-store-source`.
The index is specific to this checkout. Repeat the initial index in a new clone.

Open a fresh Codex session at the repository root in a trusted checkout
to load the project MCP configuration from `.codex/config.toml`.
Ask `spannercg_explore` which Swift files use `RallyRoomAtlas`.
If your client ignores project MCP settings, the CLI works independently.
Swift and Dart references are inferred. Check native channel names and
WebKit messages in source. For GDScript use, for example,
`git grep -n 'scan.load_map' -- godot`.
