# Gold Valley Run — Arcade-Racing integration

The supplied source project is preserved under `GoldValleyRun/SourceProject/`. Its original project settings are stored as `project.goldvalley.godot`: a nested `project.godot` makes Godot skip the entire directory while scanning the Arcade-Racing root project.

## Scenes

Open the Arcade-Racing root project in Godot 4.8, allow imports to finish, then open:

- `GoldValleyRun/GoldValleyPreviewStage.tscn` — placed canyon environment with preview lighting and camera.
- `GoldValleyRun/GoldValleyCollisionPreview.tscn` — visual inspection of the source collision mesh.
- `GoldValleyRun/GoldValleyRoute.tscn` — route-only scene with the Path3D and route markers.
- `GoldValleyRun/GoldValleyRaceTrack.tscn` — composite track scene containing the environment, static collision, centreline and race markers. This is the scene used by the isolated gameplay test.

The environment preview instantiates 13 YMAP placements and imports 108 visual mesh instances. Two missing base-game billboard structures and two promotional overlays are intentionally not part of the canyon environment.

## Physics collision

`GoldValleyRun/GoldValleyCollisionBody.tscn` is generated from `SourceProject/godot_glb/gvr_collision.glb` and validated in Godot 4.8.

- Root: `RoadSurface_StaticBody`, collision layer 1.
- 22 `ConcavePolygonShape3D` children.
- Back-face collision enabled on every shape.
- First child: `CollisionShape`, matching the current race loader contract.
- Total collision geometry: 168,355 triangles.

The generated collision scene is approximately 16.1 MB. To regenerate it manually, run `tools/build_gold_valley_collision.gd` from the Godot Script Editor (**File → Run**). The automated workflow also regenerates and commits it after successful validation.

## Route

`GoldValleyRouteData.json` contains 581 centreline points derived from the imported road/pavement mesh geometry, with height interpolated from the source road triangles.

- Godot baked 3D centreline length: 5,829.28 m.
- RaceStart is 249.73 m from the geometric route origin, on the first collision-aligned road section.
- RaceStart is 0.8 m above the road surface to allow both vehicle suspension setups to settle.
- Timed race distance from RaceStart to RaceFinish: 5,579.53 m.
- 10 ordered checkpoints.
- The NFS Carbon guide reference is 3.4 miles (5,471.77 m). A candidate uniform scale of 0.980686 would match that reference, but it has **not** been applied.

The first approximately 200 m of the visible road does not have collision aligned with its visual surface. The timed start therefore uses the first confirmed collision-backed section rather than spawning a car on the mismatched lead-in.

## Gameplay validation

Dedicated Godot 4.8 workflow [52276835959](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52276835959) completed successfully.

Both vehicles passed the isolated Gold Valley gameplay startup test:

- RX-7: 4 wheel contacts, stable spawn, 30.6 km/h after the short acceleration test.
- Challenger: 4 wheel contacts, stable spawn, 25.4 km/h after the short acceleration test.
- Both: camera, HUD, audio, pause/resume, timer and finish trigger passed.

The test validates startup and a short acceleration, not a continuous full-route drive. Visual review in the desktop renderer and the full 5.58 km drive are still outstanding.

## Existing game safety

`game/scripts/game/race.gd` now supports a configurable `track_scene_path`. Its default remains the existing Canyon03 candidate. `game/scenes/gold_valley_race_test.tscn` overrides that path for the isolated Gold Valley test.

Canyon03 remains untouched and remains the active race route. Do not switch the default race scene or remove Canyon03 until Gold Valley passes the full-route drive and final visual review.

See `docs/resources/gold_valley_run_integration_audit.md`, `docs/resources/gold_valley_run_staging_status.md` and `GoldValleyGeometryInventory.json`.
