#!/usr/bin/env python3
"""Bake legacy Challenger multi-node TGA materials into glTF-friendly PNGs."""
from pathlib import Path
import argparse
import hashlib
import json

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps


def load(source: Path, filename: str, mode: str = "RGBA") -> Image.Image:
    path = source / filename
    if not path.is_file():
        raise FileNotFoundError(path)
    return Image.open(path).convert(mode)


def scaled_mask(source: Path, filename: str, size: tuple[int, int]) -> Image.Image:
    return ImageOps.grayscale(load(source, filename)).resize(size, Image.Resampling.LANCZOS)


def alpha_scale(mask: Image.Image, factor: float) -> Image.Image:
    return mask.point(lambda value: max(0, min(255, round(value * factor))))


def save_image(output: Path, filename: str, image: Image.Image) -> dict:
    path = output / filename
    image.save(path, format="PNG", optimize=True)
    data = path.read_bytes()
    return {
        "file": filename,
        "size": list(image.size),
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def bake(source: Path, output: Path) -> list[dict]:
    output.mkdir(parents=True, exist_ok=True)
    report = []
    resample = Image.Resampling.LANCZOS

    # Main body atlas: skin base, luminance-keyed decals, and masked badging.
    body = load(source, "CHALLENGERN SKIN.tga")
    decals = load(source, "CHALLENGERN DECALS.tga").resize(body.size, resample)
    decals.putalpha(ImageOps.grayscale(decals.convert("RGB")))
    body = Image.alpha_composite(body, decals)

    badging = load(source, "CHALLENGERN BADGING.tga").resize(body.size, resample)
    badging.putalpha(scaled_mask(source, "CHALLENGERN BADGING MASK.tga", body.size))
    body = Image.alpha_composite(body, badging)
    report.append(save_image(output, "challenger_bodypaint.png", body.convert("RGB")))

    # Bake separate transparency masks into the base-color alpha channel.
    for out_name, base_name, mask_name, factor in (
        ("challenger_backlight_glass.png", "CHALLENGERN BRAKELIGHT GLASS.tga", "CHALLENGERN BRAKELIGHT MASK.tga", 0.72),
        ("challenger_headlight_glass.png", "CHALLENGERN HEADLIGHT GLASS.tga", "CHALLENGERN HEADLIGHT MASK.tga", 0.68),
        ("challenger_window.png", "WINDOW FRONT.tga", "WINDOW FRONT MASK.tga", 0.34),
    ):
        image = load(source, base_name)
        image.putalpha(alpha_scale(scaled_mask(source, mask_name, image.size), factor))
        report.append(save_image(output, out_name, image))

    # Rear window: composite defrost lines over the glass, then apply its alpha mask.
    rear = load(source, "WINDOW FRONT.tga")
    defrost = load(source, "WDEFROST.tga").resize(rear.size, resample)
    defrost.putalpha(ImageOps.grayscale(defrost.convert("RGB")))
    rear = Image.alpha_composite(rear, defrost)
    rear.putalpha(alpha_scale(scaled_mask(source, "WINDOW FRONT MASK.tga", rear.size), 0.34))
    report.append(save_image(output, "challenger_rear_glass.png", rear))

    # Doorline already has soft alpha; combine it with the supplied mask.
    doorline = load(source, "DOORLINE.tga")
    doorline.putalpha(ImageChops.multiply(
        doorline.getchannel("A"),
        scaled_mask(source, "DOORLINE MASK.tga", doorline.size),
    ))
    report.append(save_image(output, "challenger_doorline.png", doorline))

    # Driver cutout: use the supplied silhouette as alpha.
    driver = load(source, "DRIVER.tga")
    driver.putalpha(scaled_mask(source, "DRIVER CUTOUT.tga", driver.size))
    report.append(save_image(output, "challenger_driver.png", driver))

    # The source pack has no brake-pad or license-plate maps. Supply neutral,
    # non-branded replacements so those small parts are not left untextured.
    brake_size = (256, 256)
    noise = Image.effect_noise(brake_size, 24).convert("L")
    brake = Image.new("RGB", brake_size, (29, 28, 27))
    noise_rgb = Image.merge("RGB", (noise, noise, noise))
    brake = Image.blend(brake, noise_rgb, 0.075)
    brake_draw = ImageDraw.Draw(brake)
    for y in range(10, brake_size[1], 18):
        brake_draw.line((0, y, brake_size[0], y), fill=(20, 20, 19), width=1)
        brake_draw.line((0, y + 1, brake_size[0], y + 1), fill=(42, 40, 37), width=1)
    brake = brake.filter(ImageFilter.GaussianBlur(0.25))
    report.append(save_image(output, "challenger_brakepad.png", brake))

    plate_size = (512, 256)
    plate = Image.new("RGB", plate_size, (205, 207, 202))
    plate_noise = Image.effect_noise(plate_size, 10).convert("L")
    plate = Image.blend(plate, Image.merge("RGB", (plate_noise, plate_noise, plate_noise)), 0.035)
    plate_draw = ImageDraw.Draw(plate)
    plate_draw.rounded_rectangle((12, 12, 500, 244), radius=16, fill=(47, 49, 48), outline=(22, 23, 23), width=4)
    plate_draw.rounded_rectangle((22, 22, 490, 234), radius=10, fill=(222, 224, 218), outline=(125, 128, 124), width=3)
    for x in (38, 474):
        for y in (40, 216):
            plate_draw.ellipse((x - 5, y - 5, x + 5, y + 5), fill=(112, 115, 111), outline=(67, 69, 66), width=2)
            plate_draw.point((x - 1, y - 1), fill=(225, 226, 220))
    plate_draw.line((64, 194, 448, 194), fill=(188, 190, 185), width=2)
    report.append(save_image(output, "challenger_license.png", plate))

    return report


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input-dir", required=True)
    parser.add_argument("--output-dir", required=True)
    args = parser.parse_args()
    source = Path(args.input_dir).resolve()
    output = Path(args.output_dir).resolve()
    report = bake(source, output)
    (output / "bake-report.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
