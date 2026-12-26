# Спецификации RX-7 и Challenger

## Правила

Этот файл — схема данных и реестр статуса, а не набор выдуманных чисел. Все характеристики должны быть помечены источником и уровнем уверенности.

### Mazda RX-7 FD3S

| Параметр | Статус |
|---|---|
| Модель | Mazda RX-7 FD3S |
| Привод | RWD — подтверждается базовой конфигурацией FD |
| Двигатель | Роторный 13B-REW; точная версия зависит от года/рынка |
| Масса | Требует точного источника и определения комплектации |
| Распределение веса | Требует источника |
| Кривая момента | Требует источника или калибровки |
| Передаточные числа | Требуют источника |
| Размер шин/радиус | Требует источника |
| Подвеска | Передняя/задняя архитектура должна быть сверена с точным годом |
| Тормоза | Требуют источника |
| Аэродинамика | GAME_CALIBRATED до появления измеряемых коэффициентов |

Не назначать одну «универсальную» массу RX-7 без указания года, рынка, комплектации и способа измерения.

### Dodge Challenger R/T

| Параметр | Статус |
|---|---|
| Модель | Современный Dodge Challenger R/T из набора NFS Carbon |
| Привод | RWD для базового R/T, но точную версию/год исходной модели проверить |
| Двигатель | Вероятная версия HEMI V8; точный объём и год требуют проверки |
| Масса | Требует точной версии и источника |
| Распределение веса | Требует источника |
| Кривая момента | Требует источника |
| Передаточные числа | Требуют источника |
| Размер шин/радиус | Требует источника |
| Подвеска | Требует источника |
| Тормоза | Требуют источника |
| Аэродинамика | GAME_CALIBRATED до появления измеряемых коэффициентов |

## Требуемый формат профиля

Для каждой машины создать Godot Resource, который содержит:

- identity: id, display name, model year/variant, source;
- mass_kg, center_of_mass_offset, inertia overrides (если нужны);
- engine: idle_rpm, redline_rpm, torque_curve_rpm[], torque_curve_nm[];
- transmission: gear_ratios[], final_drive, shift_time, reverse_ratio;
- drivetrain: layout, front/rear torque split, differential parameters;
- suspension_front/rear: rest_length, travel, spring curve, bump damping, rebound damping, anti_roll;
- tire_front/rear: radius, width, longitudinal/lateral grip curves, load sensitivity;
- brakes: front_bias, service_brake_torque, handbrake_torque;
- aero: drag and downforce parameters;
- handling: rear_assist, yaw_assist, steering response;
- provenance: source URLs, confidence tags, calibration notes.

## Разделение фактов и игрового баланса

Реальная спецификация автомобиля не гарантирует приятное управление в игре. Сохранять два набора:
1. reference_specs — опубликованные/измеренные характеристики;
2. game_tuning — игровые коэффициенты, подобранные на тестовой площадке.

Так можно менять управляемость без подмены реальных характеристик.
