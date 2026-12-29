# Godot 4.8 validation

The CI validation sequence uses the project editor import mode before running scene tests. This is important because runtime checks load imported DAE and GLB resources from the Godot cache. The vehicle physics smoke test runs against the replacement arcade model: four raycast suspension points, a compact tyre-force curve and the shared RWD/AWD/FWD driven-wheel list. The previous Magic Formula, Rear Grip Assist, Yaw Assist and anti-roll force path are no longer active.

## Existing Canyon03 tests

- `vehicle_physics_smoke_test.gd` checks both vehicle profiles on flat ground and the RX-7 on the canyon start surface.
- `gameplay_startup_test.tscn` runs the default race scene twice, once for each vehicle, and checks road contact, four wheel pivots, chase camera, HUD, procedural audio playback, acceleration, pause/resume and finish-trigger behavior.
- The default race scene still points at the Canyon03 candidate. Canyon03 remains the active route.

## Gold Valley Run isolated tests

- `GoldValleyRun/GoldValleyRaceTrack.tscn` is the composite environment, collision, centreline and marker scene.
- `game/scenes/gold_valley_race_test.tscn` inherits the normal race scene but overrides `track_scene_path` to Gold Valley. It does not change the default race scene.
- `game/scenes/testing/gold_valley_gameplay_startup_test.tscn` runs the same startup test against Gold Valley for both RX-7 and Challenger.
- `tools/validate_gold_valley_route.gd` checks the route curve, 10 checkpoints, start/finish markers, collision body contract and raycasts at three route positions plus the start/finish markers.
- `tools/build_gold_valley_route.py` extracts the candidate road centreline from the material-separated source geometry; `tools/build_gold_valley_route.gd` creates the Godot Path3D and markers.

Dedicated Gold Valley workflow [52276835959](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52276835959) passed. Both vehicles spawned with four wheel contacts, accelerated and triggered the finish, timer, pause, HUD and audio checks.

## Not yet covered

CI does not simulate a continuous full-route drive. The complete drive, high-speed road-edge/collision review and visual review in the normal desktop renderer are still required before switching the active race scene.
