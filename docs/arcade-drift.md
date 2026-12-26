# Arcade drift

Hold throttle and DRIFT while steering. Release DRIFT while still accelerating.
At 60 Hz the native tire controller earns blue, orange and purple tiers after
42, 90 and 150 qualifying ticks. The speed limits increase by 10, 20 and 30%
for 42, 72 and 108 ticks. NOS takes priority. The two bonuses never stack.
The legacy handbrake input now requests progressive rear lateral grip reduction.
Set ENABLE_ARCADE_DRIFT=0 when compiling DriveBotJolt to restore legacy braking.
Rebuild the native framework together with Runner after changing the bridge.

Run the portable test from the repository root with
`c++ -std=c++17 test/rally_tires_test.cpp -o /tmp/rr-tires && /tmp/rr-tires`.
Run the existing Jolt chassis suite for the 75% speed check in both directions.
On iPhone check simultaneous touches, both steering directions, countersteer,
tier colors, smoke, tracks, haptics, release with throttle, NOS, jumps,
wall contact, pause and respawn. Verify that NPC braking remains unchanged.
The controller is portable C++ and requires an adapter for future Godot use.
