# Original CTTOUGED Canyon_03 environment recovery

Status: original source inventory, terrain reconstruction and Godot 4.8 candidate integration pass. The road/sign corrections are implemented, the reconstructed ground is built from original Canyon03 source anchors, and CI scene validation plus automated visual previews pass. The source archive contains no complete Canyon03 heightfield; the reconstructed ground remains provisional until manual inspection and a full-route drive.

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

### Original terrain coverage and reconstructed ground

A later inspection of the complete nested `CanyonTest01.zip` artifact recovered `levels/nfsc/theTerrain.ter` after the earlier archive-index pass. The previous statement that this file was absent from the source archive was incorrect: the recovered archive index omitted the `.ter` entry, but the file is present in the archive itself.

However, this is the generic NFSC main-level terrain, **not the ground surface for Canyon_03**:
- `theTerrain.ter`: 1024 × 1024 height samples, SHA-256 `edc96fac64857663deca3715cd299e085e774f4f0df5b7602ec744e80367915c`.
- `theTerrain.terrain.json`: terrain size 1024, TerrainBlock position [-512, -512, 100], maxHeight 120; material layers Grass and BeachSand.
- `levels/nfsc/import/height_source.png` is the same 16-bit height source with vertically reversed row order; it does not add another terrain region.
- The Canyon_03 road/vegetation scene is in a completely different world-space region. The 1,839 original XTu vegetation node origins span X [-4123.197, -2300.359] and source Y [11608.08, 13009.49]; **0/1,839** fall inside the generic terrain block's XY footprint [-512, 512] × [-512, 512]. The original Canyon_03 XOs marker origins are likewise outside it.
- The original Canyon_03 Roads mesh spans approximately X [-4120, 2] and source Y [-1, 12921], so the main-level heightfield cannot be translated into a valid ground reference without inventing a new placement.

The Canyon_03 source archive contains only two dedicated terrain mesh chunks in its TN group (Terrain 06 and Terrain 07). The other TN nodes are the 501 original lookout, ramp, rock and stump geometry chunks plus barriers, tunnel parts and structures. The two dedicated terrain chunks do not cover the full route. A broad triangle-intersection check found 552 vegetation origins inside their combined XY bounds, 254 intersecting their full 3D triangles and 1,287 outside those bounds; a stricter check against their upward-facing, near-horizontal facets found only 68 root positions over those surfaces and 43 within 3 m vertically. They are terrain/cliff fragments, not a complete walkable ground surface.

The full source archive was rechecked, including both nested ZIP files and the standalone route mesh assets. No Canyon_03-specific `.ter`, heightmap or additional full ground mesh was found. The generic `theTerrain.ter` remains unusable because its footprint is in the main-level coordinate region, not Canyon_03.

To fill the missing ground without inventing arbitrary elevation data, the candidate now triangulates two measured source sets:
- 1,803 unique original XTu vegetation-root pivots (from 1,839 nodes).
- 2,994 outer-boundary vertices derived from the 78 original Roads COLLADA mesh nodes, with their known +0.869822 m registration to the corrected route road.

The combined set contains 4,797 unique anchors. The constrained Delaunay reconstruction uses 4,700 of them (97.98%), producing 7,323 triangles with an 80 m maximum edge and 1.5 maximum rise/run. The surface is lowered 0.15 m to avoid coplanar overlap and uses the original Canyon_03 soil texture. The original TN terrain/cliff meshes remain separate and unchanged; unsupported gaps are intentionally left open rather than extrapolated.

All 1,839 vegetation transforms remain at their original authored positions. No automatic snapping was introduced. For rendering, the 7 alpha-test/double-sided rules from the original XTu material JSON are restored, and 18 additional alpha-bearing vegetation textures are detected directly from their DDS data. This results in 2,727 surface material overrides while preserving the original textures. This is a source-constrained reconstruction, **not** a recovered original heightfield, so the terrain still requires human visual inspection and a full-route drive before it can be considered finished.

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
- 308 total collision shapes in the candidate, including the reconstructed ground surface.

Godot 4.8 import, scene build and candidate validation passed. The validator reports 149/149 route-marker road-surface hits, 100% coverage, and a valid independent road vertical registration (p95 residual 0.670 m, maximum 0.848 m). The candidate contains 7,323 reconstructed-ground triangles and 308 collision shapes; no missing meshes or source texture references remain. Automated Godot 4.8 perspective, top-down and road-level previews were rendered and included in the candidate artifact. The close-up preview confirms the vegetation alpha cutouts are no longer opaque cards, but some original textures remain dark and several terrain seams/white patches need closer inspection. These previews are an automated overview only, not a substitute for checking object grounding and the full driving route.

A long automated full-route drive test remains intentionally disabled at the user's request. Full-route driving and visual inspection remain manual checks. Windows x64 export/runtime validation of this corrected candidate has not yet been performed.
