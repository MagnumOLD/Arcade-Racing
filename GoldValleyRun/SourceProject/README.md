# Gold Valley Run — Godot 4.8 resource-validation project

This is an isolated staging project. It does not modify the Arcade Racing repository.

## Open the preview
1. Open this folder as a project in Godot 4.8.
2. Let Godot import the GLB and PNG assets.
3. Run the project or open `GoldValleyPreviewStage.tscn`.
4. `GoldValleyPreview.tscn` contains 13 environmental model instances positioned from `gvr.ymap`.

## YMAP entities intentionally not shown
The source YMAP contains 17 placements:
- 13 environmental placements are instanced in the preview.
- 2 placements use the GTA V base-game archetype `prop_billboard_11` (`0x5bc934ae`). Its model is not included in the Gold Valley Run DLC.
- 2 placements use the included `gold_valley_run_ultimate` custom overlay. This is DRIFTOK promotional/QR billboard artwork, not canyon geometry; the GLB is included but not instanced in the race-environment preview.

## Generate physics collision
`GoldValleyCollisionPreview.tscn` is an inspection-only visual mesh scene, not a physics collider.
1. Wait until `godot_glb/gvr_collision.glb` has imported.
2. Open `tools/GenerateCollision.gd` in the Godot Script Editor.
3. Run it using **File > Run**.
4. It creates `GoldValleyCollisionBody.tscn` with a `StaticBody3D` and one `ConcavePolygonShape3D` per collision mesh.
5. Instance that scene alongside the visual preview and test it with the vehicle.

This collision is intended for static level geometry. It has not yet been tested in Godot's physics engine or with a moving vehicle.

## Included assets and verified counts
- 14 YDR-derived visual GLBs, containing 110 mesh objects.
- 1 separate YBN-derived collision GLB with 22 BVH child meshes.
- 94 extracted PNG textures; all 94 unique images are embedded in the visual GLBs.
- 95 source material records; every exported mesh has UV0, normals and one embedded diffuse texture.
- Visual model geometry: 1,856,633 vertices and 637,907 triangles.
- Collision geometry: 126,668 vertices and 168,355 triangles; 7 degenerate triangles were detected.
- All YDR models in this DLC expose a high LOD only; no lower LODs were present in the extracted source inventory.

## Coordinates and scale
GTA V Z-up coordinates were converted to Godot Y-up: `(x, y, z) -> (x, z, -y)`. The terrain entity is the scene origin. No scale factor was applied; treating one GTA V world unit as one metre is only a staging assumption, not a validated NFS Carbon scale match.

The collision and visual terrain bounds match within 0.0051 units. The aggregate YMAP entity bounds extend about 37.3 units higher because vegetation extends above the terrain; this is not a terrain-collision gap.

## Known limitations
- Godot 4.8 is not installed in the preparation environment. The project has not been imported or run in the actual engine.
- `GenerateCollision.gd` has not been executed in Godot; the generated physics scene does not yet exist.
- No vehicle, race logic, start/finish triggers or complete drive test are included.
- GTA shader behavior is only partially reproduced with simplified PBR materials. Alpha, emissive, wind, decals and lighting still need engine-side review.
- The original NFS Carbon unit scale has not been verified against source-game geometry or a measured reference.

See `AUDIT_REPORT.md` for the full file-by-file audit and findings.


## Material correction (2026-12-28)

See `MATERIAL_FIX_REPORT.md`. Terrain and all other GTA opaque render-bucket materials no longer use the erroneous glTF alpha-cutout mode. Geometry and texture pixels were left unchanged.
