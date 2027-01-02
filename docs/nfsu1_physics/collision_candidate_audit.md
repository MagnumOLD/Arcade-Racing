# Аудит кандидатов подсистемы столкновений

Дата: 2027-01-02  
Бинарник: `Speed.exe`, SHA-256 `1b232d7a5bcf3d2fe8e1f816f8af185308f450280de1edaf8ce8f933f83ebbf6`.

## Найденные группы

| Функция | Наблюдаемое поведение | Статус |
|---|---|---|
| `0x483DA0` | Обходит связанные записи геометрии/контакта, проверяет material/flag data и геометрические условия, накапливает взвешенный вектор | Кандидат сбора контактов; семантика частично подтверждена |
| `0x483B00` | Валидирует contact candidate, вычисляет angle/scalar terms и вызывает `0x47DCE0`/`0x47DDE0` для подготовки basis/transform data | Contact geometry/transform preparation; прямого применения импульса не найдено |
| `0x483D20` | Вызывается несколькими body/geometry routines | Роль пока не установлена |
| `0x47DCE0` | Копирует basis/transform vectors из входа в output `+0x70..+0xAC` | Contact frame/basis copier; force writes не обнаружены |
| `0x47DDE0` | Строит transform/matrix data из basis `+0x70..+0xAC` через `47DC20`, `47DC90`, `40BAC0/40BB70`, `5ABF5C` | Contact transform builder; не подтверждён как impulse solver |
| `0x47D510` | Копирует snapshot `0xD0` байт, сохраняет dt в `+0x274`, строит relative-motion channels `+0x1E0..+0x24C` как разности current/previous point groups, умноженные на `1/dt`; множество callers, включая `0x48C6A4`, `0x48DB93`, `0x48E6C4` | Contact/relative-velocity snapshot builder, не impulse solver |

## Проверенные связи вызовов

- `0x4841D7 → 0x483DA0`
- `0x48AE2A → 0x483DA0`
- `0x48C670 → 0x483B00`
- `0x48DB5E → 0x483B00`
- `0x48E698 → 0x483B00`
- `0x483CEB → 0x47DCE0`
- `0x483D08 → 0x47DDE0`
- `0x485562`, `0x48688D`, `0x486EC0`, `0x487C66`, `0x489711` → `0x483D20`

Эти связи показывают, что в бинарнике есть отдельный кластер body/geometry interaction, а не только колёсная модель. Но они пока не дают права называть одну из функций полным collision solver.

## Чего ещё нет

Не восстановлены:
- генерация и ориентация contact normal;
- глубина проникновения и её знак;
- разделение detection, contact manifold и response;
- эффективная масса и плечи импульса;
- normal impulse, restitution и tangential friction;
- взаимодействия автомобиль–автомобиль и автомобиль–окружение;
- связь collision path с главным циклом `0x4789E0`.

## Следующий шаг

Проследить callers `0x484050`, `0x48C670`, `0x48DB5E`, `0x48E698`, затем восстановить, какие данные приходят в `0x483B00` и `0x483DA0`. Не повторять уже подтверждённые callsite адреса; переходить к конкретным входным структурам и формулам.


## Дополнение: contact geometry helper и связанный impact event path

`0x484050` — не общий интегратор и не подтверждённый collision solver. По телу функции он:
1. Строит candidate point/vector из входных transform/geometry данных.
2. Вызывает `0x483DA0`, который обходит contact-like записи и возвращает усреднённую взвешенную поправку.
3. Прибавляет поправку к candidate point.
4. В одной ветви ограничивает коррекцию по радиусу/дистанции.
5. Передаёт результат в `0x483F90` для transform/vector conversion.

Новые подтверждённые связи:
- `0x48C670 → 0x483B00 → 0x47DCE0/0x47DDE0`; далее `0x484050 → 0x483DA0/0x483F90` и `0x47D510` snapshot;
- `0x48DB5E → 0x483B00 → 0x47D510`;
- `0x48E698 → 0x483B00 → 0x47D510`;
- `0x484050 → 0x483DA0`;
- `0x484050 → 0x483F90`.

