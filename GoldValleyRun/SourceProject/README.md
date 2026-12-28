# Gold Valley Run — source resources

This folder preserves the supplied Godot resource project and exported assets as source material for Arcade-Racing.

## Important: nested project settings

The original `project.godot` is preserved as `project.goldvalley.godot`. Godot 4.8 skips nested folders containing another `project.godot` while scanning the Arcade-Racing root, which prevented every GLB from importing. The settings file was renamed without changing its contents so the root Arcade-Racing project can import these assets.

To open this source folder independently, copy it outside the Arcade-Racing project and rename `project.goldvalley.godot` back to `project.godot`.

## Preview in Arcade-Racing

Open the Arcade-Racing root project in Godot 4.8 and then open:

- `res://GoldValleyRun/GoldValleyPreviewStage.tscn` — visual environment.
- `res://GoldValleyRun/GoldValleyCollisionPreview.tscn` — visual inspection of the original collision mesh.

The environment preview contains 13 YMAP environment placements. Two GTA V base-game billboard structures are not included in this DLC; two other omitted placements are promotional/QR overlays rather than canyon geometry.

## Physics collision

The source `godot_glb/gvr_collision.glb` contains 22 collision mesh objects. The Arcade-Racing integration generator creates `res://GoldValleyRun/GoldValleyCollisionBody.tscn` with a `StaticBody3D` and 22 `ConcavePolygonShape3D` children. The generated body uses collision layer 1 and enables back-face collision on every shape.

The generated scene has passed Godot 4.8 import, creation, serialization and preview-runtime validation. It has not yet been tested with the moving vehicle or driven through the full route.

## Included assets and verified counts

- 14 YDR-derived visual GLBs, containing 110 mesh objects in the source package.
- 1 YBN-derived collision GLB with 22 BVH child meshes.
- 94 extracted PNG textures; all 94 unique images are embedded in the visual GLBs.
- 95 source material records.
- Visual model geometry: 1,856,633 vertices and 637,907 triangles.
- Collision geometry: 126,668 vertices and 168,355 triangles; 7 degenerate triangles were detected.
- All source YDR models expose a high LOD only; no lower LODs were present in the extracted inventory.

## Coordinates and scale

GTA V Z-up coordinates were converted to Godot Y-up: `(x, y, z) -> (x, z, -y)`. The terrain entity is the scene origin. No scale factor was applied; treating one GTA V world unit as one metre remains an assumption, not a validated NFS Carbon scale match.

The collision and visual terrain bounds match within approximately 0.0051 units. The aggregate YMAP entity bounds extend about 37.3 units higher because vegetation extends above the terrain; this is not a terrain-collision gap.

## Remaining work

- Classify and trace the actual drivable road surfaces.
- Validate route direction and measured length against NFS Carbon references.
- Establish ordered checkpoints, start and finish.
- Test wheel contact, high-speed collision and a complete drive with the Arcade-Racing vehicle.
- Review GTA shader differences, especially alpha, emissive and lighting behavior.

See `AUDIT_REPORT.md` and the integration audit in the parent repository.
