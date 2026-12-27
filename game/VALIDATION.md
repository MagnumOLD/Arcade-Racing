# Godot 4.8 validation

The CI validation sequence uses the project editor import mode before running any scene tests. This is important because runtime checks load imported DAE and GLB resources from the Godot cache.

- `vehicle_physics_smoke_test.gd` checks both vehicle profiles on flat ground and the RX-7 on the canyon start surface.
- `gameplay_startup_test.tscn` runs the full race scene twice, once for each vehicle, and checks road contact, four wheel pivots, chase camera, HUD, procedural audio playback, and acceleration.
- The canyon candidate remains a reconstruction: prop transforms are sourced from the level JSON; the road and several large structures use documented geometric registration rather than verbatim transform records.

- CI does not simulate a full route drive. It checks route marker coverage, endpoint order, vehicle startup and finish-trigger behavior; the complete drive is a manual Windows-build test.
