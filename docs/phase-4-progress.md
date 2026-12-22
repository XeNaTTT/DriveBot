# Phase 4 - Economy, Garage and Vehicle Customization

## Section 1 - Bestandsaufnahme
- Examined the existing Flutter showroom, native AR race view, vehicle USDZ assets,
  Jolt chassis profiles and local persistence patterns.
- Existing vehicle profiles: compact, sport, offroad plus native convertible,
  sedan and pickup variants.
- Existing damage, inventory, stunt records and police reward interfaces are
  reusable. The phase implementation will preserve the native game loop and
  existing AR session.
- Worktree is clean before Phase 4 changes.

## Current implementation status
- Implemented: modular `RallyEconomy`, wallet and bounded 100-entry transaction
  history, once-only reward IDs, race/stunt/police/building reward interfaces,
  starter capital 1500 dollars and guarded negative balances.
- Implemented: versioned local garage persistence, owned vehicle records,
  starter vehicle, garage capacity migration and last-vehicle sale protection.
- Implemented: full-screen landscape RALLY CUSTOMS workshop entry from the
  existing showroom, vehicle summary, paint, wheels, suspension, tyres, engine
  stages, repair and dealer catalogue views.
- Implemented: native Jolt profile suffix support for engine stages, turbo,
  suspension and tyre physical modifiers.
- Implemented: native inventory starter capital 1500 and local cash persistence.
- Tests: focused Flutter economy/repository tests and showroom/workshop tests
  run. Flutter static analysis passed.

## Known limitations
- The Flutter dealer catalogue is currently a functional offer and configuration
  view; buying new ownership must be completed once the existing native vehicle
  selection channel carries persistent ownership IDs.
- A new automatically placed RALLY CUSTOMS AR building and garage door entry
  interaction remain native follow-up work. The existing AR session and district
  architecture are preserved; no second AR session was introduced.
- iOS RealityKit, Xcode and Jolt device verification cannot run in this Windows
  environment.