`0x483DA0` использует count в `object+0x2A0` и pointer list от `object+0x20`; у candidate record проверяются material ID `+0x0B`, flags `+0x0A`, geometry predicate `0x4402E0` и векторные веса `+0x70/+0x74/+0x78`. Пропущенные/неподходящие записи не добавляются; прошедшие записи дают вклад в средний correction vector. Точная формула scalar каждого вклада, нормаль и penetration не восстановлены.

Эта цепочка подтверждает отдельную body/impact/contact-geometry подсистему. Она пока не доказывает, что это тот же solver, который формирует контакт колеса в `0x4789E0`, и не закрывает normal impulse, restitution или friction.


## Дополнение: роль 0x47D510 и transform helpers

`0x47D510` вызывается не только из `0x40A5C7/0x40B3AB`, но и из нескольких contact/geometry paths, включая `0x48C6A4`, `0x48C737`, `0x48DB93`, `0x48E6C4`. Он копирует snapshot region размером `0xD0), записывает dt в `+0x274), затем формирует relative-motion channels в `+0x1E0..+0x24C) из current/previous point groups, умножая разности на `1/dt). Это контактный state/velocity snapshot, не подтверждённое применение импульса.

`0x47DCE0` копирует четыре-компонентные basis/transform groups в output `+0x70..+0xAC). `0x47DDE0` использует эти группы и scalar для построения преобразованных геометрических данных через `0x47DC20`, `0x47DC90`, `0x40BAC0`, `0x40BB70`, `0x5ABF5C`. Прямой записи в body force/impulse accumulators в этих двух функциях не обнаружено.

Следовательно, текущая доказанная цепочка разделяет:
1. contact candidate validation/transform preparation (`0x483B00));
2. contact point correction (`0x484050), `0x483DA0), `0x483F90));
3. relative-motion snapshot (`0x47D510)).

Downstream consumer snapshot и фактический impulse solver пока не найдены. Называть `0x483B00`, `0x47DCE0`, `0x47DDE0` полным collision response нельзя.


## Дополнение: broadphase и геометрический contact-candidate pipeline (2027-01-02)

### 1. Candidate list / AABB path

`0x440820` сбрасывает candidate-record list и связанные счётчики/ссылки.

`0x440890`:
- получает два набора ограничивающих координат через `0x5673A0`;
- сравнивает min/max по трём осям;
- при пересечении/валидном overlap добавляет или обновляет candidate record;
- очищает старые ссылки/счётчики перед перестроением списка.

Это broadphase/contact candidate management, а не физический impulse solver.

### 2. Геометрическая коррекция 0x484050

`0x484050` вызывается, в частности, из `0x48C670` и `0x48E698` после `0x483B00`.

Функция:
1. получает/строит две точки и преобразует их через matrix/vector helpers;
2. формирует среднюю точку с коэффициентом 0.5;
3. вызывает `0x483DA0` для корректировки точки по набору contact/material records;
4. добавляет полученную геометрическую поправку;
5. вызывает `0x483F90`, который преобразует вектор и записывает результат в выходной буфер;
6. уменьшает reference counters использованных contact records.

В этой цепочке не обнаружено записи в RigidBody state array, force accumulator `+0x70..+0x88` или torque accumulator `+0x108). Поэтому `0x484050` подтверждён как геометрическая подготовка/коррекция contact data, а не доказанный расчёт restitution/normal impulse.

### 3. Сводка подтверждённого collision path

- `0x440820/0x440890`: candidate list reset/rebuild и AABB overlap.
- `0x483B00`: валидация candidate и подготовка локальных transform/vector данных.
- `0x483DA0`: weighted contact-point correction по материалам/записям.
- `0x483F90`: vector transform/output helper.
- `0x484050`: объединяет/корректирует геометрические candidate points.
- `0x47D510`: snapshot current/previous point groups и relative-motion channels.
- `0x48C670`, `0x48DB5E`, `0x48E698`: реальные call paths, использующие эту геометрическую цепочку.

**Не найдено в этих функциях:** нормальный импульс, коэффициент restitution, касательный импульс/трение и явное изменение линейной/угловой скорости обоих тел. Это остаётся открытой частью NFS-COLL.
