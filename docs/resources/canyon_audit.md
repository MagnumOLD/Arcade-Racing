# Аудит извлечённого Canyon Touge

## Источник и текущий пакет

Рабочий пакет: `nfsc-canyon-touge-textures.zip`.

Проверка ZIP:
- 125 entries;
- 152 348 872 байта распакованного содержимого;
- 38 DAE;
- 82 уникальные исходные texture-reference строки нормализуются в 41 физический DDS-файл; все 41 присутствуют в текущем пакете. Подробная проверка приведена ниже.

## Геометрия

По COLLADA XML:
- 76 geometry blocks в 38 DAE (по два geometry blocks на файл в текущем пакете);
- 678 152 вершинных позиций по float arrays;
- 295 160 треугольников по индексным массивам.

Эти значения — счётчики данных в DAE, а не уникальные вершины после оптимизации Godot и не итоговый runtime draw count. Импортёр может объединять/разделять поверхности и переупорядочивать данные.

### Имеющиеся группы

- Road candidates: `RD_CTTOUGEA_ROAD_01`, `RD_CTTOUGEA_ROAD_02`, `RD_CTTOUGED_ROAD_01`.
- Bridge: `TN_CTTOUGEA_BRIDGE`, `TRN_CTTOUGED_BRIDGEA_01`.
- Tunnels: `TRN_CTTOUGED_TUNNELA_01`, `TRN_CTTOUGED_TUNNELB_01`.
- Terrain/forest terrain: `TN_CTTOUGEA_FORESTTERRAIN_01..05`, `TN_CTTOUGEA_TERRAIN_06/07`, `TN_CTTOUGED_TERRAIN_06/07`.
- Rocks: CTTOUGEA and CTTOUGED rock variants.
- Other: lookout, ramp, stumps, waterfall.

## Текстуры

82 уникальные COLLADA texture-reference строки, но только 41 уникальный физический DDS-файл после нормализации hash/path aliases. Все 41 физический файл присутствуют в текущем пакете; это не 41 отсутствующая текстура.

Не заменять missing textures случайными материалами до выяснения:
1. нет ли соответствующих DDS в полном исходном архиве;
2. не отличаются ли только префиксы hash/регистр/расширение;
3. не является ли часть ссылок ссылками на материалы другого пакета;
4. нет ли исходного texture archive, не попавшего в извлечение.

## Placement data: критическое несоответствие

В `PalmontROADS/items.level.json` есть 530 записей, включая 78 CT-кандидатов. Среди них ссылки вида `RD_CT_ROAD_01.dae`, `RD_CT_ROAD_02.dae` и далее. Имеющиеся в DAE имена начинаются с `RD_CTTOUGEA_` или `RD_CTTOUGED_`. Прямое сравнение basename placement references с 38 извлечёнными DAE не дало совпадений.

В `PalmontTERRAIN/items.level.json` и других группах также присутствуют сотни CT-подобных placement records, которые ссылаются на отсутствующие в текущем пакете DAE. Поэтому JSON не является готовым рецептом размещения именно этих 38 файлов.

### Следствие

Сейчас нельзя:
- автоматически собрать исходную трассу только из текущего ZIP;
- утверждать, что все дорожные сегменты присутствуют;
- назначить transform каждому из 38 DAE на основании прямого имени;
- считать CTTOUGEA и CTTOUGED полными готовыми маршрутами.

## План разрешения

1. Найти полный оригинальный `nfsc.zip`/полный экспорт Meshes, не ограниченный выбранными 38 файлами.
2. Сопоставить все `shapeName` из CT placement groups с фактическими путями мешей.
3. Проверить правила преобразования координат Torque/BeamNG в Godot (оси, handedness, единицы, rotationMatrix).
4. Проверить один известный объект вручную и подтвердить transform.
5. После этого собрать автоматический placement manifest.
6. Сверить road graph и геометрию в тестовой сцене.
7. Только после проверки непрерывности дороги готовить игровые коллизии.

## Подробные manifests

- `canyon_mesh_manifest.csv` — каждый из 38 DAE, число geometry blocks, position vertices, triangles, material symbols и размер исходного файла.
- `canyon_missing_texture_refs.txt` — точный список 41 неразрешённой texture reference.

