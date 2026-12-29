# Gold Valley Run — integration audit

**Audit date:** 2026-12-28  
**Target repository:** `MagnumOLD/Arcade-Racing`  
**Target branch:** `resource-preparation`  
**Audited branch HEAD:** `6ff9ecdf40315db58de3a9a3ecbfb10239893030`  
**Source package:** `GoldValleyGodotProject` from `gold-valley-run-godot-material-fixed.zip`  
**Source ZIP SHA-256:** `83b9bb83875ffa77d4f4b2871a46075c5ade7520acc86bee6b0391fba7c16040`

## 1. Package integrity and contents

The supplied ZIP passes `unzip -t`. Its extracted Godot project contains:

- 14 visual GLB models plus one collision GLB (15 GLBs total).
- 94 PNG textures; all pass image-integrity checks.
- 110 visual mesh objects, 1,856,633 vertices and 637,907 triangles.
- 95 material records referencing 94 unique embedded diffuse images.
- 21 terrain mesh objects (174,477 vertices / 58,159 triangles).
- 22 collision BVH mesh objects (126,668 vertices / 168,355 triangles).
- All 110 visual meshes have UV0, normals and an embedded diffuse texture.
- All scene resource paths referenced by the three TSCN files resolve within the project.

The material-fix report and GLB contents confirm that the previous incorrect alpha-cutout assignment was corrected: opaque GTA render-bucket materials now export as OPAQUE; decal bucket 2 exports as BLEND; cutout bucket 3 remains MASK. The material correction does not alter mesh geometry or texture pixels.

The package is a resource-preview project, not a finished playable race. It contains no vehicle, no race logic, no start/finish markers and no generated physics-body scene.

## 2. Scene placement coverage

The source YMAP contains 17 entity placements:

- 13 environment placements are instantiated in `GoldValleyPreview.tscn`.
- 2 placements are custom DRIFTOK promotional billboard overlays. Their model exists in the package, but these overlays are intentionally not part of the canyon environment preview.
- 2 placements reference GTA V base-game archetype `prop_billboard_11` (`0x5bc934ae`), whose model is not included in this DLC.

The missing billboard structures are not a blocker for the drivable canyon itself. The promotional overlays must not be mistaken for original NFS Carbon environment geometry.

## 3. Geometry, scale and route data

The visual terrain and collision bounds agree within approximately 0.0051 world units. The collision geometry contains seven degenerate triangles; no non-finite collision vertices were reported.

The project converts GTA V Z-up coordinates to Godot Y-up and applies no scale factor. Treating one GTA world unit as one metre is currently only an assumption. The original NFS Carbon guide lists Gold Valley Run as a 3.4-mile sprint (approximately 5.47 km) and shows its start at the lower-left of the schematic map and finish at the far-right. That schematic does not provide world coordinates or a route centreline, so it cannot be used to place accurate Godot markers by itself.

The package has no ordered route-centreline file, checkpoint chain, start/finish transforms or road-length report. The YMAP placement manifest describes environment objects, not the racing path. Therefore start/finish coordinates, forward direction and true NFS scale remain unverified.

A top-down projection of the terrain GLB shows several separated material groups and long winding geometry. Material names alone are not sufficient to classify every surface as drivable road versus canyon wall/terrain. The drivable surface must be traced and checked against the collision mesh before selecting spawn and finish points.

## 4. Collision generator review

`tools/GenerateCollision.gd` loads `gvr_collision.glb`, recursively collects MeshInstance3D nodes and creates one `ConcavePolygonShape3D` per mesh under a `StaticBody3D`. The overall approach is appropriate for static level geometry, but the generated node contract does not currently match Arcade-Racing:

- Generator body name: `GoldValleyStaticCollision`; the game smoke test expects `RoadSurface_StaticBody`.
- Generator shape names: `CollisionShape_00`, etc.; `race.gd` searches for a child named exactly `CollisionShape`.
- The generated shapes do not explicitly set `backface_collision = true`. The current race loader enables it only on the first shape it finds.
- The script has not been run in Godot 4.8, so its packed output and runtime collision behavior are not yet verified.

Before integration, the generator must preserve the game-facing body/shape names and configure back-face collision consistently on every relevant concave shape. Collision layer 1 is the correct drivable layer for the existing vehicle wheel queries.

## 5. Arcade-Racing integration contract

The current `resource-preparation` branch is at `6ff9ecdf40315db58de3a9a3ecbfb10239893030`.

Current gameplay architecture:

