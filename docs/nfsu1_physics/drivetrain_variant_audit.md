# Аудит выбора drivetrain-профиля по CarPhysicsInfo

Дата: 2027-01-02  
Бинарники: `Speed.exe` и `GLOBALB.BUN` с контрольными суммами из `source_manifest.md`.

## Выбор одного из трёх профилей

В `0x477910` читается float `CarPhysicsInfo+0x1C0`. Два порога в точном бинарнике:
- `0x6CCC48 = 0.2`;
- `0x6CCC44 = 0.8`.

Правило выбора:
```
x < 0.2             -> variant 0
0.2 <= x <= 0.8     -> variant 1
x > 0.8             -> variant 2
```

Указатель вычисляется как `0x6F10F8 + variant * 0x6C`. Три блока по 0x6C байт содержат по 27 float и выгружены в `drivetrain_variant_tables_raw.csv`.

## Передача параметров в runtime component

`0x477910` передаёт выбранный pointer в `0x46D7E0`. Конструктор:
- устанавливает vtable `0x6C847C`;
- сохраняет pointer на `CarPhysicsInfo+0x1B0` в component `+0x18`;
- сохраняет выбранный variant pointer в component `+0x1C`;
- сохраняет связанные config pointers в `+0x20` и `+0x34`;
- инициализирует дочерний компонент через `0x46D610` и состояние через `0x46DBB0`.

В таблице методов этого класса присутствует `0x46D3D0`. Wrapper вызывает `0x46D440`, затем читает `component+0x18+0x0C`, то есть `CarPhysicsInfo+0x1BC`, и использует это значение в делении/нормализации результата. При состояниях `component+0x20+0x44 == 0` или `2` дополнительно применяется global `0x6B71E0`.

Это подтверждает связь профиля и CarPhysicsInfo с drivetrain component. Но точная семантика всех 27 float и параметра `+0x1BC` ещё не установлена.

## Распределение по всем 35 автомобилям

| Вариант | Количество | Автомобили |
|---|---:|---|
| 0 | 11 | GOLF, FOCUS, NEON, CIVIC, PEUGOT, CELICA, RSX, LANCER, INTEGRA, TIBURON, SENTRA |
| 1 | 18 | ECLIPSE, IMPREZA, SKYLINE, TAXI, 4DR_SEDAN02, AMBULANCE, TAXI02, PANELVAN, COUPE, FIRETRUCK, PARCELVAN, PICKUP, 4DR_SEDAN, BUS, SUV, MINIVAN, HATCHBACK, HATCHBACK02 |
| 2 | 6 | MIATA, RX7, SUPRA, S2000, 350Z, 240SX |

RX7: запись №8, `CarPhysicsInfo+0x1C0 = 1.0`, значит variant 2, таблица `0x6F11D0`.

## Интерпретация

Названия «engine», «gearbox» или «differential» для отдельных полей пока не назначаются. Связь с drivetrain подтверждается тем, что selected pointer поступает в компонент с vtable, содержащей `0x46D3D0`, который вызывает torque-like `0x46D440`; но 27 значений пока остаются raw profile parameters. Передаточные числа, момент, boost/NOS и shift timing ещё нужно привязать к конкретным чтениям.
