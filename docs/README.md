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
- [Фактический импорт canyon DAE в Godot 4.8](resources/godot_canyon_import_report.md)
- [Godot candidate road scenes CTTOUGEA/CTTOUGED](../tools/canyon_candidate_preview/README.md)
- [Recovered TNDRIFTC Touge road candidate](../tools/touge_road_preview/README.md)
- [Godot import validator for TNDRIFTC roads](../tools/godot_touge_import_check.gd)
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
- [Аудит осей и масштаба автомобилей](resources/vehicle_axis_scale_audit.md)
- [Аудит pivots и расположения колёс RX-7](resources/rx7_pivot_audit.md)
- [Отчёт конвертации 3DS → OBJ](resources/vehicle_conversion_report.md)
- [Manifest объектов Challenger](resources/challenger_mesh_manifest.csv)
- [Исторические hash aliases текстур каньона (все разрешены)](resources/canyon_texture_aliases.txt)
- [Manifest геометрии каньона](resources/canyon_mesh_manifest.csv)
- [Модель физики NFS Underground 1](nfsu1_physics/physics_model.md)
- [Манифест исходных файлов, контрольные суммы и проверка версии Speed.exe](nfsu1_physics/source_manifest.md)
- [Результаты анализа фактической сборки Speed.exe: колёса, руление и распределение момента](nfsu1_physics/current_exe_analysis.md)
- [Единая машинно-читаемая база функций, структур, таблиц и формул NFSU1](../research_data/nfsu1/research_base.json)
- [Сырые таблицы шинных кривых из Speed.exe](../research_data/nfsu1/lateral_curve_tables_raw.csv)
- [Таблица скорости и коэффициента сопротивляющей силы кузова](../research_data/nfsu1/body_velocity_force_curve.csv)
- [Повторяемое извлечение исходной базы CarTypeInfo](../tools/nfsu1_research/extract_source_baseline.py)
- [Обязательный рабочий процесс исследования NFSU1](nfsu1_physics/research_workflow.md)
- [Реестр прогресса и защита от повторного исследования NFSU1](nfsu1_physics/research_status.md)
- [Архитектура переноса физики в Godot](godot_physics/port_architecture.md)
- [Спецификации автомобилей](vehicle_specs/vehicle_specs.md)
- [План тестирования физики](testing/physics_test_plan.md)
- [Стандарты подготовки ресурсов](resources/asset_pipeline.md)

## Статус на 2026-12-26

- Исходный ar.zip восстановлен из Library; RX-7 и Challenger повторно проверены на уровне геометрии/UV/текстурных заголовков.
- Challenger имеет UV на всех 38 объектах; назначение 56 материалов 30 TGA ещё не восстановлено. Исправлена ошибка fallback 3DS→MTL: 0% MAT_TRANSPARENCY теперь правильно даёт opacity 1.0; это не восстанавливает texture maps или недостающие MAX nodes.
- RX-7 OBJ и 3DS не имеют UV; требуется UV-развёртка.
- Для RX-7 подтверждены все 164 object pivots; четыре колеса имеют центры на базе 2 425 мм и колее 1 499,947 мм. OBJ сохраняет мировое расположение геометрии, но не сохраняет pivot hierarchy.
- Canyon: первоначальные 38 DAE успешно импортированы в Godot 4.8; 76 MeshInstance3D, 230 surfaces, 227 652 imported triangles; все surfaces имеют UV и normals. Дополнительно из полного NFSC-архива восстановлены два RD_TNDRIFTC_TOUGE road meshes, 121 связанных DDS-карт и 44 JSON. Два новых DAE успешно импортированы отдельно в Godot 4.8: 4 MeshInstance3D, 22 surfaces, 27 060 triangles, UV и normals на всех surfaces. Прямых placement transforms для TNDRIFTC road meshes в JSON нет; их размещение по zone centre остаётся кандидатом.
- Отдельный аудит 2 097 ссылок в четырёх Palmont road/terrain groups подтвердил их наличие в полном индексе, но это широкий городской набор, включающий San Juan, а не список ресурсов одной canyon-трассы.
- Документация модели NFSU1 и архитектуры переноса в Godot создана.
- Godot 4.8 проверен через GitHub Actions: основной проект запускается; все 38 canyon DAE импортированы в отдельном тестовом проекте. Blender 4.5.13 + MaxDrop 1.3.0 smoke test пройден; фактический unwrap script проверен на синтетической машине с четырьмя wheel pivots, MaxDrop импортировал шесть representative .max fixtures. Реальный RX-7 GLB и конкретная Challenger MAX сцена ещё не обработаны: исходные бинарные файлы пока не переданы CI runner. Игровая физика и ресурсные модели не интегрированы.
- Не запускать старый процедурный прототип как критерий готовности новой версии.

