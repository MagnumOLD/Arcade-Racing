# Аудит извлечённого Canyon Touge

## Источник и текущий пакет

Рабочий пакет: `nfsc-canyon-touge-textures.zip`.

Проверка ZIP:
- 125 entries;
- 152 348 872 байта распакованного содержимого;
- 38 DAE;
- 41 из 82 ссылок на текстуры имеют соответствующий извлечённый файл.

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

82 уникальных COLLADA texture references, 41 найденный файл. Список отсутствующих ссылок находится в `extract-report.txt` внутри архива. Отсутствующие файлы включают асфальт/бетон, shale/cliff, scrub brush, tunnel walls/roof, expansion joint и waterfall textures.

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
