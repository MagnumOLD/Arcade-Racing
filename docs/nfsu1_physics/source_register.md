# Реестр источников по физике и ресурсам

## NFS Underground 1 reverse engineering

1. [Car physics and handling (Speed.exe PC)](https://nfsu.cc/re/physics.html) — основной источник по PhysicsMover, колёсам, подвеске, сцеплению, Rear Assist и Yaw Assist. Страница сообщает о 53 проверенных адресах и разделяет подтверждённое (V), inferred (I) и unknown (U).
2. [Acceleration chain and the knobs that scale it](https://nfsu.cc/re/accel.html) — кривая момента, двигатель, передаточные числа, масса, сопротивление, ускорение и ограничения достоверности модельных расчётов.
3. [Car assets: how a car is assembled and drawn](https://nfsu.cc/re/car_assets.html) — структура автомобильных ресурсов NFSU1, материалы, меши, колёса, текстуры и LOD. Используется как архитектурный ориентир, а не как доказательство совместимости форматов NFS Carbon.
4. [Feel patch plan](https://nfsu.cc/re/feel_patch_plan.html) — заметки о проверенных и непроверенных изменениях handling/feel. Не использовать как источник окончательных параметров наших машин.

## Godot 4.8

1. [Available 3D formats](https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html) — поддерживаемые форматы и ограничения OBJ/DAE.
2. [Advanced Import Settings](https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/advanced_import_settings.html) — настройка импортируемых объектов и генерация physics.
3. [Mesh LOD](https://docs.godotengine.org/en/4.8/tutorials/3d/mesh_lod.html) — автоматическая генерация LOD для импортируемых сцен.
4. [VehicleBody3D](https://docs.godotengine.org/en/4.8/classes/class_vehiclebody3d.html) — штатная автомобильная система и официально отмеченные ограничения.

## Ограничения использования источников

- NFSU RE Atlas описывает PC Speed.exe 2003 года, не NFS Underground 2, Carbon или современные автомобили.
- Статический анализ не равен полной эмпирической валидации.
- Значения из модельных расчётов источника нельзя выдавать за измеренные значения оригинальной игры.
- Структура ресурсов NFSU1 не означает, что 3DS/DAE ресурсы NFS Carbon имеют ту же структуру.


## Зафиксированная исходная копия в Arcade-Racing

Фактически полученные `Speed.exe` и `GLOBALB.BUN`, их SHA-256, размеры, PE-секции, происхождение из GitHub Actions artifacts и проверка блока CarTypeInfo записаны в [source_manifest.md](source_manifest.md).

Важное ограничение: EXE из артефакта не совпадает по SHA-256 и размеру с `pc/Speed.exe`, на котором основан публичный NFSU RE Atlas. Поэтому Atlas используется как справочный материал, а не как прямое подтверждение адресов и формул в полученном EXE. Совпадение размера и первых 16 байт GLOBALB.BUN с инвентарём Atlas не доказывает полного побайтного равенства.

Повторяемый извлекатель сырых автомобильных данных: [extract_source_baseline.py](../../tools/nfsu1_research/extract_source_baseline.py). Он не присваивает неподтверждённую семантику числам — интерпретация полей требует проверки функций-потребителей.
