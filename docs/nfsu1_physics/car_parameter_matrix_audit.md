# Аудит матриц параметров CarPhysicsInfo

Дата: 2027-01-02  
Источники: `Speed.exe` и `GLOBALB.BUN` с контрольными суммами из `source_manifest.md`.

## Подтверждённая структура копирования

`0x4324C0` вызывает `0x432610`, передавая исходный подблок `ebp+0x60` и целевой `ebx+0x60`. `0x432610` копирует CarPhysicsInfo-like блок размером `0x2B0` байт. Среди явно переносимых диапазонов:
- `+0x170..+0x18C`: 8 DWORD;
- `+0x190..+0x1AC`: 8 DWORD;
- `+0x1B0..+0x1EC`: 16 DWORD;
- `+0x1F0..+0x25C`: 28 DWORD;
- `+0x260..+0x26C`: 4 DWORD;
- `+0x270..+0x29C`: 12 DWORD.
Поддиапазон `+0x120` обрабатывается отдельно через `0x401CB0`, а не простым memcpy.

## Потребитель 0x46A510

`0x46A380` формирует nested pointer в `owner+0x6C`, выбирая его через конфигурационный объект `owner+0x140` и его тип `+0x28`. `0x46A510` использует этот nested pointer:
- если `nested+0x138 == 0`, источник — `nested+0x150`;
- если `nested+0x138 != 0`, источник — `nested+0x190`;
- scale = 3.0, если `[owner+0x140]+0x38 == 1`, иначе 0.4;
- 16 float из выбранного массива масштабируются и записываются четырьмя группами по четыре значения в `owner+0x150`, `+0x160`, `+0x170`, `+0x180`.

Это позволяет переинтерпретировать два ранее экспортировавшихся диапазона:
- `CarPhysicsInfo+0x150..+0x18C` — полный первый массив из 16 float;
- `CarPhysicsInfo+0x190..+0x1CC` — полный альтернативный массив из 16 float;
- старый экспорт `+0x170 (8f)` — только вторая половина первого массива;
- старый экспорт `+0x190 (8f)` — только первая половина второго массива.

В таблице адресов методов рядом с `0x46A510` находятся другие методы семейства `0x46Axxx`; прямого статического callsite именно `0x46A510` не найдено. Его тело и dataflow подтверждены, но runtime dispatch и точная identity nested pointer с конкретным экземпляром CarPhysicsInfo требуют дальнейшей проверки.

## Выгрузка 35 автомобилей

Создан файл `vehicle_parameter_matrices_raw.csv`:
- 35 строк;
- selector DWORD `CarPhysicsInfo+0x138`;
- 16 float по `+0x150`;
- 16 float по `+0x190`;
- без присвоения физического смысла строкам/столбцам.

Для всех 35 исходных записей DWORD `+0x138` в BUN равен нулю. Однако поддиапазон `+0x120` обрабатывается `0x401CB0`, поэтому raw zero не доказывает, что runtime selector останется нулевым.

Пример RX-7 (запись №8):
- Matrix A (+0x150): `0;0;0;1;2;0;0;0;4.8;40;5;5;38;0.125;-0.13;0.15`
- Matrix B (+0x190): `4.5;35;5.3;5.5;35;0.11;-0.115;0.05;0.8;500;4.1;4.1;1;0.04;7.006e-45;4`

## Что можно и нельзя заключить

**Подтверждено:** структура 4×4, правило выбора массива, масштабирование и runtime offsets назначения.

**Не подтверждено:** названия параметров, единицы, назначение четырёх строк, применение матриц именно к подвеске/шинам/геометрии, фактическое значение runtime selector и точная связь nested pointer с CarPhysicsInfo из BUN.


## Разделение двух разных наборов матриц

Новый аудит `RigidBody` установил отдельный входной matrix block:
- `CarPhysicsInfo+0x010` — 16-float matrix, инвертируется в `RigidBody+0x150`;
- `CarPhysicsInfo+0x050` — scalar modifier для элемента input matrix `+0x028), после чего результат инвертируется в `RigidBody+0x190`.

Это **не** те массивы, которые экспортируются в `vehicle_parameter_matrices_raw.csv` по `CarPhysicsInfo+0x150/+0x190). Последние относятся к nested structure, читаются consumer `0x46A510) и масштабируются в destination `owner+0x150..+0x180`. Сохранять эти два набора как независимые источники данных.


## Cross-consumer alias with Suspension

The matrix and Suspension views overlap in memory; they are not independent parameter blocks:
- Matrix A at `CarPhysicsInfo+0x150..+0x18C`: its second half `+0x170..+0x18C` is passed as the eight-float parameter block for Suspension wheel slots 0/1.
- Matrix B at `CarPhysicsInfo+0x190..+0x1CC`: its first half `+0x190..+0x1AC` is passed as the eight-float parameter block for Suspension wheel slots 2/3.

This is a confirmed address-range alias between two consumers, not proof that the values have one shared physical meaning. Preserve a single underlying byte range and separate consumer-specific views in the eventual vehicle configuration model. Whether the alias is intentional shared calibration or a reused layout, and whether runtime mutation changes either view, remain open.
