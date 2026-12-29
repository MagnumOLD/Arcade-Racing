# Инвентаризация ресурсов

Дата аудита: 2026-12-26.

## Автомобили

### Mazda RX-7 FD3S

Известные исходники из ранее исследованного архива:

- `NFSC_Mazda_RX-7/mazda rx-7.obj`
- `NFSC_Mazda_RX-7/9124.3ds`
- `NFSC_Mazda_RX-7/20695.jpg` — превью, не доказательство наличия текстур.

Ранее выполненная проверка показала:
- OBJ: приблизительно 23 520 вершин и 39 536 полигонов в предыдущем отчёте; UV-координаты (`vt`) отсутствовали.
- 3DS: около 164 объектов и 101 материал; UV в проверенном файле не обнаружены.
- Имена большинства объектов — обобщённые `EntityXX`; назначение четырёх объектов `t01–t04` требует визуальной проверки.
- Нет подтверждённого комплекта MTL/текстур для OBJ.

Статус: **геометрическая основа, не готова к игровому использованию**. Нужна повторная проверка оригинальных файлов в рабочей среде перед изменениями.

### Dodge Challenger R/T

Известные исходники из ранее исследованного архива:

- `NFSC DODGE CHALLENGER R T/CHALLENGERN.3ds`
- `CHALLENGERN.max`
- `CHALLENGERN.bak`
- 30 TGA-текстур.

Ранее выполненная проверка основного 3DS:
- 38 объектов;
- 12 764 вершин;
- 17 452 полигона;
- 56 материалов;
- UV-координаты присутствуют.
- Объекты включают кузов, интерьер, руль, водителя, колёса, тормозные элементы, капот, крышу, бамперы, оптику, зеркала, окна и спойлер.
- Текстурные пути в 3DS не назначены; материалы имеют имена вида `Material#0`…`Material#55`.
- 30 TGA включают skin/decal 2048×2048, rim, tire, brake disc, interior, headlight, brake light и вспомогательные карты.

Статус: **наиболее перспективная модель для первой интеграции, но не готова**. Требуется таблица material-to-texture и проверка прозрачности/каналов.

### BMW M3 GTR E46

Отложен. Не искать и не интегрировать в рамках текущего этапа. Архитектура должна позволять добавить его позднее отдельным ресурсным пакетом и конфигурацией.

## Каньон Palmont / NFS Carbon

Доступный архив: `nfsc-canyon-touge-textures.zip`.

Проверено содержимое архива:
- 125 ZIP entries;
- 152 348 872 байта распакованных данных (около 145,3 MiB);
- 38 COLLADA DAE;
- 76 COLLADA geometry blocks;
- 678 152 position vertices по массивам COLLADA;
- 295 160 треугольников, подсчитанных по индексным массивам;
- 204 вхождения COLLADA `init_from`, 82 уникальные raw reference strings;
- после hash/path-нормализации это 41 уникальный физический DDS, и все 41 уже присутствуют в пакете;
- JSON-файлы содержат как данные уровня, так и placement groups большого Palmont City.

Важное ограничение: **38 извлечённых DAE не совпадают по basename с именами мешей, на которые ссылаются placement JSON.** Например, в `PalmontROADS/items.level.json` встречаются `RD_CT_ROAD_01.dae`, `RD_CT_ROAD_02.dae` и другие, тогда как в архиве присутствуют `RD_CTTOUGEA_ROAD_01.dae`, `RD_CTTOUGEA_ROAD_02.dae` и `RD_CTTOUGED_ROAD_01.dae`. Прямое сопоставление basename дало 0 совпадений для проверенных CT placement records. Это может означать неполный экспорт, другой набор имён/версий или отсутствующие исходные меши. До разрешения этого расхождения нельзя заявлять, что трасса восстановлена.

В архиве присутствуют:
- дороги-кандидаты;
- мосты;
- тоннели;
- terrain/forest terrain;
- скалы;
- lookout;
- ramp;
- waterfall;
- stump/vegetation;
- DDS-текстуры;
- `main.level.json`, `main.materials.json`, `map.json`, `nfsc.forest.json` и многочисленные `items.level.json`.

Формат некоторых `items.level.json` — JSON Lines (один JSON-объект на строку), а не один JSON-массив. Парсер должен учитывать это.

## DCR Canyon Racer

Файл: `1181888790_nfs_car_carbon_canion_racer_1.dcr`, ранее исследован как Shockwave/Director Afterburner compressed DCR. Он не распаковывается как единый zlib stream. Для 3D cast нужен совместимый инструмент и, вероятно, экспорт W3D через Director 12. Пока никаких геометрических ресурсов из DCR не подтверждено.

## Повторная проверка восстановленного исходного архива

Архив `ar.zip` восстановлен из пользовательской файловой библиотеки и распакован в рабочую папку. Его размер — 9 301 838 байт. Теперь автомобильные исходники доступны для повторного аудита.

### Mazda RX-7 — точные результаты повторной проверки

OBJ:
- 23 520 vertex positions;
- 23 520 normals;
- 39 536 faces;
- UV отсутствуют: нет записей `vt`;
- нет `mtllib` и подключённых материалов;
- одна геометрия при чтении в Trimesh;
- bounds: примерно 1910 × 1230 × 4288 исходных единиц. Вероятно, миллиметровый масштаб, но это нужно подтвердить по размеру колеса/референсу до фиксации scale.

3DS:
- 164 объекта;
- 23 520 вершин;
- 39 536 faces;
- 0 UV coordinates;
- 101 material definitions;
- generic names встречаются часто.
- Счётчики и bounds проверены отдельным 3DS chunk audit; подробный объектный CSV для Mazda ещё не добавлен в репозиторий.

