# Аудит общего интегратора и компонента RigidBody

Дата: 2027-01-02  
Бинарник: `Speed.exe`, SHA-256 `1b232d7a5bcf3d2fe8e1f816f8af185308f450280de1edaf8ce8f933f83ebbf6`.

## 1. Общий компонентный интегратор

### Сбор производных: 0x46AFC0

Функция обходит связанный список компонентов. Для каждого компонента:
1. получает vtable;
2. вызывает virtual slot `+0x18`, передавая указатель на текущую область выходного массива;
3. вызывает slot `+0x04` для получения числа state values;
4. смещает выходной указатель на соответствующее количество float.

Это формирует упорядоченный массив производных для всех компонентов. Для RigidBody virtual slot `+0x18` указывает на `0x584E90`.

### Интегрирование: 0x46AE90

`0x46AE90` сначала вызывает `0x46AFC0`, чтобы получить производные. Затем проходит по тому же списку компонентов:
- slot `+0x04` возвращает размер state array;
- slot `+0x0C` возвращает указатель на начало state array;
- для каждого float выполняется операция вида:

```
state[i] = state[i] + dt_sub * derivative[i]
```

Следовательно, подтверждён интегратор явного Эйлера для компонентных массивов состояния. Временной коэффициент — тот же `dt_sub`, который вычисляет `0x477910` и передаёт в `0x46AE90`.

Это не только сбор сил: функция непосредственно изменяет state array компонента.

## 2. Класс RigidBody

В текущем бинарнике:
- class name string: `RigidBody`;
- vtable: `0x6B9614`;
- constructor: `0x584290`;
- state size, virtual slot `+0x04`: `0x5841D0`, возвращает 32;
- state pointer, virtual slot `+0x0C`: `0x5841E0`, возвращает `object+0x20`;
- derivative builder, virtual slot `+0x18`: `0x584E90`;
- state/basis refresh, virtual slot `+0x1C`: `0x585290`;
- virtual slot `+0x14`: `0x4473D0`, пустой return;
- virtual slot `+0x20`: `0x584230`, возвращает адрес `0x6F09E4`; назначение возвращаемого указателя в интеграционном контексте отдельно не установлено.

## 3. Что делает RigidBody::derivative builder 0x584E90

Функция принимает output pointer и формирует массив из 32 значений, соответствующий state vector RigidBody. В ходе расчёта она:
- читает quaternion/basis state;
- использует body basis `+0xA0..+0xA8);
- читает каналы около `+0x110..+0x128);
- преобразует векторные величины через `0x584DE0), `0x564FE0` и `0x5AB66F`;
- записывает производные/связанные значения в выходной массив.

Смысл отдельных каналов и полное соответствие каждого индекса 32-элементного массива полям position, linear velocity, angular velocity и orientation ещё не закрыты. Не присваивать имена по одному только порядку записи.

## 4. Что делает RigidBody::refresh 0x585290

Метод вызывается общим dispatcher `0x46B020` через virtual slot `+0x1C`. Он:
- читает quaternion components около `+0x70..+0x78) и `+0x148);
- формирует derived basis `+0xA0..+0xA8);
- при слишком малой длине quaternion нормализует его с использованием guard threshold;
- пересчитывает связанные векторы/transform data;
- выполняет post-update geometry correction через `0x584750` в условной ветви.

Это подтверждённый quaternion/basis refresh, а не самостоятельное обновление позиции/скорости.

## 5. Связь с остальным циклом

- `0x477910` вычисляет `N=floor(frame_dt/0.0044)+1` и `dt_sub=frame_dt/N).
- `dt_sub` записывается в `0x6F0870) и передаётся в `0x46AE90).
- `0x477750` вызывает `0x46B020`, который вызывает virtual slot `+0x1C` у каждого компонента, включая Suspension `0x587FF0) и RigidBody `0x585290).
- `0x478830) и `0x477910) находятся в одной method table candidate, но их точный внешний порядок и порядок component refresh относительно каждого Euler substep ещё не установлены.

## 6. Вывод для Arcade Racing

Подтверждённый принцип оригинала: компонентные производные собираются отдельно, затем интегрируются явным шагом Эйлера с adaptive substep, ограниченным 4.4 мс; после интеграции отдельный virtual refresh обновляет derived quaternion/basis data.

Для Godot 4.8 не нужно переносить этот интегратор буквально. Рекомендуется использовать штатный интегратор `RigidBody3D`, а исходную схему применять как reference для:
- разделения состояния и производных;
- порядка обновления компонентов;
- ограничения локальных подшагов, если потребуется;
- проверки устойчивости модели.

Открыто: mapping 32 state values, масса/инерция, полная семантика производных, и точный scheduling.


## Дополнение: параметризация RigidBody и карта производных (2027-01-02)

### Инициализация

`0x584590` получает параметрический блок автомобиля:
- `parameter[0]` → `RigidBody+0x144`;
- `1/parameter[0]` → `RigidBody+0x148`;
- обратная 4×4 матрица `parameter+0x10` → `RigidBody+0x150`;
- копия матрицы с изменённым элементом `+0x28) (умножение на `parameter+0x50`) инвертируется в `RigidBody+0x190`.

