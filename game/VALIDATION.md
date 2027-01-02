# Godot 4.8 validation

The `physics-lab` CI workflow imports the project with Godot 4.8, starts the main menu headlessly, runs the vehicle physics smoke test, and exports the Windows x64 build.

## Vehicle physics smoke test

`game/scripts/testing/vehicle_physics_smoke_test.gd` tests the currently available RX-7 profile on a flat test surface:

- four independent wheel contacts and wheel-load samples;
- static suspension support close to vehicle weight;
- configured chassis ground clearance;
- per-surface friction read from the contacted PhysicsMaterial;
- forward acceleration;
- service braking;
- reverse movement;
- zero wheel contacts and normal loads while airborne;
- finite vehicle position and velocity.

The smoke test is a technical regression check. It does not replace driving the vehicle in the actual game.

## Manual validation still required

- Complete driving route in the desktop build.
- Steering response at low and high speed.
- Gear changes and manual transmission input.
- Brake balance and handbrake behavior.
- Surface grip when the track uses different PhysicsMaterial friction values.
- Suspension response on real track geometry, bumps, jumps and landings.
- Visual review of wheel pivots, suspension travel, vehicle model and chase camera.

## Current vehicle scope

The current `physics-lab` vehicle factory exposes the Mazda RX-7 FD3S profile. The shared physics implementation is configuration-driven; additional vehicle profiles are not added as part of this implementation pass.

No separate drift component is included in the current implementation scope.
