# Gold Valley Run — file audit and technical research

**Audit date:** 2026-12-28  
**Scope:** supplied Gold Valley Run ULTIMATE EDITION archive, extracted RPF resources, GLB/PNG exports, Godot project files and collision conversion script.

## Executive result

The resource extraction is structurally sound and the exported geometry/textures pass independent file-level checks. The package is **not yet a playable track**: Godot 4.8 import/runtime, physics collision generation, vehicle integration and full-route driving have not been tested.

## 1. Original package and source resources

The supplied outer ZIP contains one password-protected inner ZIP. The extracted DLC contains RPF7 archives for metadata and props. The resource extraction report records successful decoding for 14 YDR models, `gvr.ytd`, and `gvr_col.ybn`; the metadata archive supplies `gvr.ymap` and `gvr.ytyp`.

The props RPF contains 16 resource entries: 14 YDR models, `gvr.ytd` and `gvr_col.ybn`. All 16 now decode with status `OK`; the earlier report missed the large vegetation entry because it did not handle the RPF `0xFFFFFF` size sentinel.

The 14 YDR model files are:
- `gold_valley_run_ultimate.ydr`
- `gvr_casino_restaurant.ydr`
- `gvr_concrete_fence.ydr`
- `gvr_lamp_posts.ydr`
- `gvr_metal_fence.ydr`
- `gvr_power_poles.ydr`
- `gvr_road_lighting.ydr`
- `gvr_rocks.ydr`
- `gvr_signs.ydr`
- `gvr_skidmarks.ydr`
- `gvr_terrain.ydr`
- `gvr_vegetation.ydr`
- `gvr_walls.ydr`
- `gvr_wires.ydr`

The large `gvr_vegetation.ydr` entry uses the RPF size sentinel `0xFFFFFF`. Its exact RPF payload begins with a 16-byte size-prefix rather than the ordinary `RSC7` magic; the payload is 17,925,372 bytes and decompresses to 51,380,224 bytes, exactly matching the resource-size flags. The previous working copy `gvr_vegetation_full.ydr` is this exact raw RPF payload, not a decoded binary. In this audited archive it is preserved once under the unambiguous name `source_resources/gvr_vegetation.ydr.rpf_payload.bin`. The project archive also contains the original YMAP/YTYP metadata resources.

## 2. Visual models and geometry

- 14 YDR-derived GLB models were exported.
- 110 separate mesh objects were preserved.
- Combined visual geometry: **1,856,633 vertices / 637,907 triangles**.
- The 21 terrain meshes contain **174,477 vertices / 58,159 triangles**.
- The 36 vegetation meshes contain **1,345,956 vertices / 467,676 triangles**.
- Every exported mesh has a UV0 array and normals matching its vertex count.
- All 110 mesh entries have an embedded material texture.
- All YDRs in the source inventory contain only a high LOD; the exporter did not discard lower LODs because none were present in these source models.

All GLBs have valid GLB 2.0 headers/chunk lengths, parse as glTF 2.0 scenes, and load through `trimesh`. No non-finite vertex coordinates or degenerate triangles were found in the terrain, rocks or walls meshes.

## 3. Textures and materials

- `gvr.ytd` contains **94 texture entries**.
- All 94 extracted PNG files pass image-integrity checks.
- The visual GLBs contain 95 embedded image instances but exactly **94 unique image payloads**; the repeated image is shared between model materials.
- The 95 material records map to 94 unique diffuse textures. Every material in this DLC has one texture slot in the parsed inventory.

Important limitation: the exporter turns source GTA materials into simplified PBR materials. It preserves diffuse images, UVs and normals, but it does not reproduce the original GTA shader pipeline. Emissive behavior, alpha nuances, specular response, wind animation, decals and other shader-specific effects need review in Godot.

## 4. YMAP/YTYP placement reconciliation

The source YMAP contains **17 entity placements** and the DLC YTYP defines **14 custom archetypes**.

The 17 placements resolve as follows:
- 13 environment models are included in `GoldValleyPreview.tscn`.
- 2 placements use `gold_valley_run_ultimate` (`0xa0ff8801`), a custom DRIFTOK promotional billboard overlay. Its GLB is included, but it is intentionally not instanced in the canyon-environment preview. Its textures include the Hipolink/QR advertisement.
- 2 placements use hash `0x5bc934ae`, which resolves to the GTA V base-game model **`prop_billboard_11`**. That model is not packaged in this DLC, so those two billboards are not reconstructed in this standalone project.