## Импорт в Godot

Предпочтительный порядок:
- сначала импортировать исходный DAE как сцену штатным импортёром Godot 4.8;
- сравнить число объектов/поверхностей и отображение материалов;
- не конвертировать DAE массово в GLB до проверки;
- проверить корректность UV, normals, scale и transforms;
- коллизии дороги создавать отдельным упрощённым представлением, а не автоматически делать каждую визуальную поверхность сложным collision mesh.


## Дополнение от 2026-12-26: полный индекс placement references

Полный индекс исходного архива восстановлен из GitHub Actions artifact. Сверка четырёх групп `PalmontROADS`, `PalmontTERRAIN`, `PalmontSJROADS`, `PalmontSJTERRAIN` подтвердила 2 097 placement records и 2 097 уникальных DAE paths. Все 2 097 путей существуют в полном индексе; суммарный индексный размер файлов — 638 137 519 байт (~608,6 MiB).

Важно: существующие 38 DAE из семейства `CTTOUGEA/CTTOUGED` не являются комплектом для этих четырёх групп. Размещаемые группы ссылаются на отдельные ресурсы вроде `RD_CT_ROAD_01.dae`. Индекс содержит только имена и размеры, а не содержимое мешей. Для фактического извлечения по-прежнему нужен полный оригинальный архив или полный экспорт.

Подробные списки и исходные transforms: [canyon_recovery_manifest.md](canyon_recovery_manifest.md). Генератор CSV: [build_canyon_recovery_manifest.py](../../tools/build_canyon_recovery_manifest.py).


## Дополнение: проверка texture aliases для 38 CTTOUGEA/CTTOUGED DAE

Повторный разбор всех COLLADA `init_from` исправил прежний вывод о 41 отсутствующей текстуре:

- 204 вхождения `init_from` в 38 DAE;
- 82 уникальные исходные строки ссылок;
- после нормализации путей и hash-префиксов — 41 уникальный физический DDS-файл;
- все 41 DDS присутствуют в текущем ZIP-пакете и находятся в индексе оригинального архива.

Таким образом, 41 «неразрешённая» ссылка была альтернативной hash/path-записью той же текстуры, а не отсутствующим файлом. Текущий набор текстур для этих 38 DAE полон по их COLLADA `init_from` ссылкам. Полный построчный mapping строится скриптом [build_canyon_texture_manifest.py](../../tools/build_canyon_texture_manifest.py).

Дополнительная проверка COLLADA metadata: все 38 DAE используют `unit meter=1`, `Z_UP`, по два geometry blocks и один верхнеуровневый scene node с identity matrix. Это подтверждает единицы метра и локальную identity-матрицу экспорта, но не подтверждает корректность импорта/ориентации в Godot — это ещё предстоит проверить.


## Геометрия road candidates

38 DAE делятся на 22 файла семейства `CTTOUGEA` и 16 файлов `CTTOUGED`. Все 38 имеют по два geometry blocks, один верхнеуровневый scene node с identity matrix, `unit meter=1` и `Z_UP`.

Три road mesh имеют следующие размеры bounding box (по исходным позициям вершин, метры согласно COLLADA metadata):

| Mesh | Triangles | Extent X × Y × Z |
|---|---:|---:|
| `RD_CTTOUGEA_ROAD_01` | 14 600 | 1 234 × 1 149 × 418 м |
| `RD_CTTOUGEA_ROAD_02` | 10 712 | 1 235 × 678 × 265 м |
| `RD_CTTOUGED_ROAD_01` | 25 312 | 1 801 × 1 172 × 683 м |

Top-down preview показывает форму дорожной геометрии, но это диагностический vertex plot, а не визуализация готового уровня. Два A-road mesh перекрываются в XY-проекции, однако ближайшие перекрывающиеся вершины разнесены по Z минимум примерно на 79 м. Нельзя сплющивать их или считать дубликатами.

A/D route assignment, реальная стыковка road meshes и размещение окружения пока не подтверждены. Требуется импорт в Godot и проверка 3D-геометрии.


## Дополнение от 2026-12-26: обнаружены координаты зон двух Canyon Touge

