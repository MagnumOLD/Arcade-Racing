# Отчёт конвертации 3DS → OBJ

Дата: 2026-12-26.

## Зачем понадобилась конвертация

Godot 4.8 штатно импортирует glTF, DAE/COLLADA, OBJ и ряд других форматов, но 3DS не входит в список поддерживаемых форматов. Поэтому для исходных 3DS создан небольшой отдельный конвертер в OBJ/MTL. Он используется только на этапе подготовки ресурсов и не является частью runtime игры.

## Конвертер

Временный инструмент `3ds_to_obj.py` реализован на стандартной библиотеке Python. Он:
- читает chunk structure 3DS;
- сохраняет названия mesh objects;
- сохраняет вершины и треугольники;
- сохраняет UV, если они присутствуют;
- сохраняет назначения face material groups;
- считывает smoothing groups и рассчитывает vertex-corner normals;
- записывает OBJ и MTL;
- не назначает текстуры, которых нет в исходном 3DS;
- не меняет исходные оси и единицы измерения.

Инструмент включён в архив подготовленных моделей. До интеграции в постоянный pipeline нужно сохранить его в репозитории и покрыть тестами на всех исходниках.

## Результаты

| Модель | Objects | Source vertices | Faces | UV | Результат |
|---|---:|---:|---:|---:|---|
| Mazda RX-7 | 164 | 23 520 | 39 536 | 0 | OBJ/MTL, UV отсутствуют |
| Challenger R/T | 38 | 12 764 | 17 452 | 12 764 | OBJ/MTL, UV сохранены |

Проверка выходных OBJ через Trimesh:
- обе модели открываются как сцены;
- число faces совпадает с исходным 3DS;
- Challenger сохраняет UV после импорта (импортёр может дублировать вершины на границах материалов/нормалей);
- Mazda по-прежнему без UV, как и исходник.

## Ограничения

- MTL для Challenger использует базовые цвета исходных 3DS materials. В исходном 3DS нет путей к TGA, поэтому текстуры не назначены.
- Для RX-7 UV отсутствуют, значит кузовные текстуры пока нельзя корректно применить.
- Конвертер не делает осевое преобразование, не меняет scale и не исправляет pivots.
- Никакой Godot 4.8 import/visual test пока не выполнен.
- Не считать полученные OBJ финальными игровыми моделями.

## Пакет подготовленных ресурсов

В текущем рабочем сеансе создан отдельный ZIP:
- Mazda RX-7 OBJ/MTL;
- Challenger OBJ/MTL;
- все 30 исходных Challenger TGA;
- Challenger object manifest;
- исходный конвертер;
- README с ограничениями и импортными заметками.

Оригинальные архивы не изменялись. Подготовленные модели не включены в публичный Git-репозиторий автоматически.


## Дополнение: 3DS export Challenger неполный относительно MAX

Повторное чтение `CHALLENGERN.max` показало 48 mesh/object node names против 38 объектов в `CHALLENGERN.3ds`. Совпадают 36 имён; 12 MAX nodes отсутствуют в 3DS, включая `TireRR`, `TireRL`, `TireFL`, per-corner rotors, два brake objects и license/hood-carbon parts. В 3DS присутствуют объединённые `RotorF` и `RotorR`, которых нет под такими именами в MAX.

Поэтому OBJ из 3DS остаётся проверенным по геометрическим totals, но не является полным Challenger asset. Нельзя использовать его как окончательный source для колёс/тормозов без восстановления недостающих частей. MAX также содержит более богатую material metadata и texture dependencies; три external texture basenames отсутствуют в архиве (`CAMARO BRAKELIGHT.tga`, `LICENSE.tga`, `LICENSE MASK.tga`).

Текущая стратегия: оставить 3DS OBJ как reference/backup, а MAX проверить совместимым importer/converter. Если MAX importer не даст надёжную геометрию и transforms, восстановить недостающие части вручную из проверенных source assets, а не считать их присутствующими.


## Mazda RX-7: pivot-preserving GLB generated

A separate `RX7_pivoted.glb` was generated from the audited OBJ plus `rx7_pivot_manifest.csv`. The output contains 164 geometry nodes and all 39 536 source triangles. The four wheel nodes `t01`–`t04` retain their exact pivot centres. Source millimetres and Z-up axes are converted to metres and Godot/glTF axes (X right, Y up, -Z forward).

The GLB was reopened with Trimesh and round-trip checked: 164 geometry nodes, 39 536 triangles, extents 1.9101 × 1.2300 × 4.2878 m, and wheel pivot transforms intact. This is the first pivot-preserving RX-7 scene asset.

Limitations remain: no UVs or textures exist in the source; MTL diffuse colours are provisional; glass opacity is not final; Godot 4.8 import and wheel animation remain untested. See [rx7_pivoted_gltf.md](rx7_pivoted_gltf.md).


## Дополнение: корректная обработка MAT_TRANSPARENCY Challenger

В локальном fallback-конвертере исправлено чтение 3DS material chunk `0xA050`: это процент transparency, а не opacity. Старый код ошибочно записывал его напрямую в MTL `d`, в результате чего 56 материалов становились полностью прозрачными. Теперь `d = 1 - transparency`; все 56 материалов Challenger в исходном 3DS имеют 0% transparency и экспортируются с `d 1.000000`.

После исправления OBJ totals остаются неизменными: 38 объектов, 12 764 вершин, 17 452 граней и 12 764 UV entries. Это устраняет ошибку видимости, но не восстанавливает TGA assignments и недостающие MAX-only nodes. Исправленный конвертер и OBJ/MTL входят в resource-preparation toolkit.
