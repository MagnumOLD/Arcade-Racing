# Original CTTOUGED Canyon_03 environment recovery

Status: source recovery, texture normalization, Godot 4.8 candidate integration and final Windows x64 export/runtime validation completed successfully.

## Source recovered

The earlier conclusion that the 11 large environment assets had no recoverable placements was incorrect. The archive CanyonTest01.zip contains the original levels/nfsc/Canyon_03 COLLADA scene groups. Their DAE files retain the per-node matrices and geometry references needed to place the original terrain and environment.

- Source archive: BeamNG CanyonTest01.zip
- SHA-256: 94339e654b3f31b97e39ea2ba0f4a3b6f1230073dd578b05ee88f32291a721dd
- Repository source: Canyon03/
- Source group placement metadata: Canyon03/source/Canyon_03_items.level.json
- Full node transform manifest: canyon03_transform_manifest.csv
- Machine-readable audit: canyon03_recovery_report.json
- DDS normalization audit: canyon03_dds_normalization_report.json

The ten source groups contain 5,711 scene nodes and 5,711 geometry instances:

| Group | Nodes / geometry instances | Candidate use |
|---|---:|---|
| TN | 1,552 | Instanced; terrain, rocks, structures and large environment |
| XTu | 1,839 | Instanced; vegetation |
| Roads | 78 | Source/reference only; current CTTOUGED road mesh and collider retained |
| RoadMarkings | 19 | Instanced; road markings |
| XOs | 236 | Not instanced; duplicates current JSON props |
| XOu | 216 | Not instanced; duplicates current JSON props |
| XSs | 154 | Not instanced; duplicates current JSON props |
| XWs | 179 | Instanced; barriers with collision |
| XWu | 1,435 | Instanced; barriers with collision |
| XSu | 3 | Not instanced; duplicates current JSON props |

The five instantiated groups contain 5,024 MeshInstance3D nodes: TN 1,552, XTu 1,839, XWs 179, XWu 1,435 and RoadMarkings 19.

## Coordinate registration

The legacy DAE scene uses source Z-up coordinates. Its original group-level TSStatic transform from items.level.json is not applied directly. Instead, the legacy scene is registered to the current CTTOUGED route using the 149 orange catseye nodes in XOs and the 149 current route markers.

The verified registration is:

- Source-space offset: (0, 0, +148 m)
- Godot Y-up offset: (0, +148 m, 0)
- Median current-minus-legacy marker delta before applying the rounded offset: (-1.053, +0.157, +147.838) m
- XY match: mean 1.804 m, p95 3.394 m, maximum 4.245 m
- 3D residual after the +148 m offset: median 1.892 m, p95 3.396 m, maximum 4.248 m

The registration is supported by all 149 markers; it is not a guessed common transform for individual meshes. Every DAE node retains its own original matrix.

## The 11 large environment asset families

The original TN scene contains all 11 previously unplaced asset families, represented by 501 geometry chunks:

| Asset family | Geometry chunks |
|---|---:|
| Lookout 01 | 6 |
| Ramp 01 | 117 |
| Rock 01 | 1 |
| Rock 02 | 1 |
| Rock 03 | 1 |
| Stump 01 | 103 |
| Stump 02 | 67 |
| Stump 03 | 159 |
| Stump 06 | 44 |
| Terrain 06 | 1 |
| Terrain 07 | 1 |
| **Total** | **501** |

The TN scene also contains the original bridge, Tunnel A, Tunnel B and waterfall geometry. These replace the earlier marker-cluster approximations; the inferred structures are no longer used.

## Texture repair

The original Canyon_03 DAE files reference 128 DXT1/DXT3/DXT5 DDS textures. Many source files declared partial mip chains. Godot 4.8 rejected them because the lower mip levels were missing.

tools/normalize_canyon03_dds.py repairs the files without changing the existing compressed mip payload: it preserves every existing mip byte-for-byte, generates only the missing lower levels, updates the DDS mip metadata and validates the resulting file size.

- DDS files scanned: 128
- DDS files normalized: 128
- Valid complete mip chains after repair: 128
- Invalid DDS files remaining: 0
- Total bytes appended: 8,240

Normal-map mip levels are downsampled and renormalized. The DAE texture references remain unchanged.

## Candidate scene composition

The candidate scene retains the current 609 JSON TSStatic placements and 137 point lights. It instantiates TN, XTu, XWs, XWu and RoadMarkings at the verified (0, 148, 0) Godot offset.

- TN, XWs and XWu receive three combined static concave collision shapes on scenery collision layer 2 (173,904 triangles in the current build report).
- XTu vegetation and RoadMarkings remain visual-only.
- The current road DAE and its Colmesh remain the sole drivable surface on collision layer 1.
- Legacy XOs/XOu/XSs/XSu are retained in the source folder for audit, but not instanced because the current JSON placements already cover those objects.
- The legacy Roads group is retained for source comparison; the current road mesh/collider remain active.

The absence of levels/nfsc/theTerrain.ter no longer blocks route-specific terrain recovery: the Canyon_03 TN COLLADA group contains the route's terrain and large environment geometry. No artificial terrain replacement is being substituted for the recovered source geometry.

## Testing policy

The 149/149 road-surface marker coverage test remains in place. Godot 4.8 imports the recovered DAE groups and normalized textures. Candidate integration passed: 5,024 environment meshes, all 11 asset families, the four original structures, 464 collision shapes, 149/149 road coverage, 609 current props and 137 lights.

A long automated full-route drive test remains intentionally disabled at the user's request. Final Windows x64 export and exported-runtime self-test passed for both vehicles. Full-route driving and visual inspection of the environment/camera remain manual checks. See [final Windows build validation](windows_build_validation_report.md).
