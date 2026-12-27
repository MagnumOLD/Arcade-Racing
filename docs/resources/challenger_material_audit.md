# Challenger R/T — аудит материалов и текстур

## Геометрия и материалы

Исходник `CHALLENGERN.3ds` содержит:
- 38 mesh objects;
- 12 764 vertices;
- 17 452 faces;
- 12 764 UV coordinates;
- 56 material definitions.

Каждый из 38 объектов имеет UV coordinates, и количество UV совпадает с количеством вершин.

Материалы в 3DS названы `Material#0`…`Material#55`. В разобранной структуре 3DS найдены material color/shading chunks, но не найдены texture-map chunks с путями к TGA. Следовательно, соответствие материал → изображение нельзя автоматически восстановить из этого 3DS-файла.

## TGA inventory

Все 30 TGA имеют корректно читаемые 18-byte TGA headers. Форматы:
- type 2 — uncompressed true-color;
- type 10 — RLE true-color;
- преимущественно 32-bit, два 24-bit файла.

| Файл | Размер | Глубина | Тип |
|---|---:|---:|---:|
| CHALLENGERN SKIN.tga | 2048×2048 | 32-bit | RLE |
| CHALLENGERN DECALS.tga | 2048×2048 | 32-bit | RLE |
| CHALLENGERN INTERIOR.tga | 512×512 | 32-bit | RLE |
| CHALLENGERN RIM.tga | 512×512 | 32-bit | RLE |
| CARBON.tga | 512×512 | 32-bit | RLE |
| CHALLENGERN BADGING.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BADGING MASK.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BADGING NORMAL.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN MISC.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN MISC MIRROR.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT GLASS.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT MASK.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT GLASS.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT MASK.tga | 256×128 | 32-bit | RLE |
| TIRE.tga | 256×256 | 32-bit | uncompressed |
| TIRE MIRROR.tga | 256×256 | 32-bit | RLE |
| TIREBACK.tga | 128×128 | 32-bit | uncompressed |
| BRAKDISC.tga | 128×128 | 32-bit | uncompressed |
| DRIVER.tga | 256×256 | 32-bit | uncompressed |
| DRIVER CUTOUT.tga | 256×256 | 32-bit | uncompressed |
| ENGINE.tga | 128×128 | 32-bit | RLE |
| DOORLINE.tga | 64×32 | 32-bit | uncompressed |
| DOORLINE MASK.tga | 64×32 | 32-bit | RLE |
| WINDOW FRONT.tga | 746×746 | 32-bit | RLE |
| WINDOW FRONT MASK.tga | 746×746 | 32-bit | RLE |
| WINDOW MASK.tga | 8×8 | 32-bit | uncompressed |
| WDEFROST.tga | 128×128 | 24-bit | uncompressed |
| BOTTOM.tga | 256×128 | 24-bit | uncompressed |

## Alpha channel audit

Проверка фактической alpha-гистограммы всех TGA показала, что 32-bit не означает автоматически прозрачную текстуру:
- большинство основных карт полностью opaque (alpha=255);
- `DRIVER CUTOUT.tga` имеет alpha 0/255 и является явной cutout mask;
- `DOORLINE.tga` и `DOORLINE MASK.tga` содержат много промежуточных alpha значений;
- `BRAKDISC.tga` содержит небольшое количество прозрачных/полупрозрачных пикселей;
- несколько файлов с названием MASK имеют полностью opaque alpha, следовательно маска может находиться в RGB-каналах, а не в alpha.
- 24-bit `BOTTOM.tga` и `WDEFROST.tga` не имеют alpha channel.

Перед настройкой прозрачности в Godot нужно проверить именно RGB/alpha назначение каждого файла, а не ориентироваться только на имя и bit depth.

## Следующий этап сопоставления

1. Получить визуальный обзор 30 текстур (contact sheet) и отдельно проверить alpha channels.
2. Получить надёжное отображение face/material indices для каждого объекта.
3. Проверить, есть ли исходная таблица назначений в `CHALLENGERN.max`. Этот файл — бинарный 3ds Max compound file; простого поиска строк недостаточно.
4. Если MAX содержит исходные назначенные карты, экспортировать scene из совместимого 3ds Max runtime или другого проверенного инструмента.
5. Если назначений нет, сопоставлять UV islands и изображения вручную по визуальному соответствию.
6. Не назначать одну skin texture всем 56 материалам: маски, стекло, фары, интерьер, резина и металл требуют разных режимов.