- `game/scripts/game/race.gd` loads `res://CTTOUGED_candidate.tscn`.
- It expects `Route_Markers/RaceStart` and `Route_Markers/RaceFinish`.
- It searches for `RoadSurface_StaticBody/CollisionShape` and enables back-face collision.
- The vehicle wheel queries use collision mask 1; the vehicle body uses mask 3.
- `vehicle_physics_smoke_test.gd` explicitly expects the spawn ray to hit a body named `RoadSurface_StaticBody`.
- `gameplay_startup_test.gd` checks route direction, road contact at all ordered route markers, spawn settling, finish trigger and timer behavior.

No Gold Valley Run assets or scene are currently present in this branch. Canyon03 has 157 files and is still used by the current route-generation workflow. It must remain untouched until the new route passes the same engine and gameplay tests.

## 6. Runtime validation status

No Godot executable is installed in the current preparation environment. Static checks completed:

- ZIP integrity: PASS.
- PNG integrity: PASS (94/94).
- GLB parsing as glTF 2.0 scenes: PASS (15/15).
- Scene external resource references: PASS.
- Visual mesh UV0/normals/material texture coverage: PASS.
- Collision/terrain bounds comparison: PASS.

Not yet tested:

- Godot 4.8 editor import.
- Visual appearance and alpha/emissive behavior in the actual renderer.
- Execution of `GenerateCollision.gd`.
- Physics collision and high-speed vehicle contact.
- Correct NFS scale and full route length.
- Start/finish trigger placement and full-route drive.

## 7. Required next steps

1. Stage the audited GLB/PNG project into `Arcade-Racing` on `resource-preparation` without deleting Canyon03.
2. Build a dedicated Gold Valley race scene with the environment, generated static collision and the existing game-facing collision names/layers.
3. Establish an ordered drivable road centreline from the actual source geometry; validate its direction and measured length against the NFS Carbon reference before creating `RaceStart` and `RaceFinish`.
4. Add automated Godot 4.8 import, collision, spawn, wheel-contact and finish tests for Gold Valley Run.
5. Run the existing Windows/runtime workflow and perform a full-route drive test.
6. Only after all checks pass, switch the active race scene and evaluate Canyon03 removal. Preserve shared resources.

**No gameplay files, Canyon03 resources or vehicle physics were changed during this audit.**

## References

- Prima Official Need for Speed Carbon guide, Gold Valley Run sprint map and 3.4-mile track listing: https://ogxbox.co.uk/media/com_eshop/attachments/Need_for_Speed_Carbon_Strategy_Guide_Book.pdf#page=85
- Godot 4.8 ConcavePolygonShape3D: https://docs.godotengine.org/en/4.8/classes/class_concavepolygonshape3d.html
- Godot 4.8 running editor scripts: https://docs.godotengine.org/en/4.8/tutorials/plugins/running_code_in_the_editor.html


---

## 8. Current Arcade-Racing integration status — verified 2026-12-28

This section supersedes earlier staging/runtime statements in this audit where they said that the source assets were absent from the repository or that Godot 4.8 import had not been run.

### Repository transfer and engine import

The complete source project is now committed under `GoldValleyRun/SourceProject/` on `resource-preparation`. The branch contains 15 GLBs, 94 PNG textures and the source project reports. The nested source settings file is named `project.goldvalley.godot`: Godot skips nested directories containing a second `project.godot`, so keeping that exact filename prevented the root project from importing any Gold Valley GLB files. The settings content was preserved under the new name, allowing the root project to scan and import the assets.

Godot 4.8 stable import completed for the root Arcade-Racing project and Gold Valley resources. The editor process exhibited the known headless shutdown abort after logging `Finalizing Asset Import`; the workflow explicitly tolerates only that exit-134 signature after import finalization, then runs separate runtime and resource checks.

### Godot 4.8 validation results

Dedicated validation workflow run: [52271809887](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52271809887) — success.

Verified results:
- 13 environment instances loaded from the Arcade-Racing Gold Valley scene.
- 108 visual MeshInstance3D objects loaded in the placed environment.
- 21 terrain mesh objects loaded and inventoried in `GoldValleyRun/GoldValleyGeometryInventory.json`.
- All 13 referenced visual GLBs loaded as PackedScenes.
- 22 concave collision shapes generated from the source collision GLB.
- 505,065 face vertices in the generated collision shapes (168,355 triangles).
- Every generated concave shape has back-face collision enabled.
- Generated collision root is `RoadSurface_StaticBody`, collision layer 1, with first child `CollisionShape`.
- Generated scene saved and committed as `GoldValleyRun/GoldValleyCollisionBody.tscn`.
- Gold Valley preview scene launched headlessly without script, parse or resource-loading errors.

The generated collision scene is approximately 16.1 MB because it stores the triangle geometry. This is expected for the current unoptimized source collision.

### Road geometry observations