## Принципы

1. Исходные архивы не изменять.
2. Не выдавать неподтверждённые характеристики автомобилей за реальные.
3. Сначала использовать штатные средства Godot 4.8.
4. Не строить физику вокруг визуальных мешей.
5. Не делать глобальную «магическую» настройку сцепления: силы рассчитываются на каждом колесе.
6. Все численные параметры должны иметь источник: документация, измерение, спецификация или явно помеченная игровая калибровка.
7. Каждая важная подсистема должна иметь отдельный тест.


## Уточнение статуса на 2026-12-27

- Реальные файлы пользователя уже найдены в Library и материализованы в рабочую среду ChatGPT; повторная загрузка от пользователя не требуется.
- Фактический `RX7_pivoted.glb` проверен локально: 164 geometry nodes, 39 536 triangles, габариты 1.910095 × 1.230000 × 4.287777 м, UV отсутствуют на всех 164 объектах. Синтетический CI-тест UV pipeline не является обработкой реальной RX-7.
- Фактический `CHALLENGERN.3ds` заново конвертирован исправленным converter: 38 исходных объектов, 12 764 vertices, 17 452 faces, 12 764 UV entries, 56 materials, 81 face/material group; после split в OBJ/Trimesh 41 geometry group с UV на всех 41. Все 56 MTL opacity = 1.0, поскольку исходная прозрачность 3DS равна 0%. В старом подготовленном ZIP остались устаревшие встроенные копии MTL и converter; использовать текущий converter из репозитория и исправленный отдельный пакет.
- Отчёт повторной конвертации: [Challenger 3DS reconversion](resources/challenger_3ds_reconversion_2026-12-27.md).
- GitHub Actions успешно прогнал тесты конвертера, Blender/MaxDrop smoke tests и синтетический unwrap (run 52012533006). Фактический RX-7 unwrap и импорт пользовательского `CHALLENGERN.max` в Actions всё ещё не выполнены: GitHub connector не предоставляет бинарную загрузку файлов из текущей рабочей среды или workflow-dispatch inputs. Это ограничение передачи, а не отсутствие исходников.
- Текущий статус ветки: `resource-preparation` ahead 152 / behind 0 относительно `main`; main остаётся неизменной.


## Фактический статус после обработки реальных моделей (2026-12-27)

- RX-7: реальная модель развёрнута в Blender 4.5.13; UV есть на всех 164 mesh objects, 0 degenerate triangles, геометрия, transforms и четыре wheel pivots сохранены. Godot 4.8 import/runtime validation пройдена. Источники финальных текстур RX-7 пока не найдены, поэтому материализация остаётся на уровне MTL colors/opacity.
- Dodge Challenger: реальный CHALLENGERN.max импортирован через MaxDrop 1.3.0; 48 mesh objects, UV на всех, четыре колеса, роторы и brake pads. Восстановлены 18 semantic materials / 52 slots и 19 embedded textures; GLB прошёл Godot 4.8 validation. Две LICENSE карты отсутствуют в исходном пакете; номерные пластины используют нейтральный placeholder. 56 generic 3DS material definitions не совпадают с 12 semantic materials / 21 slots canonical MAX scene, поэтому не выдаются за восстановленные 56 MAX slots.
- Реальные GLB и validation logs доступны в GitHub Actions artifact run 52030123872 (artifact 17944610051, SHA-256 `29b8be012e1334f001b42c25c776f392feeee8ae8a7264e373f8bb1c903e66ca`). GLB и validation logs доступны как GitHub Actions artifact; в resource-preparation они пока не закоммичены, чтобы не обходить ограничения записи GitHub Actions token.
- Canyon: восстановление 40 DAE meshes и 113 DDS references автоматизировано; сейчас проверяются структура, collision duplicates и соответствие JSON transforms. Точную трассу пока не объявлять готовой.
- Физика автомобилей, тестовый полигон и финальная интеграция на каньоне ещё не выполнены. `main` остаётся на исходном commit `dbcd5c87092028cfdc23b04b2e9398242cccd9e2`; все новые ресурсы и инструменты находятся в `resource-preparation`.

- [RigidBody parameter block](nfsu1_physics/rigid_body_parameter_audit.md)
- [Force/moment accumulation](nfsu1_physics/force_moment_accumulator_audit.md)
- [RigidBody parameters, 35 vehicles](../research_data/nfsu1/rigid_body_parameters_raw.csv)

- [Tire parameters, 35 vehicles](../research_data/nfsu1/tire_parameters_raw.csv)
- [Wheel brake parameters, 35 vehicles](../research_data/nfsu1/wheel_brake_parameters_raw.csv)

- [Wheel rotation dynamics](nfsu1_physics/wheel_rotation_dynamics_audit.md)
