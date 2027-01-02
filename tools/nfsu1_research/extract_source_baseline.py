#!/usr/bin/env python3
"""Extract a reproducible raw vehicle-physics inventory from NFSU1 GLOBALB.BUN.

Uses only the Python standard library. The output preserves raw float groups;
it does not assign undocumented semantic names to individual values.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import struct
from pathlib import Path

CHUNK_OFFSET = 0x199E00
CHUNK_ID = 0x00034600
CHUNK_PAYLOAD_SIZE = 0x0001B7B8
RECORD_START = 0x199E10
RECORD_STRIDE = 0x0C90
RECORD_COUNT = 35
PHYSICS_OFFSET = 0x110
PHYSICS_SIZE = 0x2B0

EXPECTED_EXE_SIZE = 3_183_036
EXPECTED_EXE_SHA256 = "1b232d7a5bcf3d2fe8e1f816f8af185308f450280de1edaf8ce8f933f83ebbf6"
EXPECTED_BUN_SIZE = 2_361_176
EXPECTED_BUN_SHA256 = "025b3a00ca66d5a18816f31920e4116a1233fc1d48ee1c8dc7ccfffb59e77d0c"

DATA_VA = 0x006D4000
DATA_RAW_OFFSET = 0x002D2400
DATA_RAW_SIZE = 0x0003363D
SURFACE_TABLE_VA = 0x006EF42C
SURFACE_RECORD_STRIDE = 0x94
SURFACE_RECORD_COUNT = 29
CURVE_TABLE_VAS = [
    0x00704938, 0x0070494C, 0x00704960, 0x00704974,
    0x00704988, 0x0070499C, 0x007049B0, 0x007049C4,
]

COLUMNS = [
    "index", "car_name", "record_file_offset", "physics_file_offset",
    "phys_plus_000_8f", "phys_plus_0d0_8f", "phys_plus_0f0_8f",
    "phys_plus_170_8f", "phys_plus_190_8f", "phys_plus_1b0_16f",
    "phys_plus_1c0_f32",
]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def floats(data: bytes, offset: int, count: int) -> tuple[float, ...]:
    return struct.unpack_from("<" + "f" * count, data, offset)


def format_floats(values: tuple[float, ...]) -> str:
    return ";".join(format(value, ".9g") for value in values)


def read_pe(path: Path, data: bytes | None = None) -> dict:
    if data is None:
        data = path.read_bytes()
    if data[:2] != b"MZ":
        raise ValueError(f"{path} is not an MZ/PE executable")
    pe_offset = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_offset:pe_offset + 4] != b"PE\0\0":
        raise ValueError("Invalid PE signature")
    coff = pe_offset + 4
    machine, section_count, timestamp, _, _, optional_size, characteristics = struct.unpack_from(
        "<HHIIIHH", data, coff
    )
    optional = coff + 20
    magic = struct.unpack_from("<H", data, optional)[0]
    if magic != 0x10B:
        raise ValueError(f"Expected PE32 optional header, got 0x{magic:04X}")
    entry_rva = struct.unpack_from("<I", data, optional + 16)[0]
    image_base = struct.unpack_from("<I", data, optional + 28)[0]
    size_of_code = struct.unpack_from("<I", data, optional + 4)[0]
    size_of_image = struct.unpack_from("<I", data, optional + 56)[0]
    sections = []
    section_offset = optional + optional_size
    for i in range(section_count):
        off = section_offset + i * 40
        name = data[off:off + 8].split(b"\0", 1)[0].decode("ascii", "replace")
        virtual_size, virtual_address, raw_size, raw_pointer = struct.unpack_from("<IIII", data, off + 8)
        characteristics_section = struct.unpack_from("<I", data, off + 36)[0]
        sections.append({
            "name": name,
            "virtual_address_rva": f"0x{virtual_address:08X}",
            "virtual_address_va": f"0x{image_base + virtual_address:08X}",
            "virtual_size": virtual_size,
            "raw_pointer": f"0x{raw_pointer:08X}",
            "raw_size": raw_size,
            "characteristics": f"0x{characteristics_section:08X}",
        })
    return {
        "file": path.name,
        "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "pe": {
            "machine": f"0x{machine:04X}",
            "section_count": section_count,
            "timestamp_unix": timestamp,
            "image_base": f"0x{image_base:08X}",
            "entry_point_va": f"0x{image_base + entry_rva:08X}",
            "size_of_code": size_of_code,
            "size_of_image": size_of_image,
            "characteristics": f"0x{characteristics:04X}",
            "sections": sections,
        },
    }


def extract_bun(path: Path, output_csv: Path, allow_changed: bool) -> dict:
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if len(data) != EXPECTED_BUN_SIZE:
        raise ValueError(f"Unexpected GLOBALB.BUN size: {len(data)}")
    if digest != EXPECTED_BUN_SHA256 and not allow_changed:
        raise ValueError(
            "GLOBALB.BUN hash differs from the recorded source. "
            "Use --allow-changed only after reviewing and updating the source manifest."
        )

    chunk_id, payload_size = struct.unpack_from("<II", data, CHUNK_OFFSET)
    if chunk_id != CHUNK_ID or payload_size != CHUNK_PAYLOAD_SIZE:
        raise ValueError(
            f"Unexpected CarTypeInfo chunk header: id=0x{chunk_id:08X}, "
            f"payload=0x{payload_size:X}"
        )

    rows = []
    for index in range(RECORD_COUNT):
        record = RECORD_START + index * RECORD_STRIDE
        raw_name = data[record:record + 16].split(b"\0", 1)[0]
        name = raw_name.decode("ascii")
        physics = record + PHYSICS_OFFSET
        if physics + PHYSICS_SIZE > len(data):
            raise ValueError(f"Physics block outside file for {name}")
        rows.append({
            "index": index,
            "car_name": name,
            "record_file_offset": f"0x{record:06X}",
            "physics_file_offset": f"0x{physics:06X}",
            "phys_plus_000_8f": format_floats(floats(data, physics, 8)),
            "phys_plus_0d0_8f": format_floats(floats(data, physics + 0xD0, 8)),
            "phys_plus_0f0_8f": format_floats(floats(data, physics + 0xF0, 8)),
            "phys_plus_170_8f": format_floats(floats(data, physics + 0x170, 8)),
            "phys_plus_190_8f": format_floats(floats(data, physics + 0x190, 8)),
            "phys_plus_1b0_16f": format_floats(floats(data, physics + 0x1B0, 16)),
            "phys_plus_1c0_f32": format(struct.unpack_from("<f", data, physics + 0x1C0)[0], ".9g"),
        })

    output_csv.parent.mkdir(parents=True, exist_ok=True)
    with output_csv.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)

    matrix_path = output_csv.parent / "vehicle_parameter_matrices_raw.csv"
    matrix_columns = [
        "index", "car_name", "record_file_offset", "physics_file_offset",
        "phys_plus_138_u32_hex", "phys_plus_150_16f", "phys_plus_190_16f",
    ]
    with matrix_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=matrix_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            raw_name = data[record:record + 16].split(b"\0", 1)[0]
            name = raw_name.decode("ascii")
            selector = struct.unpack_from("<I", data, physics + 0x138)[0]
            writer.writerow({
                "index": index,
                "car_name": name,
                "record_file_offset": f"0x{record:06X}",
                "physics_file_offset": f"0x{physics:06X}",
                "phys_plus_138_u32_hex": f"0x{selector:08X}",
                "phys_plus_150_16f": format_floats(floats(data, physics + 0x150, 16)),
                "phys_plus_190_16f": format_floats(floats(data, physics + 0x190, 16)),
            })

    rigid_body_path = output_csv.parent / "rigid_body_parameters_raw.csv"
    rigid_body_columns = [
        "index", "car_name", "record_file_offset", "physics_file_offset",
        "parameter_000_f32", "parameter_000_reciprocal_runtime_f32",
        "matrix_010_raw_16f", "matrix_modifier_050_f32",
        "matrix_010_modified_element_10_16f",
        "runtime_inverse_matrix_a_destination", "runtime_inverse_matrix_b_destination",
    ]
    with rigid_body_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=rigid_body_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            raw_name = data[record:record + 16].split(b"\0", 1)[0]
            name = raw_name.decode("ascii")
            scalar = floats(data, physics, 1)[0]
            matrix = list(floats(data, physics + 0x10, 16))
            modifier = floats(data, physics + 0x50, 1)[0]
            modified_matrix = matrix.copy()
            modified_matrix[0x28 // 4] *= modifier
            row = {
                "index": index,
                "car_name": name,
                "record_file_offset": f"0x{record:06X}",
                "physics_file_offset": f"0x{physics:06X}",
                "parameter_000_f32": format(scalar, ".9g"),
                "parameter_000_reciprocal_runtime_f32": format(1.0 / scalar, ".9g") if scalar != 0.0 else "inf",
                "matrix_010_raw_16f": format_floats(tuple(matrix)),
                "matrix_modifier_050_f32": format(modifier, ".9g"),
                "matrix_010_modified_element_10_16f": format_floats(tuple(modified_matrix)),
                "runtime_inverse_matrix_a_destination": "RigidBody+0x150",
                "runtime_inverse_matrix_b_destination": "RigidBody+0x190",
            }
            writer.writerow(row)

    tire_path = output_csv.parent / "tire_parameters_raw.csv"
    tire_columns = ["index", "car_name", "record_file_offset", "physics_file_offset", "parameter_block_offset", "wheel_slot_pair"] + [f"p{i}" for i in range(8)]
    with tire_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=tire_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            name = data[record:record + 16].split(b"\0", 1)[0].decode("ascii")
            for offset, slot_pair in ((0x0D0, "0-1"), (0x0F0, "2-3")):
                values = floats(data, physics + offset, 8)
                row = {"index": index, "car_name": name, "record_file_offset": f"0x{record:06X}", "physics_file_offset": f"0x{physics:06X}", "parameter_block_offset": f"0x{offset:03X}", "wheel_slot_pair": slot_pair}
                row.update({f"p{i}": format(value, ".9g") for i, value in enumerate(values)})
                writer.writerow(row)

    brake_path = output_csv.parent / "wheel_brake_parameters_raw.csv"
    brake_columns = ["index", "car_name", "record_file_offset", "physics_file_offset", "parameter_block_offset", "wheel_slot_pair"] + [f"p{i}" for i in range(8)]
    with brake_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=brake_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            name = data[record:record + 16].split(b"\0", 1)[0].decode("ascii")
            values = floats(data, physics + 0x270, 8)
            row = {"index": index, "car_name": name, "record_file_offset": f"0x{record:06X}", "physics_file_offset": f"0x{physics:06X}", "parameter_block_offset": "0x270", "wheel_slot_pair": "all"}
            row.update({f"p{i}": format(value, ".9g") for i, value in enumerate(values)})
            writer.writerow(row)

    variant_map_path = output_csv.parent / "car_drivetrain_variant_map.csv"
    variant_map_columns = [
        "index", "car_name", "record_file_offset", "physics_file_offset",
        "pair_a_final_drive_candidate_f32", "pair_b_final_drive_candidate_f32",
        "selector_phys_1c0_f32", "selected_pair_mode", "selected_variant_index",
        "selected_table_va",
    ] + [f"gear_ratio_{i}_f32" for i in range(8)]
    with variant_map_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=variant_map_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            name = data[record:record + 16].split(b"\0", 1)[0].decode("ascii")
            pair_a_ratio = floats(data, physics + 0x1B8, 1)[0]
            pair_b_ratio = floats(data, physics + 0x1BC, 1)[0]
            selector = floats(data, physics + 0x1C0, 1)[0]
            gear_ratios = floats(data, physics + 0x1D0, 8)
            variant = 0 if selector < 0.2 else (1 if selector <= 0.8 else 2)
            pair_mode = "PAIR_A_ONLY" if selector < 0.001 else ("PAIR_B_ONLY" if selector > 0.999 else "BOTH_PAIRS")
            row = {
                "index": index,
                "car_name": name,
                "record_file_offset": f"0x{record:06X}",
                "physics_file_offset": f"0x{physics:06X}",
                "pair_a_final_drive_candidate_f32": format(pair_a_ratio, ".9g"),
                "pair_b_final_drive_candidate_f32": format(pair_b_ratio, ".9g"),
                "selector_phys_1c0_f32": format(selector, ".9g"),
                "selected_pair_mode": pair_mode,
                "selected_variant_index": variant,
                "selected_table_va": f"0x{0x006F10F8 + variant * 0x6C:08X}",
            }
            row.update({f"gear_ratio_{i}_f32": format(value, ".9g") for i, value in enumerate(gear_ratios)})
            writer.writerow(row)

    suspension_path = output_csv.parent / "suspension_parameters_raw.csv"
    suspension_columns = [
        "index", "car_name", "record_file_offset", "physics_file_offset",
        "wheel_slot_pair", "parameter_block_offset",
    ] + [f"parameter_{i}_f32" for i in range(8)]
    with suspension_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=suspension_columns)
        writer.writeheader()
        for index in range(RECORD_COUNT):
            record = RECORD_START + index * RECORD_STRIDE
            physics = record + PHYSICS_OFFSET
            raw_name = data[record:record + 16].split(b"\0", 1)[0]
            name = raw_name.decode("ascii")
            for wheel_slot_pair, parameter_offset in (("0-1", 0x170), ("2-3", 0x190)):
                values = floats(data, physics + parameter_offset, 8)
                row = {
                    "index": index,
                    "car_name": name,
                    "record_file_offset": f"0x{record:06X}",
                    "physics_file_offset": f"0x{physics:06X}",
                    "wheel_slot_pair": wheel_slot_pair,
                    "parameter_block_offset": f"0x{parameter_offset:03X}",
                }
                row.update({
                    f"parameter_{i}_f32": format(value, ".9g")
                    for i, value in enumerate(values)
                })
                writer.writerow(row)

    return {
        "file": path.name,
        "size": len(data),
        "sha256": digest,
        "drivetrain_variant_map_csv": str(variant_map_path),
        "drivetrain_variant_map_csv_sha256": sha256(variant_map_path),
        "suspension_parameters_csv": str(suspension_path),
        "suspension_parameters_csv_sha256": sha256(suspension_path),
        "suspension_parameter_binding": {"wheel_slot_pairs": {"0-1": "CarPhysicsInfo+0x170", "2-3": "CarPhysicsInfo+0x190"}, "float_count_per_block": 8, "block_stride": "0x20"},
        "drivetrain_variant_selector": {"field": "CarPhysicsInfo+0x1C0", "thresholds": [0.2, 0.8], "pair_thresholds": [0.001, 0.999], "table_base_va": "0x006F10F8", "table_stride": "0x6C", "pair_a_ratio_offset": "0x1B8", "pair_b_ratio_offset": "0x1BC", "gear_ratio_array_offset": "0x1D0", "gear_ratio_count": 8},
        "chunk_offset": f"0x{CHUNK_OFFSET:06X}",
        "chunk_id": f"0x{chunk_id:08X}",
        "chunk_payload_size": f"0x{payload_size:X}",
        "record_start": f"0x{RECORD_START:06X}",
        "record_stride": f"0x{RECORD_STRIDE:X}",
        "record_count": RECORD_COUNT,
        "physics_info_offset_in_record": f"0x{PHYSICS_OFFSET:X}",
        "physics_info_size": f"0x{PHYSICS_SIZE:X}",
        "csv": str(output_csv),
        "csv_sha256": sha256(output_csv),
        "parameter_matrices_csv": str(matrix_path),
        "parameter_matrices_csv_sha256": sha256(matrix_path),
        "parameter_matrices": {"selector_offset": "0x138", "matrix_a_offset": "0x150", "matrix_b_offset": "0x190", "matrix_float_count": 16},
        "rigid_body_parameters_csv": str(rigid_body_path),
        "rigid_body_parameters_csv_sha256": sha256(rigid_body_path),
        "rigid_body_parameter_binding": {
            "scalar_offset": "0x000",
            "matrix_offset": "0x010",
            "matrix_modifier_offset": "0x050",
            "modified_matrix_element_offset": "0x028",
            "runtime_inverse_matrix_destinations": ["RigidBody+0x150", "RigidBody+0x190"],
            "note": "Raw fields only; physical semantics and units are not assigned."
        },
        "tire_parameters_csv": str(tire_path),
        "tire_parameters_csv_sha256": sha256(tire_path),
        "wheel_brake_parameters_csv": str(brake_path),
        "wheel_brake_parameters_csv_sha256": sha256(brake_path),
        "car_names": [row["car_name"] for row in rows],
    }



def data_va_to_offset(va: int) -> int | None:
    relative = va - DATA_VA
    if 0 <= relative < DATA_RAW_SIZE:
        return DATA_RAW_OFFSET + relative
    return None


def extract_exe_tables(path: Path, output_dir: Path, allow_changed: bool, data: bytes | None = None, pe: dict | None = None) -> dict:
    if data is None:
        data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if len(data) != EXPECTED_EXE_SIZE or digest != EXPECTED_EXE_SHA256:
        if not allow_changed:
            raise ValueError(
                "Speed.exe differs from the recorded build. Review its identity and PE layout, "
                "then use --allow-changed only for a deliberate new baseline."
            )

    if pe is None:
        pe = read_pe(path, data)
    data_section = next((s for s in pe["pe"]["sections"] if s["name"] == ".data"), None)
    if data_section is None:
        raise ValueError("PE .data section not found")
    if (
        int(data_section["virtual_address_va"], 16) != DATA_VA
        or int(data_section["raw_pointer"], 16) != DATA_RAW_OFFSET
        or data_section["raw_size"] != DATA_RAW_SIZE
    ):
        raise ValueError("Speed.exe .data mapping differs from the recorded build")

    surface_path = output_dir / "surface_materials_raw.csv"
    surface_columns = [
        "index", "va", "field_00_f32", "field_04_f32", "field_08_f32",
        "field_0c_f32", "field_10_f32", "field_14_f32", "raw_record_hex",
    ]
    with surface_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=surface_columns)
        writer.writeheader()
        for index in range(SURFACE_RECORD_COUNT):
            va = SURFACE_TABLE_VA + index * SURFACE_RECORD_STRIDE
            offset = data_va_to_offset(va)
            if offset is None or offset + SURFACE_RECORD_STRIDE > len(data):
                raise ValueError(f"Surface record {index} is not file-backed")
            values = struct.unpack_from("<6f", data, offset)
            row = {
                "index": index,
                "va": f"0x{va:08X}",
                "raw_record_hex": data[offset:offset + SURFACE_RECORD_STRIDE].hex(),
            }
            for field, value in zip(surface_columns[2:8], values):
                row[field] = format(value, ".9g")
            writer.writerow(row)

    curve_path = output_dir / "lateral_curve_tables_raw.csv"
    with curve_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow([
            "curve_index", "table_va", "count", "x0_f32", "xmax_header_f32",
            "inverse_step_f32", "data_va", "data_source", "values_raw",
            "header_raw_hex",
        ])
        for index, va in enumerate(CURVE_TABLE_VAS):
            offset = data_va_to_offset(va)
            if offset is None:
                raise ValueError(f"Curve table {index} header is not file-backed")
            count, x0_bits, xmax_bits, inv_bits, data_va = struct.unpack_from("<5I", data, offset)
            x0, xmax, inverse_step = (
                struct.unpack("<f", struct.pack("<I", bits))[0]
                for bits in (x0_bits, xmax_bits, inv_bits)
            )
            data_offset = data_va_to_offset(data_va)
            if data_offset is None:
                source = "BSS/runtime"
                values = ""
            else:
                values_tuple = struct.unpack_from("<" + "f" * count, data, data_offset)
                source = "file-backed"
                values = ";".join(format(value, ".9g") for value in values_tuple)
            writer.writerow([
                index, f"0x{va:08X}", count, format(x0, ".9g"),
                format(xmax, ".9g"), format(inverse_step, ".9g"),
                f"0x{data_va:08X}", source, values,
                data[offset:offset + 0x14].hex(),
            ])

    drivetrain_path = output_dir / "drivetrain_variant_tables_raw.csv"
    drivetrain_columns = ["variant_index", "table_va"] + [f"value_{i:02d}_f32" for i in range(27)] + ["raw_table_hex"]
    with drivetrain_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=drivetrain_columns)
        writer.writeheader()
        for index in range(3):
            va = 0x006F10F8 + index * 0x6C
            offset = data_va_to_offset(va)
            if offset is None:
                raise ValueError(f"Drivetrain variant table {index} is not file-backed")
            values = struct.unpack_from("<27f", data, offset)
            row = {
                "variant_index": index,
                "table_va": f"0x{va:08X}",
                "raw_table_hex": data[offset:offset + 0x6C].hex(),
            }
            row.update({f"value_{i:02d}_f32": format(value, ".9g") for i, value in enumerate(values)})
            writer.writerow(row)

    return {
        "file": path.name,
        "size": len(data),
        "sha256": digest,
        "drivetrain_variant_tables": {
            "table_base_va": "0x006F10F8",
            "record_stride": "0x6C",
            "variant_count": 3,
            "float_count_per_variant": 27,
            "csv": str(drivetrain_path),
            "csv_sha256": sha256(drivetrain_path),
        },
        "surface_table": {
            "va": f"0x{SURFACE_TABLE_VA:08X}",
            "record_stride": f"0x{SURFACE_RECORD_STRIDE:X}",
            "record_count": SURFACE_RECORD_COUNT,
            "csv": str(surface_path),
            "csv_sha256": sha256(surface_path),
        },
        "curve_tables": {
            "table_vas": [f"0x{va:08X}" for va in CURVE_TABLE_VAS],
            "mode_flag_va": "0x006F09A0",
            "mode_flag_value": struct.unpack_from("<I", data, data_va_to_offset(0x006F09A0))[0],
            "first_curve_dynamic_data_va": "0x00734AA8",
            "pointer_arrays": ["0x006F0984", "0x006F0988"],
            "last_curve_pointer_va": "0x006F099C",
            "csv": str(curve_path),
            "csv_sha256": sha256(curve_path),
            "note": "All eight table headers are file-backed; only the first family curve data at 0x00734AA8 is in the .data BSS tail.",
        },
    }

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--exe", type=Path)
    parser.add_argument("--bun", type=Path, required=True)
    parser.add_argument("--out-dir", type=Path, default=Path("nfsu1-baseline"))
    parser.add_argument("--allow-changed", action="store_true")
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    exe_data = args.exe.read_bytes() if args.exe else None
    exe_info = read_pe(args.exe, exe_data) if args.exe else None
    manifest = {
        "tool": "extract_source_baseline.py",
        "tool_version": 8,
        "exe": exe_info,
        "exe_tables": extract_exe_tables(args.exe, args.out_dir, args.allow_changed, exe_data, exe_info) if args.exe else None,
        "bun": extract_bun(args.bun, args.out_dir / "vehicle_data_raw.csv", args.allow_changed),
        "semantic_note": "Float groups are raw source values; field semantics require consumer verification.",
    }
    output = args.out_dir / "source_manifest.json"
    output.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