`RigidBody+0x144/+0x148` не переименовываются в массу: `+0x148` также используется как quaternion component в `0x585290`. Матрица может быть inertia-like, но это пока не подтверждённое физическое имя.

Для всех 35 машин matrix element 10 (`+0x28)) в исходном BUN равен нулю, поэтому две inverse matrices при инициализации совпадают.

### Карта выходных производных 0x584E90

Для 32-float output buffer установлены следующие прямые dataflow:
- offsets `+0x00/+0x04/+0x08` ← object `+0xA0/+0xA4/+0xA8`;
- offsets `+0x10..+0x4C` ← helper `0x584DE0`, которому передаются object `+0x30` (16-float state matrix) и object `+0xC0) (vector channel);
- offsets `+0x50/+0x54/+0x58` ← object `+0x110/+0x114/+0x118`;
- offsets `+0x60/+0x64/+0x68` ← object `+0x120/+0x124/+0x128`;
- offset `+0x70` ← отдельный scalar expression, точная семантика не закрыта.

Offsets `+0x0C,+0x5C,+0x6C,+0x74,+0x78,+0x7C` этим методом не записываются. Это dataflow map, не семантическая разметка position/velocity/quaternion для всех 32 значений.


## Уточнение нормализации quaternion в 0x585290 (2027-01-02)

Пусть `q=(q_x,q_y,q_z,q_w)), где компоненты берутся из `RigidBody+0x70/+0x74/+0x78/+0x148`.

```
norm = sqrt(qx* qx + qy*qy + qz*qz + qw*qw)
if norm > 200 and RigidBody[+0x144] > 0.7:
    q *= 200 / norm
```

Метод затем строит `RigidBody+0xA0/+0xA4/+0xA8 = qw*(qx,qy,qz)`. Поэтому `+0x144/+0x148` — не mass/inverse mass pair: `+0x148` — quaternion scalar component, `+0x144` — gate-параметр нормализации. На исходных 35 car profiles `CarPhysicsInfo+0x000) лежит в `[0,0.3]`, и gate `>0.7` закрыт.


## Закрытие layout 32-state vector: 26 активных значений и 6 пропусков (2027-01-02)

### 1. Внешний get/set layout

`0x5841F0` копирует внутреннее состояние в caller buffer через `0x584240`.  
`0x584210` копирует caller buffer во внутреннее состояние через тот же `0x584240`.

Оба направления используют одну схему из 26 значений:
- offsets `+0x00..+0x08`: 3 float;
- offsets `+0x10..+0x4C`: 16 float;
- offsets `+0x50..+0x58`: 3 float;
- offsets `+0x60..+0x68`: 3 float;
- offset `+0x70`: 1 float.

Это offsets относительно state pointer `object+0x20`. Внутренний virtual state count остаётся 32, поэтому шесть пропусков:
```
+0x0C, +0x5C, +0x6C, +0x74, +0x78, +0x7C
```
не входят в эту внешнюю get/set схему.

### 2. Совпадение с derivative builder

`0x584E90` формирует производные для тех же 26 активных позиций:
- `out+0x00..+0x08) ← `object+0xA0..+0xA8`;
- `out+0x10..+0x4C) ← `0x584DE0(object+0x30 matrix, object+0xC0 vector)`;
- `out+0x50..+0x58) ← `object+0x110..+0x118`;
- `out+0x60..+0x68) ← `object+0x120..+0x128`;
- `out+0x70) ← отдельный scalar expression.

Те же шесть пропусков не записываются derivative builder-ом. Это позволяет считать их reserved/non-integrated slots в текущем RigidBody path, хотя их назначение в структуре полностью не установлено.

### 3. Инициализация

`0x584290` задаёт identity matrix в state offsets `+0x10,+0x24,+0x38,+0x4C` (в терминах state pointer; object offsets `+0x30,+0x44,+0x58,+0x6C`), нулевые значения для ряда vector/scalar slots и отдельные quaternion-like components.

### 4. Что теперь можно утверждать

- Интегратор имеет 32-value allocation, но 26 значений составляют сериализуемый get/set layout и имеют derivative output.
- Шесть offsets пропускаются и get/set, и derivative builder.
- Физические имена 26 активных slots (позиция, ориентация, линейная/угловая скорость и scalar) пока не назначаются: это потребует проверки caller buffer semantics и downstream consumers.
