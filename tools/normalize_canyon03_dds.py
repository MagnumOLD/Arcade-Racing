#!/usr/bin/env python3
"""Repair incomplete DDS mip chains in the legacy BeamNG Canyon_03 texture set.

The source DDS files contain valid DXT base levels but many declare only a
partial mip chain. Godot 4.8 expects a complete chain, so this script preserves
all existing compressed mip data and appends generated lower levels.
"""
import argparse
import json
import math
import struct
from pathlib import Path
from PIL import Image

BLOCK_BYTES = {b"DXT1": 8, b"DXT3": 16, b"DXT5": 16}
DDSD_MIPMAPCOUNT = 0x20000
DDSD_LINEARSIZE = 0x80000
DDSCAPS_COMPLEX = 0x8
DDSCAPS_TEXTURE = 0x1000
DDSCAPS_MIPMAP = 0x400000


def mip_size(width, height, block_bytes):
    return max(1, (width + 3) // 4) * max(1, (height + 3) // 4) * block_bytes


def full_mip_levels(width, height):
    return int(math.floor(math.log2(max(width, height)))) + 1


def encode_mip(image, fourcc):
    import io
    buffer = io.BytesIO()
    image.save(buffer, format="DDS", pixel_format=fourcc.decode("ascii"))
    encoded = buffer.getvalue()
    if encoded[:4] != b"DDS " or len(encoded) < 128:
        raise ValueError("Pillow failed to encode a DDS mip level")
    return encoded[128:]


def normal_mip(base_image, size):
    image = base_image.convert("RGBA").resize(size, Image.Resampling.BOX)
    pixels = image.load()
    for y in range(image.height):
        for x in range(image.width):
            red, green, blue, alpha = pixels[x, y]
            nx, ny, nz = red / 127.5 - 1.0, green / 127.5 - 1.0, blue / 127.5 - 1.0
            length = (nx * nx + ny * ny + nz * nz) ** 0.5
            if length > 1e-8:
                nx, ny, nz = nx / length, ny / length, nz / length
            pixels[x, y] = (
                max(0, min(255, round((nx + 1.0) * 127.5))),
                max(0, min(255, round((ny + 1.0) * 127.5))),
                max(0, min(255, round((nz + 1.0) * 127.5))),
                alpha,
            )
    return image


def normalize_dds(path):
    raw = path.read_bytes()
    if len(raw) < 128 or raw[:4] != b"DDS ":
        raise ValueError(f"Invalid DDS header: {path}")
    height, width = struct.unpack_from("<II", raw, 12)
    declared_mips = struct.unpack_from("<I", raw, 28)[0]
    fourcc = raw[84:88]
    if fourcc not in BLOCK_BYTES:
        raise ValueError(f"Unsupported DDS compression {fourcc!r}: {path}")

    block_bytes = BLOCK_BYTES[fourcc]
    required_mips = full_mip_levels(width, height)
    existing_mips = max(1, declared_mips)
    if existing_mips > required_mips:
        raise ValueError(f"DDS declares too many mip levels: {path}")

    existing_payload_size = sum(
        mip_size(max(1, width >> level), max(1, height >> level), block_bytes)
        for level in range(existing_mips)
    )
    payload = raw[128:]
    if len(payload) < existing_payload_size:
        raise ValueError(f"DDS payload is shorter than its declared mip chain: {path}")

    # Keep every existing compressed mip byte-for-byte; only append missing levels.
    preserved_payload = payload[:existing_payload_size]
    if existing_mips == required_mips and len(payload) == existing_payload_size:
        return {
            "path": str(path), "changed": False, "mips": required_mips,
            "bytes_before": len(raw), "bytes_after": len(raw), "added_bytes": 0,
        }

    with Image.open(path) as source:
        base_image = source.convert("RGBA")

    is_normal_map = "_N" in path.stem.upper() or "_NG" in path.stem.upper()
    appended_mips = []
    for level in range(existing_mips, required_mips):
        size = (max(1, width >> level), max(1, height >> level))
        mip = normal_mip(base_image, size) if is_normal_map else base_image.resize(size, Image.Resampling.LANCZOS)
        encoded = encode_mip(mip, fourcc)
        expected = mip_size(size[0], size[1], block_bytes)
        if len(encoded) != expected:
            raise ValueError(f"Unexpected encoded mip size for {path.name} level {level}: {len(encoded)} != {expected}")
        appended_mips.append(encoded)

    header = bytearray(raw[:128])
    flags = struct.unpack_from("<I", header, 8)[0] | DDSD_MIPMAPCOUNT | DDSD_LINEARSIZE
    struct.pack_into("<I", header, 8, flags)
    struct.pack_into("<I", header, 20, mip_size(width, height, block_bytes))
    struct.pack_into("<I", header, 28, required_mips)
    caps = struct.unpack_from("<I", header, 108)[0] | DDSCAPS_TEXTURE | DDSCAPS_COMPLEX | DDSCAPS_MIPMAP
    struct.pack_into("<I", header, 108, caps)

    normalized = bytes(header) + preserved_payload + b"".join(appended_mips)
    expected_total = 128 + sum(
        mip_size(max(1, width >> level), max(1, height >> level), block_bytes)
        for level in range(required_mips)
    )
    if len(normalized) != expected_total:
        raise ValueError(f"Normalized DDS size mismatch for {path}: {len(normalized)} != {expected_total}")

    path.write_bytes(normalized)
    with Image.open(path) as check:
        check.load()
    return {
        "path": str(path), "changed": True, "mips": required_mips,
        "bytes_before": len(raw), "bytes_after": len(normalized),
        "added_bytes": len(normalized) - len(raw),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-dir", default="Canyon03")
    parser.add_argument("--output", default="docs/resources/canyon03_dds_normalization_report.json")
    args = parser.parse_args()
    source = Path(args.source_dir)
    files = sorted(source.rglob("*.dds"))
    results = [normalize_dds(path) for path in files]
    report = {
        "dds_files": len(results),
        "normalized_files": sum(item["changed"] for item in results),
        "bytes_before": sum(item["bytes_before"] for item in results),
        "bytes_after": sum(item["bytes_after"] for item in results),
        "added_bytes": sum(item["added_bytes"] for item in results),
        "files": results,
    }
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps({key: value for key, value in report.items() if key != "files"}, indent=2))


if __name__ == "__main__":
    main()
