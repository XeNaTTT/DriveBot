# Economy and Personal Garage

## Architecture

The Phase 4 Flutter economy is feature-driven under
`lib/features/garage`:

- `domain/rally_economy.dart` owns wallet and reward transactions.
- `domain/rally_garage.dart` owns capacity, sale protection and repair rules.
- `domain/owned_vehicle.dart` is the UI-agnostic persistent vehicle record.
- `domain/vehicle_profile.dart` contains the dealer catalogue.
- `data/rally_garage_repository.dart` uses version 4 local SharedPreferences data.
- `presentation/rally_garage_workshop.dart` provides the landscape workshop.

The native AR view continues to own Jolt and RealityKit. Native
`RallyInventory` persists starter/current cash locally. Jolt profiles accept
bounded tuning suffixes so engine, turbo, suspension and tyre settings can affect
the native torque, grip and suspension parameters instead of changing labels
only.

## Persistence

The garage snapshot is stored locally under
`room_rallye.garage.economy.v4`. It contains schema version, wallet balance,
bounded transaction history, owned vehicles, garage capacity, active vehicle and
once-paid reward IDs.

Native cash uses `room_rallye.native.cash.v1`. Missing or invalid legacy data
migrates to 1500 dollars and one compact starter vehicle.

## Reward integration

The reward system exposes exact once-only reward IDs. Race, stunt, police escape
and building discovery callers should supply stable IDs derived from session,
combo, pursuit and world/building identifiers. A reward is never credited twice
for the same ID.

## Native tuning

Example Jolt profile:

`sport|engine=3|turbo|sport-suspension|sport-tires`

Supported modifiers are `engine=1`, `engine=2`, `engine=3`, `turbo`,
`sport-suspension`, `rally-suspension`, `offroad-suspension`,
`sport-tires`, `drift-tires` and `offroad-tires`. Torque and pace are capped
inside the native profile parser.