## Важное

Не менять оригинальные TGA. Любая конвертация для Godot должна сохранять исходный файл и создавать отдельную импортируемую копию. Alpha channel проверить до выбора режима прозрачности/roughness.


## Дополнение: чтение metadata из CHALLENGERN.max

Файл `CHALLENGERN.max` оказался OLE/CFB scene 3ds Max 7.0. Из его `Scene` stream извлечены внешние texture paths и семантические material/object labels.

Метаданные MAX указывают 50 объектов, 16 160 вершин и 21 628 граней. Отдельный `CHALLENGERN.3ds` содержит 38 объектов, 12 764 вершин и 17 452 грани. Это реальное расхождение; пока неизвестно, какие части потеряны/объединены при 3DS export. MAX содержит более подробный набор имён объектов, включая отдельные двери, стёкла, роторы, тормозные детали и номерные пластины.

Texture dependencies:
- 56 TGA path occurrences;
- 20 уникальных path/basename pairs;
- 17 уникальных basenames присутствуют в `ar.zip`;
- 3 отсутствуют: `CAMARO BRAKELIGHT.tga`, `LICENSE.tga`, `LICENSE MASK.tga`.

Большинство absolute paths указывают на каталоги других автомобилей, но их basename-файлы находятся в исходном архиве: `BOTTOM`, `BRAKDISC`, `TIREBACK`, `TIRE`, `CARBON`, `DOORLINE`, `DOORLINE MASK`, `DRIVER`, `WINDOW MASK`, `WDEFROST` и другие. Это подтверждает наличие изображений, но не доказывает, что автор намеренно использовал именно эти чужие car textures.

MAX Scene содержит семантические labels: `Body paint`, `Decals`, `BackLights Glass`, `Misc`, `Bottom`, `HeadLights Glass`, `DoorLine`, `Driver`, `Interior`, `HeadLights`, `Windows`, `Defrost`, `Brake Disc`, `Rotor`, `Tire Back`, `Tire`, `Brake Pads Right/Left`, `Carbon`, `Hood Carbon`, `License`.

`CHALLENGERN BRAKELIGHT.tga`, `CHALLENGERN BRAKELIGHT GLASS.tga` и `CHALLENGERN BRAKELIGHT MASK.tga` присутствуют и могут быть кандидатами для проверки вместо отсутствующего Camaro brake-light reference, но прямое соответствие channel/material пока не доказано. Для `LICENSE.tga` и `LICENSE MASK.tga` прямых замен в архиве нет. Ничего не подменять автоматически.

Этот этап прочитал OLE metadata и зависимости, но не декодировал proprietary scene graph, per-face material assignments, node transforms или geometry. Для использования MAX как canonical geometry source требуется проверить совместимый importer. Пока OBJ из 3DS остаётся единственным geometry export, проверенным по totals.


## Сравнение MAX scene nodes с 3DS export

Из `Scene` stream MAX извлечены 48 mesh/object node names. С объектами 3DS export совпадают 36 имён; 12 MAX nodes отсутствуют в 3DS, а 2 объекта 3DS (`RotorF`, `RotorR`) не имеют прямых одноимённых узлов в MAX.

Критичные MAX-only части:
- три дополнительных колеса: `TireRR`, `TireRL`, `TireFL` (в 3DS есть только `TireFR`);
- четыре per-corner rotor nodes: `RotorFR`, `RotorRR`, `RotorRL`, `RotorFL` (в 3DS вместо них только `RotorF` и `RotorR`);
- `BrakeFL`, `BrakeRL`;
- `Hood Carbon`, `LicenseF`, `LicenseR`.

Это значит, что 3DS export не является полным эквивалентом MAX scene. Для дальнейшей интеграции Challenger нельзя считать один объект `TireFR` полной четырёхколёсной геометрией без восстановления трёх остальных колёс и их позиций. MAX остаётся более полным источником структуры, но пока не конвертирован и его node transforms не восстановлены.

Полная таблица сравнения: [challenger_max_vs_3ds_object_diff.csv](challenger_max_vs_3ds_object_diff.csv).


## Кандидат для импорта MAX: MaxDrop