This corrects the earlier description that only two entities were omitted: the two base-game billboard structures and the two promotional overlay panels are all absent from the current visual preview. The environment itself has 13 placed model instances.

The public Gold Valley Run listing identifies the map as a map from NFS: Carbon and gives its GTA placement coordinates as X=-5000, Y=-1500, Z=550. The supplied archive is labelled ULTIMATE EDITION; its embedded DLC metadata timestamp is 2024-08-19. The public v1.2 listing is a separate public release, so its changelog should not be assumed to describe every difference in this ULTIMATE archive.

## 5. Collision audit

The source `gvr_col.ybn` was decoded into **22 BVH child meshes**, totalling **126,668 vertices / 168,355 triangles**.

The combined YBN collision bounds match the visual terrain bounds within **0.0051 world units**. This is a strong geometric consistency check. The aggregate YMAP extents reach approximately 37.3 units higher because the vegetation archetype extends above the terrain; that difference does not indicate missing ground collision.

Seven degenerate triangles were detected in the collision mesh (about 0.0042% of collision triangles). No non-finite vertices were found. Their small number is unlikely to dominate the collision result, but the mesh should still be exercised in the engine.

`GoldValleyCollisionPreview.tscn` only displays the collision mesh. It does not contain physics bodies. `tools/GenerateCollision.gd` creates a `StaticBody3D` with `ConcavePolygonShape3D` children from the imported GLB. Godot's documentation describes concave trimesh collision as suitable for static level geometry, but slower than other shapes; it warns that small fast-moving bodies can clip through hollow concave surfaces. The generated collision therefore requires a vehicle test and may need a combination of simplified collision and CCD/swept vehicle motion.

## 6. Godot project audit

- `project.godot` points to `GoldValleyPreviewStage.tscn` and uses Forward+.
- All scene resource paths resolve to files in the project.
- `GoldValleyPreview.tscn` has 13 model instances and its external resources exist.
- `GoldValleyCollisionPreview.tscn` is a visual inspection scene only.
- `GoldValleyPreviewStage.tscn` has a camera aimed at the terrain origin.
- The collision generator is an `@tool` `EditorScript`; Godot documents running it from Script Editor > File > Run.

**Unverified:** no Godot executable is installed in the preparation environment. The project has not yet been imported or run in Godot 4.8, the EditorScript has not been executed, and the physics scene has not been tested.

## 7. Scale and original NFS Carbon fidelity

The mesh vertices use the GTA V coordinate system converted to Godot Y-up, with no scale factor. For staging, one GTA V world unit is treated as one metre. This is not proof that the track has the original NFS Carbon scale.

A public NFS Carbon walkthrough lists Gold Valley Run as a 3.4-mile sprint (about 5.47 km). That is a useful external reference target, but it does not by itself prove the length of the converted road mesh. A proper scale check still needs the actual road centreline length or measured checkpoints in this GTA conversion compared with the original game reference.

## 8. Package integrity and remaining blockers

The audited ZIP passes `unzip -t`. All included GLBs parse, all PNGs verify, all scene resource paths exist, and the source resource extraction statuses are OK.

Remaining work before calling it playable:
1. Import and run the project in Godot 4.8.
2. Generate and inspect `GoldValleyCollisionBody.tscn`.
3. Add a vehicle and verify road contact, walls, guardrails, cliffs and high-speed collision behavior.
4. Validate the road route length and scale against NFS Carbon.
5. Add start/finish triggers and complete a full drive test.
6. Only after that, integrate into Arcade Racing's `resource-preparation` branch.

No Arcade Racing repository files were changed during this audit.

## External technical references

- Godot 4.8 `ConcavePolygonShape3D`: https://docs.godotengine.org/en/4.8/classes/class_concavepolygonshape3d.html
- Godot 4.8 running editor scripts: https://docs.godotengine.org/en/4.8/tutorials/plugins/running_code_in_the_editor.html
- Godot 4.8 3D scene import node customization: https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/node_type_customization.html
- GTA model hash reference for `prop_billboard_11` (0x5BC934AE): https://archive.l7y.media/asset/prop_billboard_11
- Gold Valley Run public listing: https://www.gta5-mods.com/maps/gold-valley-run
- NFS Carbon Gold Valley Run length reference: https://www.neoseeker.com/need-for-speed-carbon/faqs/145800-f.html
