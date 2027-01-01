# Аудит порядка обновления автомобиля

Дата: 2027-01-02  
Источник: `Speed.exe`, SHA-256 из `source_manifest.md`.

## Функция 0x478830

`0x478830` — реальная функция-обвязка per-vehicle update. Она присутствует в одной method-pointer table candidate с `0x477910` по адресу `0x6C82D0`. Адрес `0x478890` — только label внутри четырёхколёсного цикла, не самостоятельная функция.

Подтверждённая последовательность:
1. Virtual pre-update через `owner+0x18`, vtable slot `+0x14`.
2. Получение auxiliary time scalar через `0x4633C0); если global flag `0x73651C` включён, результат умножается на 0.25 (`0x6CCBF4)); иначе scalar равен нулю.
3. Четыре wheel-component объекта: contact flag `+0x80), spring scalar `+0x24), geometry pointer `+0xA0). При контакте auxiliary scalar добавляется к spring scalar. Затем `0x586980` возвращает contact/load scalar, сохраняемый в `component+0xB0).
4. Прямой вызов `0x4789E0`.
5. Четыре post-contact geometry corrections через `0x584750), использующие разницу между wheel contact position `+0x130..+0x138` и связанным body/anchor position.
6. Вызов `0x47A0A0` — условная state/event процедура, физический смысл пока не закрыт.
7. Вызов `0x479660` — velocity-opposing drag force.
8. Условный вызов `0x479700` — angle-dependent body-axis force.

## Функция 0x4789E0

Внутри основного vehicle step:
- один вызов drivetrain update `0x46E6C0`;
- четыре вызова wheel/tire procedure `0x586DA0`;
- пять проходов force/moment-like aggregation;
- пять вызовов `0x46E7B0` внутри этих проходов;
- четыре ограничения combined tire force через `0x5872A0`;
- финализация drivetrain/accumulator через `0x46E890`.

Также выполняется longitudinal correction с wheel torque accumulator `+0x108`, tire radius-like `+0x10` и wheel `+0x2C`, если колесо не в slip/locked ветви.

## Связь с adaptive substep

`0x477910` вычисляет `N=floor(dt/0.0044)+1`, записывает `dt_sub` в `0x6F0870) и передаёт его в `0x46AE90`. `0x588000` читает тот же global dt. Функции `0x477910` и `0x478830` находятся в одной method-pointer table candidate, но порядок вызова этих методов ещё не установлен.

## Что это даёт для спецификации

Теперь подтверждена значительная часть последовательности «контакт/поддержка колёс → tire/drivetrain force step → post-contact geometry → body forces». Но это ещё не полный integrator: неизвестны финальные операции обновления линейной и угловой скорости, ориентации и позиции, а также смысл пяти агрегируемых объектов.
