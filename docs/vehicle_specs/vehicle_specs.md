# Спецификации RX-7 и Challenger

## Правила

Этот файл разделяет опубликованные характеристики реальных автомобилей, выводы из 3D-моделей и будущие игровые настройки. Числа нельзя переносить в физику как финальные без проверки конкретной модификации.

## Mazda RX-7 FD3S

В NFS Carbon автомобиль обычно идентифицируется как Mazda RX-7 (1999). Точный год/grade исходной 3D-модели пока не установлен.

### Reference baseline: FD3S Type R, конец выпуска

| Параметр | Reference |
|---|---:|
| Двигатель | 13B-REW, 1.3L twin-rotor turbo |
| Мощность | 280 PS @ 6500 rpm (для Type R) |
| Крутящий момент | 32.0 kgf·m @ 5000 rpm ≈ 314 Nm |
| Привод | FR / RWD |
| Коробка | 5-speed manual (для Type R) |
| Масса | около 1260 kg для Type R |
| Длина | 4285 mm |
| Ширина | 1760 mm |
| Высота | 1230 mm |
| Колёсная база | 2425 mm |
| Передняя/задняя колея | 1460 / 1460 mm |

Источники:
- [Mazda RX-7 FD3S November 2000 brochure](https://www.nengun.com/oem/mazda/rx-7-fd3s/rx-7-november-2000-brochure) — двигатель, привод, размеры, wheelbase, grade/масса.
- [J's Garage 2000 FD3S specifications](https://www.j-garage.com/mazda/rx7fdspec50.html) — Type R/RS engine outputs, gearbox, вес и шины.
- [NFSU.cc RE Atlas car assets/physics](https://nfsu.cc/re/car_assets.html) — структура игровых параметров NFSU1; не источник реальных размеров RX-7.

### Проверка модели

Измерения исходного 3DS:
- длина ≈ 4288 source units;
- высота ≈ 1230 source units;
- wheelbase по четырём объектам `t01`–`t04` = 2425 source units;
- ширина с внешними элементами ≈ 1910 units; кузовная ширина ожидается ближе к 1760 mm.

Это подтверждает scale 0.001 m/unit и миллиметровую систему. Колёсные позиции/радиус нужно брать из геометрии, а не из общего bounding box.

**Статус:** реальные параметры выше — reference baseline; точный grade и game tuning пока не закреплены.

## Dodge Challenger — современная R/T-style модель

В предоставленном архиве модель названа `CHALLENGERN` и содержит R/T badge textures. Геометрия по пропорциям близка к 2006 Dodge Challenger Concept, но окончательное соответствие конкретной версии/года ещё не подтверждено. В NFS Carbon присутствуют разные Challenger-варианты, поэтому не смешивать характеристики классического 1971 R/T с современным концептом.

### Reference candidate: 2006 Dodge Challenger Concept

| Параметр | Reference |
|---|---:|
| Двигатель | 6.1L HEMI V8 |
| Мощность | 425 hp @ 6000 rpm |
| Крутящий момент | 569 Nm @ 4800 rpm |
| Привод | RWD |
| Коробка | 6-speed manual |
| Масса | 1890 kg |
| Длина | 5025 mm |
| Ширина | 1997 mm |
| Высота | 1449 mm |
| Колёсная база | 2945 mm |

Источники:
- [Dodge 2006 Challenger Concept — official specifications PDF](https://s3.amazonaws.com/chryslermedia.iconicweb.com/mediasite/specs/ChallengerCncpt_Specs.pdf) — dimensions, engine, torque, power, drivetrain and gearbox.
- [Ultimatecarpage 2006 Challenger Concept specifications](https://www.ultimatecarpage.com/spec/2577/Dodge-Challenger-Concept.html) — weight, engine, transmission, drivetrain and suspension.
- [NFS Carbon car list](https://www.nfsunlimited.net/carbon/carlist) — distinction between 1971 Challenger R/T and 2008 Challenger Concept in the game.

### Проверка модели

- 3DS имеет 38 объектов, 12 764 vertices, 17 452 faces и UV для всех вершин.
- Кузов и бамперы ориентированы вдоль X; передняя часть находится у отрицательного X, Y — поперечная ось, Z — вверх.
- Габариты основных кузовных объектов близки к размеру современного Challenger; масштаб порядка 1 m/unit выглядит правдоподобно, но ещё требует проверки pivots и wheel placements.
- Единственный объект `TireFR` имеет радиус около 0.376 model units; это близко к диаметру шины около 0.75 m у concept reference. Это дополнительный аргумент в пользу metre-scale, но не окончательное доказательство.

**Статус:** использовать 2006 Concept как reference candidate до визуального подтверждения, что исходный меш именно этот вариант.

## Данные, которые нельзя выдумывать

Для обеих машин ещё нужны:
- подтверждённое распределение массы по осям;
- инерция кузова;
- передаточные числа точной коробки;
- final drive;
- дифференциал;
- пружины/демпферы и anti-roll;
- точные тормозные параметры;
- характеристики шин и их load sensitivity;
- аэродинамические коэффициенты.

До нахождения надёжных источников эти значения должны быть `GAME_CALIBRATED` или `TEMPORARY`, а не выдаваться за заводские характеристики.

## Разделение фактов и игрового баланса

Сохранять два набора:
1. `reference_specs` — опубликованные/измеренные характеристики;
2. `game_tuning` — игровые коэффициенты, подобранные на тестовой площадке.

Так можно менять управляемость без подмены реальных характеристик.
