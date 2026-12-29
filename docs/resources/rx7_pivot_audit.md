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


## Material opacity correction (2026-12-27)

A re-check of the supplied prepared package found that the previous RX-7 MTL had 97 materials with `d 0.000000` and four partially transparent entries. Since Wavefront MTL `d` means opacity while the source 3DS `MAT_TRANSPARENCY` chunk means transparency, the working-copy MTL was corrected by inversion. Its resulting opacity histogram is: 97 materials at 1.0, and one each at 0.5, 0.25, 0.75 and 0.7.

The original RX-7 3DS file was not among the currently materialized source files, so the RX-7 values could not be independently re-parsed from the original chunk data in this pass. The corrected MTL is included in the separate corrected working package. The GLB remains a geometry/pivot preparation asset; its material alpha mode has not been validated in Godot and is not accepted as a final transparent-material implementation.


## Re-check of the materialized GLB (2026-12-27)

The actual supplied `RX7_pivoted.glb` was loaded with Trimesh in the current work session. It contains 164 geometry nodes, 39,536 triangles, and bounds/extents of approximately 1.910095 × 1.230000 × 4.287777 m. No geometry node has UV coordinates (0/164). This confirms that the real model still needs UV generation; the earlier CI run only validated the unwrap script on a synthetic five-object GLB and is not evidence that this vehicle has been unwrapped. The standalone verification is recorded in [challenger_3ds_reconversion_2026-12-27.md](challenger_3ds_reconversion_2026-12-27.md).


## Реальная UV-развёртка и Godot 4.8 validation (2026-12-27)

Реальная `RX7_pivoted.glb` из переданного Box package обработана Blender 4.5.13 LTS в GitHub Actions; это уже не синтетический smoke test.

- 164 mesh objects, 39 536 triangles; исходные bounds около 1.910095 × 1.230000 × 4.287777 м.
- UV создана на всех 164 объектах. UV bounds: 0…1; degenerate triangles: 0; сумма площадей UV-треугольников: 0.1955.
- Исходный экспорт содержит 118 608 split/corner vertices. На временной копии для развёртки объединены 95 088 совпадающих вершин; осталось 23 520. Это сделано только на временной UV-копии: оригинальная геометрия, topology, object transforms и pivot nodes не изменены.
- Проверка после переноса UV подтвердила `geometry_and_transforms_unchanged=true`. Четыре wheel pivot nodes `t01`…`t04` сохранены.
- Дополнительная проверка UV-пересечений: 0 межобъектных overlap; обнаружены только 83 микроскопических пересечения внутри отдельных объектов, суммарная площадь около 1.4e-6 UV² — практически не влияет на atlas.
- GLB содержит 164 материала; 12 материалов имеют `alphaMode=BLEND`, остальные 152 — opaque.
- Godot 4.8 headless import/runtime validation: PASS — 164 MeshInstance3D, 164 surfaces, 164 materials, все четыре wheel nodes найдены.

Результат `RX7_uv_firstpass.glb` — первая полноценная UV-развёртка реальной машины. `RX7_pivoted_rebuilt.glb` — промежуточный rebuilt source GLB до UV. Источники текстур для RX-7 в переданном наборе не обнаружены; материалы пока используют восстановленные цвета/opacity из MTL, поэтому UV готова, но финальная текстурная раскраска ещё не сделана.
