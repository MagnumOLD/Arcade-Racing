#!/usr/bin/env python3
"""Regression tests for 3DS transparency -> Wavefront MTL opacity conversion."""
import importlib.util
import struct
from pathlib import Path

SCRIPT = Path(__file__).with_name("3ds_to_obj.py")
spec = importlib.util.spec_from_file_location("converter", SCRIPT)
converter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(converter)


def chunk(chunk_id, payload):
    return struct.pack("<HI", chunk_id, len(payload) + 6) + payload


def material_with_transparency(value, floating=False):
    name = chunk(0xA000, b"TestMaterial\0")
    if floating:
        sub = chunk(0x0031, struct.pack("<f", value))
    else:
        sub = chunk(0x0030, struct.pack("<H", value))
    transparency = chunk(0xA050, sub)
    payload = name + transparency
    return converter.parse_material(payload, 0, len(payload))


def main():
    cases = [
        (material_with_transparency(0), 1.0, "0% transparency"),
        (material_with_transparency(50), 0.5, "50% transparency"),
        (material_with_transparency(100), 0.0, "100% transparency"),
        (material_with_transparency(75), 0.25, "75% transparency"),
        (material_with_transparency(0.25, floating=True), 0.75, "float transparency"),
    ]
    for material, expected, label in cases:
        assert abs(material.opacity - expected) < 1e-6, (label, material.opacity, expected)
    print(f"PASS: {len(cases)} 3DS transparency cases convert to MTL opacity correctly")


if __name__ == "__main__":
    main()