The terrain GLB imports as 21 separate mesh objects. The runtime inventory identifies candidate road/pavement materials, including:
- `TRN_CDPAVB_WDIAL` (white road marking/pavement family).
- `TRN_CDPAVB_YL` (yellow-line pavement family).
- `TRT_PAVB_GRAVELA` (gravel pavement family).
- `TRN_CDCONC_WLSHOULDER` and `TRN_CDCONC_YL` (concrete shoulder/road family).
- `TRN_CONC_WDIAL` and expansion-joint material.

These are candidate drivable-surface groups, not yet a proven complete road route. Their full topology, overlaps and connected components still need to be traced before placing a centreline.

### Remaining unverified items

- Visual appearance under normal desktop rendering, including GTA alpha/emissive material differences.
- Which terrain submeshes form the complete drivable road versus shoulders, markings and nearby concrete.
- Ordered road centreline, route direction and measured length.
- Original NFS Carbon scale match.
- Vehicle wheel contact, high-speed collision and full-route drive.
- Start/finish markers and game-session integration.

Canyon03 remains unchanged and is still the active route. No vehicle physics or current race scene has been modified.


---

## 9. Route reconstruction and vehicle gameplay validation — verified 2026-12-28

This section supersedes earlier statements in sections 3, 5, 6, 7 and 8 where they say that the ordered route, start/finish markers, vehicle startup or collision alignment have not been established. The full-route drive and normal desktop visual review remain unverified.

### Generated route

The route was reconstructed from the imported road/pavement meshes rather than traced manually from the guide image:

- Rasterized candidate road surfaces in XZ at 0.5 m resolution.
- Extracted a medial-axis skeleton and selected the longest endpoint-to-endpoint geodesic.
- Smoothed the path and interpolated Y from the source road triangles.
- Exported 581 points and built a Godot 4.8 `Path3D`.

Verified measurements:
- Curve baked 3D length: 5,829.28 m.
- RaceStart is 249.73 m along the geometric route from the lead-in origin.
- Timed RaceStart-to-RaceFinish length: 5,579.53 m.
- 10 ordered checkpoints.
- RaceStart marker is 0.8 m above the source road surface to provide suspension clearance.
- RaceFinish is at the route endpoint.

The first approximately 200 m of the visible lead-in has a collision/visual height mismatch: raycasts from the centreline at indices 0–10 hit surfaces 7–9 m below the visible road. The first matching road collision occurs at approximately 200 m. The timed start is placed at 249.73 m, inside the collision-backed section. This is a spawn/route-start decision; vehicle physics parameters were not changed.

The NFS Carbon guide reference is 3.4 miles (5,471.77 m). The timed route is about 1.97% longer. A candidate uniform scale of 0.980686 would match that reference, but it is not applied. More original landmarks are required before changing the scale of the environment and collision.

### Composite race scene

`GoldValleyRun/GoldValleyRaceTrack.tscn` combines:
- 13 YMAP environment placements / 108 visual mesh instances.
- `RoadSurface_StaticBody` with 22 `ConcavePolygonShape3D` children on collision layer 1.
- `RoadCenterline` Path3D.
- `Route_Markers/RaceStart`, `RaceFinish` and 10 checkpoints.

The composite root is `GoldValleyRun`, and the hierarchy matches the current race loader contract. The collision body is approximately 16.1 MB. Route collision checks passed:
- RaceStart raycast height error: 0.798 m (intentional marker elevation).
- RaceFinish raycast height error: 0.004 m.
- Three centreline samples at 10%, 50% and 90%: errors 0.000 m, 0.003 m and 0.000 m.

### Vehicle gameplay validation

Dedicated workflow [52276835959](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52276835959) completed successfully on Godot 4.8 stable.

Both vehicles passed the isolated Gold Valley startup test:
- RX-7: 4 wheel contacts, spawn height error 0.375 m, settled vertical speed 0.036 m/s, 30.6 km/h after short acceleration.
- Challenger: 4 wheel contacts, spawn height error 0.281 m, settled vertical speed 0.044 m/s, 25.4 km/h after short acceleration.
- Both: vehicle spawn, camera, HUD, audio playback, pause/resume, timer reset/restart and finish trigger passed.

The test does not continuously drive the full route. It validates spawning, short acceleration and race-session systems; it is not evidence that the whole route can yet be driven without leaving the road.

### Isolated integration and active-track safety

`game/scripts/game/race.gd` now exposes an exported `track_scene_path`. The default remains `res://CTTOUGED_candidate.tscn`; the new `game/scenes/gold_valley_race_test.tscn` overrides it to `GoldValleyRaceTrack.tscn`. The dedicated gameplay test runs against this isolated scene.

Canyon03 remains intact and remains the active race route. No vehicle physics values were changed. Do not switch the default race scene or remove Canyon03 until a continuous full-route drive and desktop visual review pass.
