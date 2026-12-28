# Gold Valley Run — current staging status

**Updated:** 2026-12-28  
**Repository:** `MagnumOLD/Arcade-Racing`  
**Branch:** `resource-preparation`  
**Current branch HEAD:** `c443b890dfcd4b03dd1bc3dd4b8e0f5985f5bc42`

## Source project transfer

The complete supplied Gold Valley Run Godot source project is committed under `GoldValleyRun/SourceProject/`.

- 15 GLBs (14 visual models and 1 collision model).
- 94 PNG textures.
- Source reports, material inventory, collision inventory and placement manifest.
- Original source project settings preserved as `project.goldvalley.godot`.

The nested project settings filename was changed because Godot 4.8 skips nested folders containing another `project.godot` when scanning the Arcade-Racing root. With that file renamed, the root project successfully imports the Gold Valley GLBs.

## Godot 4.8 validation

Dedicated workflow run [52276835959](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52276835959) completed successfully.

- Root Arcade-Racing project import: PASS.
- Gold Valley environment scene load: PASS.
- Environment placements: 13.
- Visual mesh instances in placed environment: 108.
- Terrain mesh objects inventoried: 21.
- Visual GLB PackedScene loads: 13/13.
- Collision shapes generated: 22/22.
- Collision face vertices: 505,065 (168,355 triangles).
- Back-face collision enabled on every concave shape.
- Generated collision scene serialized and committed.
- Composite race scene `GoldValleyRaceTrack.tscn` built and loaded.
- Route centreline, markers and collision raycasts: PASS.
- Both vehicle gameplay startup tests: PASS.
- Preview and composite route scene headless launch: PASS.

## Route and collision

- `GoldValleyRouteData.json`: 581 route points.
- Baked 3D centreline length: 5,829.28 m.
- RaceStart offset from route geometry origin: 249.73 m.
- Timed RaceStart-to-RaceFinish distance: 5,579.53 m.
- RaceStart marker: 0.8 m above the road surface.
- Checkpoints: 10.
- Route raycasts at 10%, 50%, 90%: 3/3 hit, maximum height error 0.003 m.
- RaceStart collision height error: 0.798 m (the marker is intentionally elevated).
- RaceFinish collision height error: 0.004 m.

The first approximately 200 m of visible road does not have collision aligned with the visual surface. The race start is therefore placed at the first confirmed collision-backed road section.

NFS Carbon reference length is 3.4 miles (5,471.77 m). The candidate uniform scale to match the timed route length is 0.980686. It is not applied; additional landmarks are needed before changing global scale.

## Vehicle gameplay test

Both vehicles passed `game/scenes/testing/gold_valley_gameplay_startup_test.tscn`:

| Metric | RX-7 | Challenger |
|---|---:|---:|
| Wheel contacts after settling | 4 | 4 |
| Spawn height error | 0.375 m | 0.281 m |
| Vertical speed after settling | 0.036 m/s | 0.044 m/s |
| Speed after short acceleration | 30.6 km/h | 25.4 km/h |
| Finish trigger, timer, pause, HUD, audio, camera | PASS | PASS |

This test does not simulate a continuous full-route drive. High-speed collision behavior and a complete 5.58 km drive remain outstanding.

## Current scene and safety

`GoldValleyRun/GoldValleyRaceTrack.tscn` contains the environment, `RoadSurface_StaticBody`, `RoadCenterline` and `Route_Markers`.

`game/scripts/game/race.gd` now has an exported `track_scene_path`, but its default remains the existing Canyon03 candidate. The isolated test scene overrides it to Gold Valley.

Canyon03 remains intact and remains the active race route. No vehicle physics parameters were changed. Do not switch the default race scene or remove Canyon03 until the full-route drive and visual review pass.

## Remaining work

1. Inspect the composite track in the normal desktop renderer, including alpha/emissive behavior.
2. Run a continuous full-route drive with both vehicles.
3. Review high-speed collision and road-edge behavior.
4. Confirm scale against additional original NFS Carbon landmarks.
5. Only then switch the active race scene; preserve Canyon03 until final approval.

## Important generated files

- `GoldValleyRun/GoldValleyCollisionBody.tscn` — 22 concave collision shapes.
- `GoldValleyRun/GoldValleyGeometryInventory.json` — 21 terrain mesh inventory.
- `GoldValleyRun/GoldValleyRoadMeshData.json` — extracted road candidate triangles.
- `GoldValleyRun/GoldValleyRouteData.json` — centreline points and checkpoints.
- `GoldValleyRun/GoldValleyRoute.tscn` — route-only scene.
- `GoldValleyRun/GoldValleyRaceTrack.tscn` — composite track scene.

## Recent commits

- `dd9b0b4137805fbc2a9c77f488e18843cdc644a4` — source project transfer.
- `97a56c14c2435ab35a92250b4a2f09a358b45f27` — allow root project to import nested source assets.
- `c443b890dfcd4b03dd1bc3dd4b8e0f5985f5bc42` — generated collision, route and composite track committed after successful Godot 4.8 validation.