Найден актуальный независимый Blender importer [MaxDrop 1.3.0](https://jsiovn.github.io/maxdrop/), выпущенный 2026-12-24. Требует Blender 4.2+. Заявленная поддержка включает Editable Mesh/Poly, vertices/faces, material IDs, UV channels, smoothing groups, instances, hierarchy, scene units, Standard/Physical/Multi-Sub-Object materials и texture maps. Для старых сцен предусмотрен выбор text encoding для 3ds Max 2012 и старше.

Это наиболее перспективный следующий способ проверить `CHALLENGERN.max`, но он **не тестировался на нашем файле 3ds Max 7.0**. Сам проект предупреждает, что версия 1.3.0 ещё не полная: часть modifiers/maps/lights упрощается или пропускается. Поэтому импорт должен быть проверен по объектам, колёсам, transforms, UV, material slots и найденным текстурам до использования результата в игре.

План проверки: импортировать копию `CHALLENGERN.max` через MaxDrop с Units=Auto и доступной папкой TGA; сохранить текст MaxDrop Report; сравнить число объектов/вершин/граней с MAX metadata и 3DS export; отдельно проверить 4 wheel nodes и transforms; экспортировать в glTF только после успешной сверки. Если MaxDrop не поддержит Max 7.0 или потеряет нужные части, не считать его результат canonical.


## Face-to-material usage in the 3DS export

The converted 3DS OBJ contains 81 object/material face groups across 38 objects and uses 41 of the 56 exported material slots. The per-object face counts and provisional MTL diffuse colours are recorded in [challenger_3ds_material_usage.csv](challenger_3ds_material_usage.csv).

This table preserves the actual 3DS assignment evidence, but it does not identify which `Material#N` corresponds to each semantic MAX material label. Do not infer the final texture assignment from material IDs alone. When the MAX scene is imported with a compatible reader, compare its material channels/face IDs against this CSV.


## Дополнение от 2026-12-26: исправлена прозрачность fallback OBJ/MTL

При повторной проверке обнаружена ошибка в локальном конвертере 3DS → OBJ. Chunk `0xA050` в 3DS — это `MAT_TRANSPARENCY`, то есть процент прозрачности, а не opacity. Старый конвертер записывал его значение напрямую в MTL `d`, из-за чего все 56 материалов получили `d 0.000000` и выглядели полностью прозрачными.

Исправление: `opacity = 1 - transparency`. В исходном `CHALLENGERN.3ds` все 56 материалов имеют 0% transparency, поэтому корректный MTL содержит `d 1.000000` для всех 56 материалов. OBJ/MTL пересобраны; geometry/UV totals не изменились: 38 объектов, 12 764 вершин, 17 452 грани, 12 764 UV entries, 81 object/material face group.

Исправленный конвертер `tools/3ds_to_obj.py`, regenerated OBJ/MTL и corrected face-group CSV включены в resource-preparation toolkit. Это исправляет только прозрачность и делает fallback геометрию видимой. Texture maps всё ещё не назначены, семантическая связь Material#N с MAX material labels не восстановлена, а 3DS export всё ещё не содержит полный набор MAX nodes/колёс. Поэтому Challenger пока не принят как финальная модель.


## Correction verified during the 2026-12-27 continuation

The earlier note above described the transparency fix, but a fresh inspection of the supplied prepared archives showed that their bundled Challenger MTL still contained 56 entries of `d 0.000000`. The converter was also absent from the GitHub branch despite being present in the supplied preparation ZIP. Both gaps are now addressed:

- `tools/3ds_to_obj.py` is committed to `resource-preparation`; 3DS `MAT_TRANSPARENCY` is inverted when writing Wavefront MTL `d` (opacity).
- `tools/test_3ds_to_obj_transparency.py` covers integer and float transparency chunks (0%, 50%, 75%, 100%, and float input).
- Challenger `CHALLENGERN.3ds` was reprocessed with the corrected converter: 38 objects, 12,764 source vertices, 17,452 faces, 12,764 UV entries and 56 materials. All 56 MTL opacity values are now `d 1.000000`, matching the source's 0% transparency.
- The original archives were not modified. A separate corrected working package was generated and attached in the ChatGPT conversation: SHA-256 `b86a71a09ea49b5b347bd135058f136138dd66553aa12801cb292c6962690806`.

This corrects the fallback OBJ/MTL only. It does not complete the canonical MAX import, restore texture assignments, or validate the vehicle in Godot.


## Actual reconversion result (2026-12-27)

The source `Arcade-Racing-Challenger-MaxDrop-test-pack.zip` was materialized from the user's Library and CRC-checked. A fresh run against the actual `CHALLENGERN.3ds` confirmed the repository converter's corrected transparency logic: 38 source objects, 12,764 vertices, 17,452 faces, 12,764 UV coordinates, 56 materials, and 81 face/material groups. Trimesh reads the exported OBJ as 41 geometry groups because material splits create additional groups; all 41 carry UVs. All 56 MTL opacity entries are `d 1.000000`.

Important correction: the older `Arcade-Racing-prepared-vehicles-stage2.zip` still contains an outdated bundled converter and stale Challenger MTL with `d 0.000000`. Do not use that embedded converter/output. The corrected converter is the repository version `tools/3ds_to_obj.py`; a fresh corrected fallback OBJ/MTL was generated in the current work session. The standalone reconversion report is [challenger_3ds_reconversion_2026-12-27.md](challenger_3ds_reconversion_2026-12-27.md).

The source `CHALLENGERN.max` has not yet been imported; the above is only a verified 3DS fallback reconversion, not completion of the canonical Challenger model.


## Реальный импорт CHALLENGERN.max и восстановление материалов (2026-12-27)

Файл CHALLENGERN.max импортирован через MaxDrop 1.3.0 в Blender 4.5.13 LTS. Результат экспортирован в GLB и проверен в Godot 4.8.

- После удаления одного служебного LightFX marker осталось 48 реальных mesh objects; 16 135 vertices, 21 596 polygons; UV присутствуют на всех 48 объектах.
- Восстановлены четыре отдельных колеса TireFR/TireFL/TireRR/TireRL, четыре rotor и четыре brake-pad объекта. Wheel nodes сохранены в GLB.
- Размеры после axis/unit correction: примерно 2.214 × 5.033 × 2.040 м (ширина × длина × высота в Blender Z-up). Четыре identity-axis nodes Driver, Hood, Interior и USpoiler исправлены; исходные geometry nodes не заменялись 3DS fallback.
- Для колёс назначены отдельные Tire и Rim материалы по радиусу в корректной локальной плоскости колеса: на каждом колесе 612 tire faces и 403 rim faces.
- Создано 18 семантических материалов и 52 material slots на 48 mesh objects. Загружено 19 уникальных texture files; в GLB встроено 19 images/textures. Body paint atlas собран из SKIN + DECALS + BADGING; маски стекла, defrost, doorline и driver cutout запечены в RGBA PNG, чтобы glTF экспортировал их без потери compositing nodes.
- В GLB семь материалов имеют BLEND: BacklightGlass, HeadlightGlass, Window, RearGlass, DoorLine, Driver и BrakeDisc. BodyPaint, Chrome, Tire и Rim остаются OPAQUE.
- Godot 4.8 validation: PASS — 48 MeshInstance3D, 52 surfaces, 18 materials, 16 textured materials; все четыре wheel nodes найдены.

### Разрешение расхождения по 56 материалам и отсутствующим картам

Число 56 относится к generic Material#0…Material#55 в 3DS fallback export. Импорт canonical CHALLENGERN.max через MaxDrop показал 12 исходных semantic materials и 21 исходный slot, а не 56 именованных MAX slots. После ручного восстановления semantic maps результат содержит 18 материалов и 52 слота. Поэтому нельзя честно утверждать, что восстановлены 56 исходных MAX slots: в MAX source такого набора именованных slots не обнаружено.

В исходном пакете отсутствуют LICENSE.tga и LICENSE MASK.tga; LicenseF/LicenseR используют нейтральный placeholder, без выдуманной текстуры. Также отсутствует CAMARO BRAKELIGHT.tga; для Challenger задних фонарей используются собственные CHALLENGERN BRAKELIGHT maps. Текстуры license plate остаются единственным заметным material gap.

Готовый engine-validated output: `CHALLENGERN_maxdrop_diagnostic.glb` (textures embedded). Имя пока сохраняет суффикс diagnostic, поскольку отсутствующие license maps и расхождение 56 generic 3DS definitions / MAX semantic slots документированы отдельно.
