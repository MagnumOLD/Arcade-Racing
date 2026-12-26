# Challenger R/T — аудит материалов и текстур

## Геометрия и материалы

Исходник `CHALLENGERN.3ds` содержит:
- 38 mesh objects;
- 12 764 vertices;
- 17 452 faces;
- 12 764 UV coordinates;
- 56 material definitions.

Каждый из 38 объектов имеет UV coordinates, и количество UV совпадает с количеством вершин.

Материалы в 3DS названы `Material#0`…`Material#55`. В разобранной структуре 3DS найдены material color/shading chunks, но не найдены texture-map chunks с путями к TGA. Следовательно, соответствие материал → изображение нельзя автоматически восстановить из этого 3DS-файла.

## TGA inventory

Все 30 TGA имеют корректно читаемые 18-byte TGA headers. Форматы:
- type 2 — uncompressed true-color;
- type 10 — RLE true-color;
- преимущественно 32-bit, два 24-bit файла.

| Файл | Размер | Глубина | Тип |
|---|---:|---:|---:|
| CHALLENGERN SKIN.tga | 2048×2048 | 32-bit | RLE |
| CHALLENGERN DECALS.tga | 2048×2048 | 32-bit | RLE |
| CHALLENGERN INTERIOR.tga | 512×512 | 32-bit | RLE |
| CHALLENGERN RIM.tga | 512×512 | 32-bit | RLE |
| CARBON.tga | 512×512 | 32-bit | RLE |
| CHALLENGERN BADGING.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BADGING MASK.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BADGING NORMAL.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN MISC.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN MISC MIRROR.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT GLASS.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN HEADLIGHT MASK.tga | 256×256 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT GLASS.tga | 256×128 | 32-bit | RLE |
| CHALLENGERN BRAKELIGHT MASK.tga | 256×128 | 32-bit | RLE |
| TIRE.tga | 256×256 | 32-bit | uncompressed |
| TIRE MIRROR.tga | 256×256 | 32-bit | RLE |
| TIREBACK.tga | 128×128 | 32-bit | uncompressed |
| BRAKDISC.tga | 128×128 | 32-bit | uncompressed |
| DRIVER.tga | 256×256 | 32-bit | uncompressed |
| DRIVER CUTOUT.tga | 256×256 | 32-bit | uncompressed |
| ENGINE.tga | 128×128 | 32-bit | RLE |
| DOORLINE.tga | 64×32 | 32-bit | uncompressed |
| DOORLINE MASK.tga | 64×32 | 32-bit | RLE |
| WINDOW FRONT.tga | 746×746 | 32-bit | RLE |
| WINDOW FRONT MASK.tga | 746×746 | 32-bit | RLE |
| WINDOW MASK.tga | 8×8 | 32-bit | uncompressed |
| WDEFROST.tga | 128×128 | 24-bit | uncompressed |
| BOTTOM.tga | 256×128 | 24-bit | uncompressed |

## Alpha channel audit

Проверка фактической alpha-гистограммы всех TGA показала, что 32-bit не означает автоматически прозрачную текстуру:
- большинство основных карт полностью opaque (alpha=255);
- `DRIVER CUTOUT.tga` имеет alpha 0/255 и является явной cutout mask;
- `DOORLINE.tga` и `DOORLINE MASK.tga` содержат много промежуточных alpha значений;
- `BRAKDISC.tga` содержит небольшое количество прозрачных/полупрозрачных пикселей;
- несколько файлов с названием MASK имеют полностью opaque alpha, следовательно маска может находиться в RGB-каналах, а не в alpha.
- 24-bit `BOTTOM.tga` и `WDEFROST.tga` не имеют alpha channel.

Перед настройкой прозрачности в Godot нужно проверить именно RGB/alpha назначение каждого файла, а не ориентироваться только на имя и bit depth.

## Следующий этап сопоставления

1. Получить визуальный обзор 30 текстур (contact sheet) и отдельно проверить alpha channels.
2. Получить надёжное отображение face/material indices для каждого объекта.
3. Проверить, есть ли исходная таблица назначений в `CHALLENGERN.max`. Этот файл — бинарный 3ds Max compound file; простого поиска строк недостаточно.
4. Если MAX содержит исходные назначенные карты, экспортировать scene из совместимого 3ds Max runtime или другого проверенного инструмента.
5. Если назначений нет, сопоставлять UV islands и изображения вручную по визуальному соответствию.
6. Не назначать одну skin texture всем 56 материалам: маски, стекло, фары, интерьер, резина и металл требуют разных режимов.

## Важное

Не менять оригинальные TGA. Любая конвертация для Godot должна сохранять исходный файл и создавать отдельную импортируемую копию. Alpha channel проверить до выбора режима прозрачности/roughness.
