# Техническая база Arcade Racing

Документы подготовки новой версии проекта. Игровая реализация старого процедурного прототипа не является архитектурной основой новой версии.

## Зафиксированный объём

- Движок: Godot 4.8.
- Автомобили первого этапа: Mazda RX-7 FD3S и Dodge Challenger R/T.
- BMW M3 GTR E46 отложен до появления проверенной модели.
- Окружение: извлечённые ресурсы Palmont / NFS Carbon Canyon Touge.
- Физический ориентир: оригинальная PC-версия NFS Underground 1 (2003), исследованная по статическому анализу Speed.exe.
- Приоритет: модульная физика, независимая от визуальных моделей и трассы.

## Документы

- [Инвентаризация ресурсов](resources/asset_inventory.md)
- [Аудит извлечённого каньона](resources/canyon_audit.md)
- [Фактический импорт 38 DAE в Godot 4.8](resources/godot_canyon_import_report.md)
- [Сверка placement JSON с полным индексом оригинального архива](resources/canyon_placement_audit.md)
- [Полный recovery manifest каньона и source transforms](resources/canyon_recovery_manifest.md)
- [Генератор CSV-манифестов Palmont placements](../tools/build_canyon_recovery_manifest.py)
- [Генератор mapping COLLADA texture aliases](../tools/build_canyon_texture_manifest.py)
- [Извлечение CTTOUGEA/CTTOUGED zone anchors](../tools/build_canyon_zone_anchor_audit.py)
- [Проверка целостности canyon resource pack](../tools/validate_canyon_resource_pack.py)
- [Координаты canyon route zones](resources/canyon_route_zone_anchors.csv)
- [Кандидатные world bounds road meshes](resources/canyon_road_candidate_placements.csv)
- [Аудит toolchain и integrity ресурсов](resources/toolchain_integrity_audit.md)
- [Аудит материалов Challenger](resources/challenger_material_audit.md)
- [Внешние texture dependencies из CHALLENGERN.max](resources/challenger_max_texture_dependencies.csv)
- [Сравнение MAX nodes и 3DS objects Challenger](resources/challenger_max_vs_3ds_object_diff.csv)
- [Использование material IDs в Challenger 3DS](resources/challenger_3ds_material_usage.csv)
- [Аудит осей и масштаба автомобилей](resources/vehicle_axis_scale_audit.md)
- [Аудит pivots и расположения колёс RX-7](resources/rx7_pivot_audit.md)
- [Отчёт конвертации 3DS → OBJ](resources/vehicle_conversion_report.md)
- [Manifest объектов Challenger](resources/challenger_mesh_manifest.csv)
- [Исторические hash aliases текстур каньона (все разрешены)](resources/canyon_texture_aliases.txt)
- [Manifest геометрии каньона](resources/canyon_mesh_manifest.csv)
- [Модель физики NFS Underground 1](nfsu1_physics/physics_model.md)
- [Архитектура переноса физики в Godot](godot_physics/port_architecture.md)
- [Спецификации автомобилей](vehicle_specs/vehicle_specs.md)
- [План тестирования физики](testing/physics_test_plan.md)
- [Стандарты подготовки ресурсов](resources/asset_pipeline.md)

## Статус на 2026-12-26

- Исходный ar.zip восстановлен из Library; RX-7 и Challenger повторно проверены на уровне геометрии/UV/текстурных заголовков.
- Challenger имеет UV на всех 38 объектах; назначение 56 материалов 30 TGA ещё не восстановлено. Создан визуальный лист всех 30 текстур.
- RX-7 OBJ и 3DS не имеют UV; требуется UV-развёртка.
- Для RX-7 подтверждены все 164 object pivots; четыре колеса имеют центры на базе 2 425 мм и колее 1 499,947 мм. OBJ сохраняет мировое расположение геометрии, но не сохраняет pivot hierarchy.
- Canyon candidate assets: 38 DAE проаудированы, 295 160 треугольников. Все 204 COLLADA texture-reference occurrences (82 raw strings) сводятся к 41 уникальному DDS; все 41 уже присутствуют в пакете. Все 38 DAE объявляют meter + Z_UP. В корневом MissionGroup найдены trigger zones CTTOUGEA и CTTOUGED с мировыми координатами; подготовлены candidate translations и world bounds road meshes. Это ориентиры, не подтверждённые исходные transforms — требуется проверка в 3D-сцене.
- Отдельный аудит 2 097 ссылок в четырёх Palmont road/terrain groups подтвердил их наличие в полном индексе, но это широкий городской набор, включающий San Juan, а не список ресурсов одной canyon-трассы.
- Документация модели NFSU1 и архитектуры переноса в Godot создана.
- Игровая физика и ресурсные модели ещё не интегрированы. Godot 4.8 и Blender в текущем рабочем окружении отсутствуют, поэтому импорт/UV unwrap не объявляются проверенными.
- Не запускать старый процедурный прототип как критерий готовности новой версии.

## Принципы

1. Исходные архивы не изменять.
2. Не выдавать неподтверждённые характеристики автомобилей за реальные.
3. Сначала использовать штатные средства Godot 4.8.
4. Не строить физику вокруг визуальных мешей.
5. Не делать глобальную «магическую» настройку сцепления: силы рассчитываются на каждом колесе.
6. Все численные параметры должны иметь источник: документация, измерение, спецификация или явно помеченная игровая калибровка.
7. Каждая важная подсистема должна иметь отдельный тест.
