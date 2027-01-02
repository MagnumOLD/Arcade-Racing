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


## Axle-pair selection and gear-ratio array

Функция `0x46DAD0` читает pointer на CarPhysicsInfo из drivetrain component `+0x18`. Она:
- усредняет angular speed двух wheel objects pair A (`component+0x24/+0x28)) и умножает на `CarPhysicsInfo+0x1B8), если selector `+0x1C0 <= 0.999`;
- усредняет pair B (`component+0x2C/+0x30)) и умножает на `CarPhysicsInfo+0x1BC), если selector `+0x1C0 >= 0.001`;
- если pair B включён, масштабирует сумму на 0.5;
- умножает результат на gear ratio `CarPhysicsInfo+0x1D0 + gearIndex*4`, где gearIndex берётся из component `+0x3C`.

```
A = selector <= 0.999 ? avg(omega[A0], omega[A1]) * CarPhysicsInfo[0x1B8] : 0
B = selector >= 0.001 ? avg(omega[B0], omega[B1]) * CarPhysicsInfo[0x1BC] : 0
q = selector >= 0.001 ? (A+B)*0.5 : A
result = q * CarPhysicsInfo[0x1D0 + 4*gearIndex]
```

`0x46DC80` использует тот же selector и те же pair A/B, но усредняет wheel `+0x164` (slip/relative-speed field). Это подтверждает, что selector управляет выбором ведущих колёсных пар. Три диапазона и профиля сильно соответствуют переднему/полному/заднему приводу, однако соответствие pair A/B конкретно передней/задней оси пока не подтверждено.

`CarPhysicsInfo+0x1B8` и `+0x1BC` равны во всех 35 записях; оба используются как коэффициенты преобразования wheel angular speed. Их роль как final-drive ratio — сильная гипотеза, не окончательно доказанная.

Восемь gear ratios находятся по `+0x1D0..+0x1EC`. Для RX7: `[-3.48, 0, 3.48, 2.02, 1.39, 1.10, 0.85, 0]`. По знакам и последовательности индексы с высокой вероятностью соответствуют reverse, neutral, 1st, 2nd, 3rd, 4th, 5th, 6th. Вся таблица выгружена в обновлённый `car_drivetrain_variant_map.csv`.


## Уточнение drivetrain wheel coupling и torque feedback (2027-01-02)

Разобраны участки `0x46DD00`, `0x46DE40`, `0x46E470` и их вызовы из `0x46E6C0/0x46E7B0`. Использован тот же `Speed.exe`, SHA-256 `1b232d7a5bcf3d2fe8e1f816f8af185308f450280de1edaf8ce8f933f83ebbf6`.

### 1. Важное исправление классификации 0x46DD00

Ранее `0x46DD00` был описан как распределитель момента. Это неверно: в видимых ветвях он **записывает значения непосредственно в wheel `+0x28`**, то есть в поле угловой скорости колеса, а не в torque accumulator `+0x108`. Функция:
- получает wheel-derived scalar из `0x46DAD0`;
- сравнивает его с переданным целевым значением и коэффициентами drivetrain config;
- проверяет selector и contact flags ведущих колёсных пар;
- в соответствующих ветвях корректирует wheel angular speed `+0x28).

Поэтому точное имя на текущем уровне доказательств: **drivetrain wheel-speed coupling/correction**, не torque distributor. Полная формула коррекции и её размерности остаются открытыми.

### 2. 0x46DE40 — обратная связь от колёс

Функция собирает correction scalar из ведущих пар. Для каждого участвующего колеса наблюдается выражение:

```
wheel_term =
    (wheel[+0x108] - Tire[+0x10] * wheel[+0x118])
    / wheel[+0x2C]
```

Здесь:
- `wheel+0x108` — torque accumulator;
- `wheel+0x118` — продольная компонента tire force;
- `Tire+0x10` — параметр, который также участвует в преобразовании wheel angular speed в продольную контактную скорость;
- `wheel+0x2C` — divisor в этой обратной связи; его физическая размерность отдельно не установлена.

Два колеса каждой выбранной пары усредняются, затем масштабируются соответствующим коэффициентом из engine block:
- pair A: `CarPhysicsInfo+0x1B8` (engine block `+0x08`);
- pair B: `CarPhysicsInfo+0x1BC` (engine block `+0x0C`).

Участие пар определяется selector `CarPhysicsInfo+0x1C0`: pair A включается при `selector <= 0.999`, pair B — при `selector >= 0.001`. Итог умножается на gear ratio по текущему gear index.

Это подтверждённая математическая структура обратной связи, но не доказательство конкретного типа differential или точных SI units.

### 3. 0x46E470 — добавление drive torque в колёсные аккумуляторы

Функция получает scalar от drivetrain update, умножает его на gear ratio и применяет коэффициенты профиля/режима. Затем добавляет вклады в `wheel+0x108` для выбранных ведущих колёс. Заблокированное колесо (wheel `+0x10C != 0`) пропускается.

Внутри каждой пары базовый split:
- `0.35`, если оба колеса пары имеют contact flag `+0x155`;
- `0.5`, если оба одновременно не имеют contact;
- в промежуточных случаях ветвь выбирает fallback/контактный коэффициент по проверкам обоих колёс.

Режим `component+0x34 -> config+0x3C8`:
- значение 1 использует дополнение `1 - share`;
- значение 2 использует `share`;
- остальные значения вычисляют долю из отношения угловых скоростей пары; при сумме скоростей около нуля используется 0.5, иначе отношение ограничивается диапазоном `[0.175, 0.825]`.

Вторая пара обрабатывается аналогичным способом. Полный смысл режимов 1/2 и то, соответствует ли это типам дифференциала, не доказано. Поэтому формулировка «открытый/блокируемый дифференциал» пока недопустима.

### 4. 0x46DC80 и 0x46DAD0 — входы состояния трансмиссии

- `0x46DC80` усредняет wheel `+0x164` для активных пар A/B, деля на число включённых колёс.
- `0x46DAD0` усредняет wheel angular speed `+0x28` по тем же парам, масштабирует pair A/B коэффициентами `+0x1B8/+0x1BC`, усредняет пары при включённом pair B и умножает на gear ratio `+0x1D0 + 4*gearIndex`.

Это два разных сигнала: угловая скорость ведущих колёс и относительный slip channel колёс. Не смешивать их.

### 5. Shift/state input thresholds

`0x46DF10` вызывается из control/update path `0x461B98` с входом из объекта `+0x2B4). В функции непосредственно используются пороги:
- `0x6CCC4C = 0.05`;
- `0x6CCC50 = 0.95`;
- `0x6CCAA4 = 1.0`;
- `0x6CCA8C = 0.0`.

