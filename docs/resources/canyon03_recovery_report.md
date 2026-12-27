# Original CTTOUGED Canyon_03 environment recovery

Status: source recovery and Godot 4.8 candidate integration pass. The road and sign placement corrections are implemented and the candidate passes CI validation. Full terrain restoration and vegetation grounding remain blocked by missing source terrain data.

## Source recovered

The archive CanyonTest01.zip contains the original levels/nfsc/Canyon_03 COLLADA scene groups. Their DAE files retain the per-node matrices and geometry references needed to place the original environment.

- Source archive: BeamNG CanyonTest01.zip
- SHA-256: 94339e654b3f31b97e39ea2ba0f4a3b6f1230073dd578b05ee88f32291a721dd
- Repository source: Canyon03/
- Source group placement metadata: Canyon03/source/Canyon_03_items.level.json
- Full node transform manifest: docs/resources/canyon03_transform_manifest.csv
- Machine-readable audit: docs/resources/canyon03_recovery_report.json
- DDS normalization audit: docs/resources/canyon03_dds_normalization_report.json

The ten source groups contain 5,711 scene nodes and 5,711 geometry instances:

| Group | Nodes / geometry instances | Current candidate use |
|---|---:|---|
| TN | 1,552 | Instanced; terrain pieces, rocks, structures and large environment |
| XTu | 1,839 | Instanced; vegetation |
| Roads | 78 | Source/reference only; current CTTOUGED road mesh and collider retained |
| RoadMarkings | 19 | Instanced; road markings |
| XOs | 236 | Source/reference only; current JSON placements retained |
| XOu | 216 | Source/reference only; current JSON placements retained |
| XSs | 154 | Instanced; replaces the current JSON sign placements |
| XWs | 179 | Instanced; barriers with collision |
| XWu | 1,435 | Instanced; barriers with collision |
| XSu | 3 | Instanced; replaces the current JSON sign placements |

The seven instantiated groups contain 5,181 MeshInstance3D nodes: TN 1,552, XTu 1,839, XSs 154, XSu 3, XWs 179, XWu 1,435 and RoadMarkings 19.

## Coordinate registration and road correction

The legacy DAE scene uses source Z-up coordinates. The selected legacy environment groups retain their original per-node matrices and use the registered source-Z offset of +148 m, equivalent to Godot Y-up +148 m.

The original road mesh was about 0.87 m below the original Canyon_03 catseye marker origins after that group registration. Its vertical translation is now corrected against all 149 original catseye nodes from Canyon03/XOs/PalmontCity.dae:

- Road Z correction: +0.869822 m
- Catseye markers matched: 149 / 149
- Absolute residual median: 0.215 m
- Absolute residual p95: 0.670 m
- Absolute residual maximum: 0.848 m
- Corrected Godot road translation: (-3223.642, 547.506, -12335.855)

The original JSON catseye placement origins are approximately 2 m above the original DAE marker origins. They are therefore not used as the independent vertical anchor. The candidate validator checks road coverage across all 149 current route markers and separately checks the road-height registration against the original DAE markers.

The independent environment registration remains supported by all 149 markers. After the +148 m group offset, the alignment audit reports XY mean 1.804 m, p95 3.394 m, maximum 4.245 m; 3D residual median 2.066 m, p95 3.492 m, maximum 4.306 m. This is a geometric registration, not a verbatim transform record from JSON.

## Sign placement correction

The 157 JSON sign placements under PalmontXSS and PalmontXSU were several metres above their corresponding original COLLADA placements. For the matched XSs signs, the median vertical difference was about 4.06 m. Their original XSs/XSu COLLADA groups preserve the authored pivots and ground positions, so the candidate now uses those groups and skips the 157 JSON duplicates.

The remaining 452 non-sign JSON placements and all 137 point lights remain in the candidate. The original XSs/XSu signs are visual-only, matching their source group collision settings.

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

### Remaining terrain source gap

The original terrain heightfield file `theTerrain.ter` is absent from the repository and from the recovered source package. The recovered CTTOUGED TN group contains only two actual terrain mesh chunks (Terrain 06 and Terrain 07); the other TN nodes are rocks, stumps, barriers, tunnel parts and structures. Terrain meshes from CTTOUGEA belong to a different route and are not substituted.

A spatial check of the 1,839 XTu vegetation node origins against the two available CTTOUGED terrain meshes found:
- 552 origins inside the combined XY bounding boxes of the two terrain chunks.
- 254 origins intersecting the actual terrain triangles.
- 1,287 origins outside the combined terrain bounds.

This is not proof that every remaining plant floats—some may be supported by other original geometry—but it shows that the recovered terrain surfaces do not provide full-route ground coverage. Automatic snapping of all vegetation would move many objects without a reliable ground reference, so it has deliberately not been applied. The missing heightfield or equivalent original terrain source is required to finish this stage safely.

## Texture repair

The original Canyon_03 DAE files reference 128 DXT1/DXT3/DXT5 DDS textures. Many source files declared partial mip chains. Godot 4.8 rejected them because the lower mip levels were missing.

`tools/normalize_canyon03_dds.py` repairs the files without changing the existing compressed mip payload: it preserves every existing mip byte-for-byte, generates only the missing lower levels, updates the DDS mip metadata and validates the resulting file size.

- DDS files scanned: 128
- DDS files normalized: 128
- Valid complete mip chains after repair: 128
- Invalid DDS files remaining: 0
- Total bytes appended: 8,240

Normal-map mip levels are downsampled and renormalized. The DAE texture references remain unchanged.

## Candidate scene composition and validation

The rebuilt Godot 4.8 candidate contains:
- 5,181 original environment mesh instances across seven groups.
- 452 current JSON props, 157 original XSs/XSu signs and 137 point lights.
- Four original structures: bridge, Tunnel A, Tunnel B and waterfall.
- Three combined static concave collision shapes for TN, XWs and XWu on scenery collision layer 2, totaling 173,904 triangles.
- The current road Colmesh as the only drivable collision surface on layer 1.
- XTu vegetation and RoadMarkings as visual-only geometry.
- 307 total collision shapes in the candidate after removing the 157 JSON sign duplicates.

Godot 4.8 import, scene build and candidate validation passed. The validator reports 149/149 route-marker road-surface hits, 100% coverage, and a valid independent road vertical registration (p95 residual 0.670 m, maximum 0.848 m). No missing meshes or source texture references remain.

A long automated full-route drive test remains intentionally disabled at the user's request. Full-route driving and visual inspection remain manual checks. Windows x64 export/runtime validation of this corrected candidate has not yet been performed.
