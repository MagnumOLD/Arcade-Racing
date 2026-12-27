# Canyon placement-to-mesh audit

Date: 2026-12-26.

## Corrected finding

The earlier audit compared the placement JSON only against the 38 DAE files extracted into `nfsc-canyon-touge-textures.zip`. That comparison correctly found no exact basename matches, but it did **not** establish that the referenced meshes were absent from the original Palmont archive.

A separate archive index, `nfsc-archive-index.zip`, contains the complete file listing for the original archive:
- 28,686 files;
- 8,966 DAE meshes;
- 19,670 DDS textures;
- 3,362,131,849 bytes uncompressed.

The index confirms that every mesh referenced by the four route-related placement groups below exists in the original archive's `levels/nfsc/Assets/Meshes/` directory.

| Placement group | Unique DAE references | Placement records | Present in original archive index | Present in current 38-mesh package |
|---|---:|---:|---:|---:|
| PalmontROADS | 530 | 530 | 530 | 0 |
| PalmontTERRAIN | 1,421 | 1,421 | 1,421 | 0 |
| PalmontSJROADS | 48 | 48 | 48 | 0 |
| PalmontSJTERRAIN | 98 | 98 | 98 | 0 |
| **Total** | **2,097** | **2,097** | **2,097** | **0** |

The 38 extracted DAE files are a separate CTTOUGEA/CTTOUGED subset. They are not the meshes named by these placement records. They must not be substituted by filename similarity or treated as a complete route.

## What this establishes

- Placement records are not orphaned: the referenced mesh files are present in the original archive inventory.
- The current extracted package is incomplete for reconstructing the placement groups.
- The archive index supplies exact paths and uncompressed file sizes, but it does not contain mesh or texture bytes.
- The placement JSON is newline-delimited JSON (one object per line), not a single JSON array/document.
- The first-pass position and rotation values remain in source coordinate space. Axis handedness, units, rotation conversion and world scale still require a known-object validation before placement in Godot.

## Next extraction step

Retrieve the original archive or selectively extract the referenced DAE files and their material/texture dependencies using the exact paths in the index. Prioritize:
1. road geometry from `PalmontROADS` and `PalmontSJROADS`;
2. terrain, cliffs, tunnels, bridges and road-adjacent structures from the two terrain groups;
3. only then secondary props and remaining city-wide groups.

Do not import all 2,097 meshes blindly into the game. First classify the route-critical subset, resolve its material dependencies, validate source transforms, and establish continuous road geometry. Use Godot 4.8's native COLLADA importer for the first import test; keep collision geometry separate from render meshes.

## Reproducible manifest

A generated CSV accompanies this audit outside the repository: `canyon_placement_mesh_manifest.csv`. It records the placement group, referenced mesh name, placement count, original archive size, first source transform and source JSON line for all 2,097 unique references.



## Scope clarification: 2,097 references are not a canyon-only set

The four groups above are broad Palmont road/terrain groups. They include San Juan (`PalmontSJROADS`, `PalmontSJTERRAIN`) and city-wide content. Their 2,097 DAE references are a broad archive inventory, **not** a list of meshes required for one canyon route. Do not extract/import all 2,097 as the canyon.

The separate `CTTOUGEA`/`CTTOUGED` family contains 38 canyon-touge candidate DAE files in the current package. None of those 38 names is referenced by the four groups above, so those groups do not supply their placement transforms. The 38 files' COLLADA texture references resolve to 41 unique DDS files, all already present in the current package.

The full per-object canyon placement data remains unresolved. A new search of the root `nfsc/main/MissionGroup/items.level.json` found two canyon trigger zones: `CTTOUGEA` centered at (-3166.92017, 8882.0918, 683.429138) with scale (3000, 3500, 3000), and `CTTOUGED` centered at (-3175.25049, 12569.1602, 683.429138) with scale (2000, 2500, 3000). These zones were outside the four groups audited above. The three road DAE candidates are centered around local origin, so the zone centers provide plausible route-area anchors and candidate translations. They are not verified mesh transforms: a trigger zone can be larger than its road and its center need not equal the road origin. Candidate bounds and source coordinates are recorded in `canyon_route_zone_anchors.csv` and `canyon_road_candidate_placements.csv`; the reproducible extractor is `tools/build_canyon_zone_anchor_audit.py`. The next step is to validate these candidate anchors in a 3D scene or against a known world-space object, then recover the environment placements. The broad 2,097-reference inventory must remain separate from the canyon-specific route task.

## 2026-12-27: общая трансляция для shared environment assets отклонена

