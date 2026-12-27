# Godot 4.8 canyon COLLADA import report

Date: 2026-12-26. Engine: Godot 4.8.stable.official (6b1d9928d).

## Test method

- Downloaded the recovered canyon Actions artifact from run 51918579507.
- Copied the extracted source tree into an isolated temporary Godot project; the original ZIP and original DAE files were not changed.
- Rewrote only the temporary DAE working copy's absolute Windows texture references to relative `../Textures/<filename>.dds` paths. The normalized basename is accepted only when the exact DDS exists in the sibling texture directory.
- Normalized all 204 `init_from` references across all 38 DAE files.
- Imported the isolated project with Godot 4.8 headless editor, then loaded and instantiated all 38 COLLADA scenes and inspected each MeshInstance3D surface.

## Results

**PASS** All 38 DAE scenes imported and instantiated successfully. No scene-load failures.

| Metric | Result |
|---|---:|
| DAE scenes | 38 / 38 |
| MeshInstance3D nodes | 76 |
| Mesh surfaces | 230 |
| Vertex entries | 683,158 |
| Triangles reported by imported Godot meshes | 227,652 |
| Surfaces with UV coordinates | 230 / 230 |
| Surfaces with normals | 230 / 230 |
| Missing texture resource errors after path normalization | 0 |

The COLLADA `Z_UP` coordinate convention is converted by Godot into its Y-up scene convention. For example, the CTTOUGEA road 01 imported bounds are approximately 1,234.448 × 418.089 × 1,149.319 m, corresponding to the source X × Z × Y extents. This confirms the expected axis permutation in the import result.

### Road mesh import counts

| Mesh | Imported triangles | Surfaces |
|---|---:|---:|
| `RD_CTTOUGEA_ROAD_01.dae` | 10,718 | 12 |
| `RD_CTTOUGEA_ROAD_02.dae` | 7,920 | 12 |
| `RD_CTTOUGED_ROAD_01.dae` | 18,720 | 12 |

These are counts from the actual Godot 4.8 imported Mesh resources. They differ from earlier raw COLLADA estimates (14,600 / 10,712 / 25,312). Use the imported-engine counts as the current runtime reference; the discrepancy in the old raw index-counting method remains to be reconciled before quoting source triangle totals.

## Texture-path problem found and fixed in the working copy

The original DAE files contain absolute paths such as `/E:/CARBON_MAP/textures/...` and `/E:/Blender/Carbon/Textures/...`. Godot correctly attempted to resolve these as project-relative resources and reported missing files, even though the corresponding DDS images were present in the archive.

A deterministic path normalizer now removes the legacy eight-character hash prefix from each reference only when the exact normalized DDS basename exists in the package, then writes a relative sibling path. After normalization, the Godot import log contains zero missing-resource errors.

The original archive remains unchanged. The separate `nfsc-canyon-touge-godot-ready.zip` package contains the normalized working copy.

## What this test does not prove

- It does not reconstruct the original per-object placements for terrain, rocks, bridges, tunnels, props or forest pieces.
- It does not confirm the candidate CTTOUGEA/CTTOUGED zone-centre road translations.
- It does not establish road continuity, collision suitability, or a drivable route.
- It does not yet test final visual materials in a rendered scene, only resource loading and mesh surface data.

The next canyon task is to verify the two candidate route anchors and recover/derive placement transforms for the environment assets, then assemble and inspect a continuous route scene.


## Candidate road scene validation

Two road-only preview scenes were added to the Godot-ready resource project:
- `CTTOUGEA_roads_candidate.tscn`: two CTTOUGEA road DAE scenes placed at the CTTOUGEA zone centre;
- `CTTOUGED_road_candidate.tscn`: the CTTOUGED road DAE scene placed at the CTTOUGED zone centre.

Both candidate scenes were loaded and instantiated in Godot 4.8. The CTTOUGEA main scene was also launched headlessly. The camera helper and DAE external-resource paths passed the validation workflow.

The preview scenes preserve the candidate-only status of the zone-centre translations. They are intended for visual inspection, not as confirmed final route transforms. No terrain/forest/rock/bridge/tunnel placement or collision is included.


## TNDRIFTC touge roads — separate import validation

Recovery run `51989585496` extracted the two `RD_TNDRIFTC_TOUGE` road meshes, 121 related DDS maps and all 44 JSON files from the original archive. Eleven DAE DDS references were normalized to the recovered files.

Godot 4.8 validation run `51990071919` succeeded:
- 2 DAE scenes instantiated as 4 MeshInstance3D nodes;
- 22 surfaces;
- 62,372 vertices;
- 27,060 triangles;
- UVs present on 22/22 surfaces;
- normals present on 22/22 surfaces;
- candidate road scene launched headlessly.

The scene uses the TNDRIFTC zone centre from the BeamNG-derived `items.level.json`. The JSON inventory contains no explicit transforms or direct references to the two road filenames, so placement and road-to-road continuity remain unconfirmed.


## Original Canyon_03 environment — Godot 4.8 candidate integration

Candidate build workflow run 52155862181 succeeded after importing all original Canyon_03 DAE groups and normalized DDS textures.

- 128/128 DDS textures have complete mip chains and import without resource-load errors.
- Five original groups instantiated: TN 1,552 meshes, XTu 1,839, XWs 179, XWu 1,435 and RoadMarkings 19 (5,024 total).
- All 11 large TN asset families were found in the imported scene.
- Original bridge, Tunnel A, Tunnel B and waterfall were found in the TN scene.
- 609 current JSON props and 137 point lights retained.
- Three combined TN/XWs/XWu static concave collision shapes generated (173,904 triangles); total candidate collision shapes/static bodies: 464.
- Current road Colmesh remains the sole drivable layer-1 surface.
- Candidate validation: 149/149 ordered catseye road-surface hits; maximum vertical offset 3.688 m; no missed markers.
- Candidate validation: 5 groups, 5,024 environment meshes, 11 asset families, 4 original structures, 609 props, 137 lights, 464 collision shapes and 5,634 visible MeshInstance3D nodes; failures=[].

The candidate artifact is 72.8 MB and is used as the input for the final complete-project and Windows runtime validation. Full-route driving and visual inspection remain manual; no automated full-route drive test was added.


## Final Windows x64 export/runtime

The complete project was exported to Windows x64 and the exported executable self-test passed for both RX-7 and Challenger. Each vehicle spawned on the road with four wheel contacts; the road collider was found on collision layer 1 with backface collision enabled. See [final Windows build validation](windows_build_validation_report.md) for artifact IDs and diagnostics.