Вывод: две версии имеют сопоставимую базовую геометрию, но ни одна из проверенных не содержит UV. При этом 3DS содержит 164 именованных mesh objects и матрицы pivot/позиционирования. Объекты `t01`–`t04` теперь подтверждены как четыре колеса: у всех материал `tire`, по 288 вершин и 528 faces; центры симметричны, wheelbase по координатам — 2425 исходных единиц. Это совпадает с опубликованной базой RX-7 FD3S (2425 mm), а длина модели около 4288 единиц совпадает с паспортными 4285 mm. Следовательно, для RX-7 исходная единица практически подтверждена как миллиметр; scale factor для Godot — 0.001. Оси исходной модели: X — ширина, Y — длина (передняя часть у малого Y, bonnet; задняя у большого Y, hatch), Z — высота. UV-развёртка всё равно нужна. Справочник размеров: [Mazda RX-7 FD3S brochure/specification](https://www.nengun.com/oem/mazda/rx-7-fd3s/rx-7-november-2000-brochure).

### Challenger — точные результаты повторной проверки

`CHALLENGERN.3ds`:
- 38 объектов;
- 12 764 вершин;
- 17 452 faces;
- 12 764 UV coordinates;
- 56 материалов;
- UV есть у каждого объекта, и количество UV совпадает с количеством вершин.

Объекты включают Body, BumperF/R, Hood, Roof, DoorL/R, Interior, HiInt, Driver, Steering, TireFR, BrakeFR/RR, RotorF/R, HLightL/R, BLight и отдельные элементы стёкол/зеркал.

Важные замечания:
- В модели присутствует один именованный объект `TireFR`, а не четыре отдельные колёсные геометрии; его UV есть. Он выглядит как отдельная геометрия-шаблон колеса с радиусом около 0.376 model units и центром в локальном нуле. Потребуется проверить точку крепления/повторное использование на четырёх позициях при конвертации. Остальные части кузова уже имеют координаты в общей системе модели.
- В 3DS материалы называются `Material#0`…`Material#55`; текстурные map chunks и пути к TGA в этом файле не найдены.
- Все 30 TGA проверены по заголовкам: 24/32-bit, преимущественно 32-bit RLE (TGA type 10) или uncompressed (type 2). Есть skin/decal 2048×2048, interior 512×512, rim 512×512, tire 256×256, light maps, masks и прочие вспомогательные карты.
- `CHALLENGERN.bak` имеет те же totals (38/12 764/17 452/12 764), но размер отличается на 1 байт, а имя объекта `BLight` отличается от `BLightR`. Не считать файлы идентичными без дальнейшего сравнения.
- `CHALLENGERN.max` — OLE/CFB 3ds Max 7.0 scene. Metadata and texture paths are readable; geometry/scene graph remain unparsed.

Подробный объектный manifest: `challenger_mesh_manifest.csv`.

### Контрольные суммы исходников

SHA-256:
- RX-7 OBJ: `10b34171dec41333f6176cf77bcdd3675140ecfa6c3de0de1e252a828e6ff347`
- RX-7 3DS: `318608ab4379375afa4f0ca8beccacdee4026bd05faae664b8ec439daaf16c28`
- Challenger 3DS: `73ee4a8e584b0e8ea9c525aab6e64102df4620abe62d9402005c604e5b705d66`
- Challenger BAK: `eaaa32a217f060d6b4dd67ac1645f380b3a5ba4a7b0f754499132c84843ca488`
- Challenger MAX: `a6085394a5db4ade9b0a2a8ed7824912322d1526103e0ae425f75b25e9652808`
- Canyon Racer DCR: `ff8b295dccec28c7ed8ebd5ff74ae7d734e43be99c04a2e152e9ad9c3606b19e`

Эти SHA-256 относятся к конкретным файлам в восстановленном архиве и позволяют проверить, что оригиналы не изменились.

## Следующие проверки

1. Получить исходный архив RX-7/Challenger в рабочую папку.
2. Проверить SHA-256 исходных файлов и зафиксировать их.
3. Повторить mesh/UV/material audit.
4. Визуально проверить оси, pivots, колёса и комплектность.
5. Для каньона сопоставить все placement `shapeName` с полным набором DAE из исходного архива, а не только с текущими 38 файлами.


## RX-7 pivoted glTF update (2026-12-26)

A pivot-preserving `RX7_pivoted.glb` has now been generated from the audited OBJ and 164-row pivot manifest. It contains 164 geometry nodes and all 39 536 source triangles. Four wheel nodes `t01`–`t04` retain their source pivot centres; the export converts millimetres to metres and Z-up source coordinates to Godot/glTF axes. Trimesh round-trip validation confirmed the object count, triangle count, bounds and wheel transforms.

This is a geometry/pivot preparation asset only. RX-7 still has no UV coordinates or source textures; MTL diffuse colours are provisional, and Godot 4.8 import/wheel animation remain untested. The next step is UV creation and a real Godot import check.


## Original Canyon_03 environment source (2026-12-27)

The complete original Canyon_03 COLLADA group export is now stored under Canyon03/. It contains ten groups, 5,711 geometry instances and 128 DDS textures. All 128 DDS files have complete mip chains after a loss-minimizing repair that preserves existing compressed mip data and appends only missing levels.

The candidate instantiates TN (terrain/structures), XTu (vegetation), XWs/XWu (barriers) and RoadMarkings. The Roads group remains source/reference only because the current road mesh and Colmesh are retained. XOs/XOu/XSs/XSu remain source-only to avoid duplicating the current 609 JSON props.

See [Canyon_03 recovery report](canyon03_recovery_report.md), [transform manifest](canyon03_transform_manifest.csv) and [DDS normalization report](canyon03_dds_normalization_report.json).
