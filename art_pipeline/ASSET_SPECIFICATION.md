# Room Rallye Phase 5 Asset Specification

## Source of truth

This specification records only measurements and conventions observed in the
existing repository. It does not alter gameplay, physics or integration code.

## Coordinate and scale conventions

- Existing miniature vehicles are normalized and then uniformly scaled to a
  nominal 65 mm overall vehicle length by `RallyScale.metres(6.5)`.
- The existing player renderer expects the visual model's longitudinal extent
  on local Z and +Z toward the front.
- Existing Jolt wheel axle centers are at approximately:
  - front right: `[+23%, -13%, +33%]`
  - front left: `[-23%, -13%, +33%]`
  - rear right: `[+23%, -13%, -33%]`
  - rear left: `[-23%, -13%, -33%]`
  of a normalized model length.
- Existing vehicle visual code names four wheels
  `front right`, `front left`, `rear right`, and `rear left`.
- Existing street traffic scales three models by 35, 39 or 43 mm.
- Jolt axle radii and suspension remain in SI metres and must not be inferred
  from this art pipeline.
- Sculta uses Z-up and millimetres in this pipeline. Exported vehicle source
  follows the repository convention of front -Y in source, with the integration
  remap to front +Z documented before RealityKit use.

## Existing asset structure

- Player vehicle bodies use detached named parts such as `intact`, `dented`,
  `wreck`, `hood`, and `bumper`.
- `RallyVehicleVisual.withWheels` creates and names the four wheel pivots.
- RealityKit receives separate wheel entities and Jolt publishes wheel matrices.
- The app reuses model assets across profiles and supports temporary NOS and
  wing entities without replacing permanent body parts.

## Damage and tuning preparation

New assets must reserve names rather than changing pivot hierarchy:

- `body_paint`
- `hood`
- `front_bumper`
- `rear_bumper`
- `windshield`
- `side_glass`
- `headlights`
- `tail_lights`
- `interior`
- `wheel_*`
- `wheel_front_right`, `wheel_front_left`, `wheel_rear_right`,
  `wheel_rear_left`
- `roof_rack`, `spoiler`, `side_skirts`, `bull_bar`, `underglow`

Assets must leave each wheel pivot attached to a stable parent and must not
scale wheel pivots when shell damage is applied.

## Performance budgets

The repository does not provide measured triangle budgets for the new assets.
The following values are working targets from the request:

| Asset class | LOD0 | LOD1 | LOD2 |
|---|---:|---:|---:|
| Vehicle | 20k–40k | 5k–12k | 1k–3k |
| Building | 8k–20k | 2k–5k | 500–1.5k |

Textures should default to 1024 x 1024 or smaller. Transparent windows and
neon materials must use only when required. Shared palette textures and
repeated materials are preferred over per-part texture duplication.

## Dimensions used for production

Palm Cruiser source body: 96 mm long x 46 mm wide x 32 mm high.
This is a 96 mm source-body measurement; the existing app uniformly normalizes
the full exported model to the nominal scene scale.

Desert King and Sunset Van dimensions remain production targets, not known
integration measurements, until their geometry is generated and inspected.
