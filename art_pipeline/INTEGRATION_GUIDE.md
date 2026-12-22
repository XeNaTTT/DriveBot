# Phase 5 Asset Integration Guide

All Phase 5 assets are isolated under `art_pipeline/`. No current application
integration is included.

## Vehicle convention

Source assets use Sculta millimetres and Z-up. Exported source uses front -Y.
Before RealityKit integration, the body and wheel hierarchy must be validated
against the existing local +Z front convention. Do not integrate a new asset
until all four wheel pivots are named and tested with Jolt's four wheel
matrices.

## Wheel pivots

Use these exact names for future integration:

- `wheel_front_right`
- `wheel_front_left`
- `wheel_rear_right`
- `wheel_rear_left`

Optional tuning variants must remain children or descendants of these stable
pivots.

## Material names

The intended shared material names are:

- `palm_turquoise_paint`
- `sand_tan_paint`
- `sunset_cream_paint`
- `sunset_orange_paint`
- `leather_cream`
- `chrome`
- `dark_trim`
- `glass`
- `headlamp`
- `tail_lamp`
- `tire`

These names are reserved for future asset packages; they do not modify the
existing app materials.

## Generated files

| Asset | GLB | Preview | Audited triangles |
|---|---|---|---:|
| Palm Cruiser | `vehicles/palm_cruiser.glb` | `previews/palm_cruiser_preview.png` | 2384 |
| Desert King | `vehicles/desert_king.glb` | `previews/desert_king_preview.png` | 2676 |
| Sunset Van | `vehicles/sunset_van.glb` | `previews/sunset_van_preview.png` | 1448 |
| Ocean Breeze Hotel | `buildings/ocean_breeze_hotel.glb` | `previews/ocean_breeze_hotel_preview.png` | 564 |
| Rally Customs | `buildings/rally_customs.glb` | `previews/rally_customs_preview.png` | 1184 |
| Sunset Gas | `buildings/sunset_gas.glb` | `previews/sunset_gas_preview.png` | 696 |

All generated GLBs contain no external image textures. The current exports are
working-detail meshes rather than fully separate LOD0/LOD1/LOD2 packages.

## Entrances and interaction points

- Ocean Breeze Hotel: `interaction_entrance` at the main front entrance.
- Rally Customs: `entrance_marker` across the roller-door approach.
- Sunset Gas: `entrance_marker` at the shop forecourt.

## Collider suggestions

- Use one low-poly building box plus removable door and pump colliders.
- Keep vehicle doors, mirrors, roof fixtures and neon signs outside the Jolt
  chassis collider.
- Preserve each wheel pivot outside the chassis damage shell.
