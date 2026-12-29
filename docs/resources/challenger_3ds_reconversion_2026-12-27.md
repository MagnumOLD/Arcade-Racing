# Challenger 3DS fallback reconversion — 2026-12-27

## Input and integrity

The source `Arcade-Racing-Challenger-MaxDrop-test-pack.zip` was materialized from the user's ChatGPT Library and passed ZIP CRC validation (`testzip() == None`). The original archive was not modified.

## Actual 3DS conversion

The supplied `CHALLENGERN.3ds` was reconverted using the repository converter's corrected transparency semantics (the bundled converter copy inside the older prepared archive was stale and was not used for this run).

- Source mesh objects: 38
- Source vertices: 12,764
- Source faces: 17,452
- Source UV coordinates: 12,764
- Source materials: 56
- Exported OBJ/MTL material groups: 81
- Trimesh OBJ geometry groups after material splitting: 41
- Imported UV-bearing geometry groups: 41/41
- Resulting MTL opacity values: 56 × `d 1.000000`

The 3DS source has 0% transparency on all 56 materials. The converter correctly writes MTL opacity as `1 - transparency`, therefore all 56 materials are fully opaque in this fallback export. Five regression cases cover integer and float transparency chunks.

## Geometry bounds

OBJ bounds in source coordinates:
- X: -2.51322961 to +2.51209188
- Y: -1.07212222 to +1.07212222
- Z: -1.12829828 to +1.17432749

Extents: 5.02532149 × 2.14424444 × 2.30262577 source units.

## Limitations

This is a fallback 3DS export, not the canonical MAX scene. It does not restore all MAX-only scene nodes, final semantic material labels, texture map assignments, or verify wheel pivots/animation. The actual `CHALLENGERN.max` still requires MaxDrop import in Blender. Godot 4.8 import and visual validation are also outstanding.

## RX-7 status observed in the same source package

The prepared `RX7_pivoted.glb` loads as 164 geometry nodes with 39,536 triangles and correct metre-scale bounds (1.910095 × 1.230000 × 4.287777 m), but has no UV coordinates on any geometry node (0/164). This confirms that the actual RX-7 unwrap remains outstanding; prior synthetic pipeline tests do not count as processing this model.