В корневом `nfsc/main/MissionGroup/items.level.json` найдены две записи класса `Zone`, которые не попадали в предыдущую выборку четырёх Palmont placement-групп:

| Зона | Центр X, Y, Z (м) | Размер Scale X, Y, Z |
|---|---:|---:|
| CTTOUGEA | -3166.92017, 8882.0918, 683.429138 | 3000, 3500, 3000 |
| CTTOUGED | -3175.25049, 12569.1602, 683.429138 | 2000, 2500, 3000 |

Обе записи имеют identity rotation. Это реальные world-space координаты mission zones из JSON, а не вычисленные позиции мешей.

Важное новое наблюдение: все три road DAE имеют геометрию, симметрично расположенную вокруг локального origin (границы X/Y/Z почти равны по модулю). Это согласуется с возможностью использовать центр соответствующей зоны как кандидат на translation:
- `RD_CTTOUGEA_ROAD_01.dae` и `RD_CTTOUGEA_ROAD_02.dae` — кандидатный anchor CTTOUGEA;
- `RD_CTTOUGED_ROAD_01.dae` — кандидатный anchor CTTOUGED.

Для первичной проверки построены candidate world bounds в `canyon_road_candidate_placements.csv`. Они остаются **гипотезой**, а не восстановленными исходными transforms: trigger zone может быть шире трассы и её центр не обязан совпадать с origin road mesh. Нельзя считать эту трансляцию подтверждённой до проверки в оригинальном/совместимом редакторе и визуального сопоставления с известным размещённым объектом.

Файлы:
- `canyon_route_zone_anchors.csv` — точные исходные координаты двух зон;
- `canyon_road_candidate_placements.csv` — локальные bounds и candidate world bounds трёх road meshes;
- генератор: [build_canyon_zone_anchor_audit.py](../../tools/build_canyon_zone_anchor_audit.py).

Это сужает поиск размещения: теперь известны отдельные мировые области обоих Touge-маршрутов, хотя полный набор transforms окружения и подтверждённая привязка дорожной геометрии всё ещё отсутствуют.


## Дополнение от 2026-12-26: фактический импорт в Godot 4.8

Проведён headless import test всех 38 DAE в отдельном временном проекте Godot 4.8. Все сцены загрузились и инстанцировались без ошибок.

Итог по импортированным Godot Mesh resources:
- 38 DAE scenes;
- 76 MeshInstance3D nodes;
- 230 surfaces;
- 683 158 vertex entries;
- 227 652 triangles;
- UV присутствуют на всех 230 surfaces;
- normals присутствуют на всех 230 surfaces.

Выявлена причина прежних missing-texture errors: COLLADA-файлы содержали абсолютные Windows paths `E:/CARBON_MAP/textures` и `E:/Blender/Carbon/Textures`. Соответствующие DDS присутствуют, но Godot не мог разрешить старые пути. В тестовой копии все 204 `init_from` ссылки нормализованы к относительным `../Textures/...` путям; после этого missing-resource errors отсутствуют. Исходный ZIP и исходные DAE не менялись.

Фактические triangle counts road meshes в Godot:
- `RD_CTTOUGEA_ROAD_01`: 10 718;
- `RD_CTTOUGEA_ROAD_02`: 7 920;
- `RD_CTTOUGED_ROAD_01`: 18 720.

Эти значения расходятся с прежней оценкой по raw COLLADA index arrays (14 600 / 10 712 / 25 312). Для runtime использовать пока Godot counts; старый способ подсчёта требует отдельной сверки.

Полный отчёт: [godot_canyon_import_report.md](godot_canyon_import_report.md). Скрипт проверки: [godot_canyon_import_check.gd](../../tools/godot_canyon_import_check.gd). Нормализатор texture paths: [normalize_canyon_dae_texture_paths.py](../../tools/normalize_canyon_dae_texture_paths.py).

Импорт геометрии и текстурных ресурсов подтверждён. Это ещё не подтверждает placement, стыковку road meshes, коллизии или готовность трассы к езде.


Дополнительно созданы две road-only candidate scenes в Godot-ready пакете: `CTTOUGEA_roads_candidate.tscn` и `CTTOUGED_road_candidate.tscn`. Обе сцены загружаются и инстанцируются в Godot 4.8; CTTOUGEA candidate main scene также успешно запускается headless. Это даёт проверяемую точку для визуальной проверки относительного положения дорожных мешей, но не подтверждает, что zone-centre translations совпадают с исходными transforms.


