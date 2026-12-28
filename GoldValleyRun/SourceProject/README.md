# Gold Valley Run — source resources

This folder preserves the supplied Godot resource project and exported assets as source material for Arcade-Racing.

## Important: nested project settings

The original `project.godot` is preserved as `project.goldvalley.godot`. Godot 4.8 skips nested folders containing another `project.godot` while scanning the Arcade-Racing root, which prevented every GLB from importing. The settings file was renamed without changing its contents so the root Arcade-Racing project can import these assets.

To open this source folder independently, copy it outside the Arcade-Racing project and rename `project.goldvalley.godot` back to `project.godot`.

## Preview in Arcade-Racing

Open the Arcade-Racing root project in Godot 4.8 and then open:

- `res://GoldValleyRun/GoldValleyPreviewStage.tscn` — visual environment.
- `res://GoldValleyRun/GoldValleyCollisionPreview.tscn` — visual inspection of the original collision mesh.
- `res://GoldValleyRun/GoldValleyRaceTrack.tscn` — composite environment, collision and route scene.

The environment preview contains 13 YMAP environment placements. Two GTA V base-game billboard structures are not included in this DLC; two other omitted placements are promotional/QR overlays rather than canyon geometry.

## Physics collision

The source `godot_glb/gvr_collision.glb` contains 22 collision mesh objects. The Arcade-Racing integration generator creates `res://GoldValleyRun/GoldValleyCollisionBody.tscn` with a `StaticBody3D` and 22 `ConcavePolygonShape3D` children. The generated body uses collision layer 1 and enables back-face collision on every shape.

The composite race scene has passed Godot 4.8 import, collision serialization and three route raycast checks. Start and finish markers are also verified against the collision surface.

## Route reconstruction and scale

The ordered route is extracted from the candidate road/pavement material meshes using a 0.5 m XZ raster, a medial-axis skeleton, the longest endpoint-to-endpoint path and height interpolation from source road triangles.

- 581 centreline points.
- 5,829.28 m full 3D centreline.
- RaceStart is 249.73 m along the geometry path; the timed section is 5,579.53 m.
- RaceStart is raised 0.8 m above the road surface for vehicle suspension clearance.
- 10 ordered checkpoints.
- NFS Carbon reference: 3.4 miles / 5,471.77 m.
- Candidate uniform scale to match that timed length: 0.980686; not applied pending further scale validation.

The first approximately 200 m of the visible road does not have collision aligned with the visual road surface. The timed start is placed at the first confirmed collision-backed section.

## Included assets and verified counts

- 14 YDR-derived visual GLBs, containing 110 mesh objects in the source package.
- 1 YBN-derived collision GLB with 22 BVH child meshes.
- 94 extracted PNG textures; all 94 unique images are embedded in the visual GLBs.
- 95 source material records.
- Visual model geometry: 1,856,633 vertices and 637,907 triangles.
- Collision geometry: 126,668 vertices and 168,355 triangles; 7 degenerate triangles were detected.
- All source YDR models expose a high LOD only; no lower LODs were present in the extracted inventory.

## Gameplay validation

Godot 4.8 workflow [52276835959](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52276835959) passed for both current vehicles on the isolated Gold Valley track:

- RX-7: 4 wheel contacts and stable spawn.
- Challenger: 4 wheel contacts and stable spawn.
- Camera, HUD, audio, pause/resume, timer and finish trigger passed for both.

This is a startup and short acceleration test, not a continuous full-route drive. Desktop visual review, high-speed collision review and a full-route drive are still required.

## Coordinates and source scale

GTA V Z-up coordinates were converted to Godot Y-up: `(x, y, z) -> (x, z, -y)`. The terrain entity is the scene origin. No global scale factor has been applied.

The candidate 0.980686 factor is based only on the measured timed centreline and the published 3.4-mile NFS Carbon reference. It remains a comparison value, not an applied transform. The collision and visual terrain bounds match within approximately 0.0051 units. The aggregate YMAP entity bounds extend about 37.3 units higher because vegetation extends above the terrain.

## Remaining work

- Inspect the composite track in the normal desktop renderer, including alpha/emissive material differences.
- Drive the complete route with both vehicles and review high-speed collision behavior.
- Confirm the scale against additional NFS Carbon landmarks before applying any global factor.
- Only after full-route validation, switch the active race scene; keep Canyon03 until then.

See `AUDIT_REPORT.md` and the integration audit in the parent repository.