Проверка полноценного проезда в Godot 4.8 выявила, что `TN_CTTOUGED_STUMP_06` при размещении в общем inferred road-root origin создаёт физическое препятствие прямо у пятого route marker. Runtime collider path: `Shared_Route_Environment/TN_CTTOUGED_STUMP_06/base00/start01/Colmesh-1_StaticBody`. Визуальный mesh и `Colmesh-1` этого DAE геометрически совпадают; отключение только collision оставило бы видимую стену и не решило бы ошибку placement.

Следовательно, ранее присвоенная всем 11 shared environment assets confidence `medium-high` была завышена: совпадение локальных bounds с road origin не подтверждает индивидуальные world transforms. Все 11 объектов исключены из candidate scene до получения проверенных placements. Не использовать общий road translation как замену исходным transforms.

Доступный archive index содержит только пути/размеры и не позволяет восстановить transforms. Полный `nfsc.zip` в текущем рабочем контексте не подтверждён как доступный и проверенный архив. Не подменять отсутствующие placements предположениями.

## 2026-12-27: дополнительная проверка исходного рельефа и растительности

Проверены все файлы JSON из уже сохранённого пакета nfsc-canyon-route-source-assets.zip, включая корневые main.level.json, nfsc.forest.json и main.forestbrushes.json.

- main.level.json содержит TerrainBlock с именем theTerrain, исходной позицией [-512, -512, 100], maxHeight: 120 и ссылкой levels/nfsc/theTerrain.ter.
- Файл `theTerrain.ter` позднее был найден внутри вложенного `CanyonTest01.zip` в artifact `legacy-nfsc-canyon-references`; предыдущий archive index действительно не перечислял TER-файлы. Но это общий TerrainBlock основного уровня: позиция [-512, -512, 100], размер 1024, maxHeight 120. Его XY footprint [-512, 512] × [-512, 512] не пересекается с Canyon_03: исходные XTu vegetation origins находятся в X [-4123.197, -2300.359], Y [11608.08, 13009.49], 0 из 1839 точек попадают в footprint. Поэтому этот heightfield не является terrain source Canyon_03 и не может использоваться для посадки её растительности. В Canyon_03 TN по-прежнему присутствуют только два route-specific terrain mesh chunks (Terrain 06 и Terrain 07); полноценный ground source для остальной трассы не найден.
- nfsc.forest.json содержит только 18 экземпляров растительности: 11 tro_bush_small и 7 tro_tree_1_bush_large. Их координаты лежат примерно в диапазонах X [-73.82, -53.23], Y [-60.17, -31.21], Z [123.40, 123.99] и не совпадают с мировыми координатами CTTOUGED route bounds (X примерно [-4115, -2332], Y [11757, 12914] в исходной системе). Эти 18 записей нельзя выдавать за размещение растительности вдоль Canyon.
- main.forestbrushes.json содержит только определения кистей/типов растительности, а не мировые точки размещения.
- В текущем canyon source package по-прежнему подтверждены 609 точных TSStatic placements, 137 PointLight placements и 4 структуры с выведенными по маркерам transforms. 11 отдельных TN_CTTOUGED terrain/rock/stump/lookout/ramp meshes имеют геометрию и текстуры, но индивидуальные исходные world transforms отсутствуют; общая трансляция уже проверена и отклонена из-за пересечения с дорогой.

**Вывод:** восстановление доступного набора точных объектов можно продолжать, но полный исходный рельеф и точную расстановку 11 крупных объектов по текущим архивам восстановить нельзя. Не размещать их приблизительно и не подменять отсутствующий theTerrain.ter искусственным рельефом. Для завершения этого участка нужен исходный levels/nfsc/theTerrain.ter и исходные per-object transforms этих 11 мешей (либо полный экспорт, содержащий эти данные).


## Superseding correction — placement data recovered

The earlier statement that the 11 large TN meshes had no individual world transforms is superseded. The original Canyon_03 COLLADA group DAE files contain the individual node matrices and geometry placements. The 11 asset families are recovered as 501 geometry chunks inside the TN group. Their placement is registered to the current CTTOUGED route by 149 matching catseye markers, using a source Z offset of +148 m (Godot Y +148 m).

The original bridge, Tunnel A, Tunnel B and waterfall are also present in TN and replace the four inferred structures. The complete evidence, per-node manifest and group selection are in [canyon03_recovery_report.md](canyon03_recovery_report.md) and [canyon03_transform_manifest.csv](canyon03_transform_manifest.csv).