## Дополнительные дорожные ресурсы TNDRIFTC Touge

Повторная сверка полного индекса исходного NFSC-архива выявила ещё два дорожных меша, не входивших в первоначальные 38 DAE:
- `RD_TNDRIFTC_TOUGE_01.dae` — 10,124 triangles, 1,247.416 × 737.166 × 226.422 м;
- `RD_TNDRIFTC_TOUGE_02.dae` — 16,936 triangles, 827.800 × 1,389.820 × 314.487 м.

Оба DAE объявляют meter=1 и Z_UP. Их названия соответствуют зоне `TNDRIFTC` в `main/MissionGroup/items.level.json`, центр которой: (4094.00391, 8444.29199, 683.429138) в исходной системе координат. Перевод в Godot Y-up: (4094.00391, 683.429138, -8444.29199).

Из полного архива восстановлены оба меша, 121 связанная DDS-карта и все 44 JSON-файла для дальнейшего исследования. В JSON не найдено прямых упоминаний имён этих DAE или строки `TNDRIFTC_TOUGE`; поэтому zone-centre placement остаётся кандидатом, а не подтверждённым transform.

Godot 4.8 успешно импортировал оба DAE после нормализации 11 текстурных ссылок: 4 MeshInstance3D, 22 surfaces, 27,060 triangles, UV на 22/22 surfaces, normals на 22/22 surfaces. Candidate scene успешно запускается headless. Это подтверждает пригодность мешей к импорту, но не подтверждает стыковку двух частей или полный маршрут.

## Критическая корректировка от 2026-12-27: shared environment transforms не подтверждены

Полноценный headless-тест проезда CTTOUGED в Godot 4.8 остановил обе машины у пятого route marker. Для Challenger Godot сообщил точный collider path: `Shared_Route_Environment/TN_CTTOUGED_STUMP_06/base00/start01/Colmesh-1_StaticBody`. Этот объект физически пересекается с дорожной зоной в текущей сцене. Проверка исходного DAE показала, что его визуальная геометрия и `Colmesh-1` совпадают (4 470 вершин, 1 490 треугольников); это не отдельный безопасный collision proxy.

Причина — не подтверждённая гипотеза сборщика: все 11 shared environment DAE были помещены в один и тот же inferred road-zone origin. Общие локальные bounds вокруг origin не доказывают, что каждому объекту подходит одна и та же мировая трансформация. Поэтому все 11 shared environment meshes исключены из Godot candidate до восстановления индивидуальных исходных transforms. Их файлы сохранены в исходном пакете; исключение из сцены не означает, что эти assets ненужны.

Road mesh продолжает использовать собственный исходный `Colmesh-1` как единственную дорожную коллизию; дополнительный дублирующий collider, созданный из render mesh, удалён. Road anchor и полный маршрут пока остаются provisional: 149 route markers покрыты road collision, но full-route drive test ещё не пройден.

Полный оригинальный `nfsc.zip` не считается доступным/проверенным источником placements. `nfsc-archive-index.zip` — индекс имён и размеров, не содержимое мешей и не индивидуальные transforms. Не восстанавливать положения 11 объектов догадками.


## Superseding correction — original Canyon_03 transforms recovered

The preceding 2026-12-27 conclusion that the 11 large meshes lacked recoverable placements is superseded. The original Canyon_03 COLLADA scene groups were recovered from CanyonTest01.zip. Their per-node matrices restore the individual transforms, including the 11 large TN asset families, bridge, Tunnel A/B and waterfall. The legacy DAE scene is registered to the current route using all 149 catseye markers, with a verified Godot offset of (0, 148, 0) and a 3D p95 residual of 3.396 m.

The full group counts, texture repair, source provenance and selected candidate groups are documented in [the Canyon_03 recovery report](canyon03_recovery_report.md). The route-specific terrain is present in the recovered TN group; the missing global theTerrain.ter file is no longer a blocker for this route. Do not reuse the earlier common-transform placement or the marker-cluster approximations.
