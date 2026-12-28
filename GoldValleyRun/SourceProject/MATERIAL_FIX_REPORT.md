# Gold Valley Run — material correction

## What was wrong

The previous exporter assigned `alphaMode: MASK` to every terrain material. The original GTA material inventory marks all 21 `gvr_terrain.ydr` materials as render bucket `0` (opaque). The alpha channel in the diffuse textures is therefore not a glTF cutout instruction. Applying a 0.5 alpha cutoff removed large parts of asphalt, dirt, gravel, concrete and cliff surfaces.

## Applied correction

- GTA render bucket `0` → glTF `OPAQUE`.
- GTA render bucket `2` → glTF `BLEND` (skidmark/decal material).
- GTA render bucket `3` → retained as glTF `MASK` for foliage/cutout and other transparent assets.
- All 21 terrain materials are now `OPAQUE`.
- `gvr_rocks` is now `OPAQUE`.
- `gvr_concrete_fence`, `gvr_metal_fence`, `gvr_lamp_posts` and other bucket-0 assets are corrected to `OPAQUE` where previously incorrectly masked.

## What was not changed

No mesh geometry, vertex positions, indices, UV coordinates, normals, texture pixels, scene transforms, collision data or source resources were changed. The correction only changes glTF material alpha interpretation.

## Texture completeness

The DLC material inventory references one diffuse (`_D`) texture slot per material. The package does not contain separate normal/roughness/metallic/specular maps for these materials. Those channels cannot be reconstructed from the current source DLC without additional original data; none were invented.

## Validation limitation

GLB container structure and scene references are checked after rewriting. Godot 4.8 is not installed in this environment, so final visual confirmation must still be done by reimporting/reopening the project in Godot.
