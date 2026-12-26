# Mazda RX-7 FD3S — pivot and wheel placement audit

Date: 2026-12-26. Source: `NFSC_Mazda_RX-7/9124.3ds`.

## Matrix interpretation

All 164 mesh objects contain a 3DS local-coordinate matrix. Every 3×3 basis is identity; the last three values are object pivot origins in source millimetres.

The vertex arrays are already in assembled vehicle coordinates. This is confirmed by the four wheel objects: each wheel's vertex-bounds centre agrees with its matrix origin within approximately 0.04 mm. Applying the matrix translation to those vertices again would double their placement and break the assembly.

Therefore:
- keep the current world-space vertex positions when exporting the assembled OBJ;
- retain the matrix origin separately as pivot metadata;
- do not rotate a wheel around the OBJ object's default origin;
- for an animated scene, create a pivot node at the recorded origin and move wheel vertices into pivot-local space, or build an equivalent node hierarchy during scene conversion.

## Verified wheel centres

| Object | X (mm) | Y (mm) | Z (mm) |
|---|---:|---:|---:|
| t01 | +749.974 | 830 | 310 |
| t02 | +749.974 | 3255 | 310 |
| t03 | -749.974 | 830 | 310 |
| t04 | -749.974 | 3255 | 310 |

Derived dimensions:
- wheelbase: 2,425 mm;
- track between pivot centres: 1,499.947 mm;
- pivot height: 310 mm;
- front axle: lower Y; rear axle: higher Y.

This independently confirms the 2,425 mm wheelbase dimension. It does not yet confirm suspension travel, tire contact radius under load, or final Godot import orientation.

## Export limitation

OBJ retains the assembled vertex coordinates but does not retain per-object pivot transforms. The prepared OBJ is suitable for a static assembly check, not yet a correct animated vehicle scene. The pivot manifest is supplied in the audited resource package as `manifests/rx7_pivot_manifest.csv`.

## Remaining RX-7 work

- Generate UVs; the source has none.
- Pivot-preserving glTF hierarchy is now generated; see [rx7_pivoted_gltf.md](rx7_pivoted_gltf.md).
- Validate four wheel spin axes and steering pivots in Godot 4.8.
- Separate and assign materials only after UVs and object groups are verified.
