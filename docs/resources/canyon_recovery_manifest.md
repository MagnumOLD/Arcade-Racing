# Canyon recovery: verified placement-to-archive inventory

Date: 2026-12-26

## Verified source material

The full archive index was recovered from GitHub Actions artifact `nfsc-archive-index`. The placement JSON files were read from the recovered `nfsc-canyon-touge` resource package.

The index contains 28,686 entries:
- 8,966 DAE files;
- 19,670 DDS files;
- 44 JSON files;
- 5 PNG files;
- 1 JPG file.

## Four route and terrain placement groups

The four selected placement groups contain 2,097 placements referencing 2,097 unique DAE paths. Every path resolves to an entry in the full archive index.

| Placement group | Placements | Unique DAE paths | Indexed uncompressed DAE bytes |
|---|---:|---:|---:|
| PalmontROADS | 530 | 530 | 225,313,595 |
| PalmontTERRAIN | 1,421 | 1,421 | 366,595,626 |
| PalmontSJROADS | 48 | 48 | 19,828,021 |
| PalmontSJTERRAIN | 98 | 98 | 26,400,277 |
| **Total** | **2,097** | **2,097** | **638,137,519** |

This is approximately 608.6 MiB of uncompressed DAE source data. The figures are archive-index file sizes, not imported Godot memory or GPU estimates.

## Important correction about the existing 38 DAE files

The existing 38-file package contains assets named in the `CTTOUGEA` / `CTTOUGED` family. The four selected placement groups instead reference names such as `RD_CT_ROAD_01.dae` and other `PalmontROADS` / `PalmontTERRAIN` assets. The two sets are not interchangeable, and the 38-file package does not satisfy the 2,097 placement references.

The index proves that all 2,097 referenced paths exist in the original archive. It does **not** contain the DAE bytes. The original full `nfsc.zip` or an equivalent full export is still required to extract them. Do not mark the canyon geometry as extracted or reconstructed yet.

## Placement transforms

The source placement JSON is newline-delimited JSON. Position, rotation matrix, scale (when present), collision type and render-enabled state are preserved in the generated transform manifest.

The source coordinate system has not yet been converted to Godot. Before bulk scene creation:
1. select a known road mesh and its placement;
2. inspect the source DAE axis/unit metadata;
3. verify the transform against a reference preview;
4. determine handedness, axis permutation, scale and rotation conversion;
5. only then apply the same conversion to the remaining placements.

## Generated manifests

The recovery package contains:
- `canyon_mesh_extraction_manifest.csv`: one row per unique DAE path, archive size and placement group;
- `canyon_placement_transform_manifest.csv`: all 2,097 placement records and source transforms;
- `archive-index.txt`: the recovered full archive listing.

A reproducible standard-library generator is available at `tools/build_canyon_recovery_manifest.py`.