Она обновляет component state `+0x44`, control scalar `+0x14` и mode field `+0x60). Это подтверждает нормализованный диапазонный input/state classifier, но пока не доказывает, что вход — именно clutch, throttle или shift command. Семантическое имя не назначается.

### Открыто после этого цикла

- единицы wheel `+0x28), `+0x108), feedback scalar и параметров engine block;
- полная x87-формула коррекции скорости в `0x46DD00);
- семантика всех 27 полей drivetrain profiles;
- torque-vs-RPM curve, limiter, engine braking, boost/NOS;
- смысл state values `+0x44) и control scalar `+0x14), включая привязку к водительскому input;
- clutch engagement и shift transition timings;
- физическая ориентация pair A/B.


## Direct consumers 27-полевого drivetrain profile (2027-01-02)

Профиль имеет размер `0x6C) (27 float). По текущему EXE найдены следующие прямые чтения:

| Смещение профиля | Индекс float | Наблюдаемый потребитель | Что подтверждено |
|---|---:|---|---|
| `+0x00) | 0 | `0x46D440`, только при `component+0x84 != 0` | Первый DWORD используется как pointer base для чтения `[pointer+0x2AC]`; это конфликтует с raw float значениями `-14/-9/-10). Reachability и runtime pointer identity не установлены. |
| `+0x5C) | 23 | `0x46D7E0` | Умножает pre-existing `component+0x84` и записывает обратно в `+0x84). |
| `+0x60) | 24 | `0x46D7E0`, `0x46DFB0` | При создании копируется в `component+0xE4); в state path читается как один из двух mode-dependent values. |
| `+0x64) | 25 | `0x46DFB0` | Альтернативное значение для `component+0xE4), выбираемое через результат `0x460BC0(0x78A840)`. |
| `+0x68) | 26 | `0x46DFB0` | В отдельном переходе state/gear копируется в `component+0xE4`. |

### Значения этих полей во всех трёх профилях

| Variant block | p[23] / +0x5C | p[24] / +0x60 | p[25] / +0x64 | p[26] / +0x68 |
|---|---:|---:|---:|---:|
| `0x6F10F8` | 1.0 | 0.0 | -0.7 | -0.9 |
| `0x6F1164` | 1.2 | 0.0 | -0.7 | -0.9 |
| `0x6F11D0` | 1.1 | 0.0 | -0.7 | -0.9 |

### Что это даёт и чего не даёт

- `p[23]` — подтверждённый множитель component state `+0x84), но его физическое имя неизвестно.
- `p[24..26]` — подтверждённые state-dependent scalars, которые попадают в `component+0xE4). Их назначение (clutch, engine braking, shift assist или иное) не установлено.
- `p[0]` как pointer — нерешённое противоречие: в исходном BUN это обычный float, а не адрес. В статическом дизассемблировании drivetrain cluster не найдено второго writer для `component+0x1C` после конструктора `0x46D7E0`. Нельзя придумывать, что это pointer-to-curve, пока не доказана runtime ветвь или изменение указателя.
- Другие поля профиля не получают физические имена по одному сходству значений. Нужны конкретные reads/writes и связанный dataflow.

### 0x46D440 — источник drive request scalar

`0x46D440` формирует scalar, который используется в drivetrain update перед `0x46E470), где он преобразуется gear ratio/profile factors и добавляется в wheel torque accumulators `+0x108). Внутри `0x46D440` участвуют три UniformTable lookup channels, связанные с компонентом, и state-dependent multipliers. Это подтверждает роль функции как **drive-request scalar generator**, но не доказывает, что её результат уже имеет единицы N·m или является непосредственной кривой engine torque.

Открыто: точное назначение трёх кривых, размерность scalar и полная семантика всех 27 полей.
