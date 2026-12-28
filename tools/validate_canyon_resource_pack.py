#!/usr/bin/env python3
"""Validate the recovered NFSC canyon resource archive and candidate route anchors.

Usage:
  python validate_canyon_resource_pack.py \
    --archive nfsc-canyon-touge.zip \
    --audit-dir canyon_audit

This validates package integrity and source metadata. It does not assert that
candidate zone-centre translations are the original game transforms.
"""
import argparse
import csv
import json
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}


def records(text):
    for line in text.splitlines():
        if line.strip():
            try:
                yield json.loads(line)
            except json.JSONDecodeError:
                continue


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", required=True)
    parser.add_argument("--audit-dir", default="canyon_audit")
    args = parser.parse_args()
    audit = Path(args.audit_dir)

    with zipfile.ZipFile(args.archive) as archive:
        bad = archive.testzip()
        if bad:
            raise RuntimeError(f"ZIP CRC failure: {bad}")
        names = archive.namelist()
        dae = [name for name in names if name.lower().endswith(".dae")]
        dds = [name for name in names if name.lower().endswith(".dds")]
        if len(dae) != 38:
            raise RuntimeError(f"Expected 38 DAE files, found {len(dae)}")
        if len(dds) != 41:
            raise RuntimeError(f"Expected 41 DDS files, found {len(dds)}")

        metadata_errors = []
        geometry_blocks = 0
        for name in dae:
            root = ET.fromstring(archive.read(name))
            unit = root.find(".//c:asset/c:unit", NS)
            up = root.find(".//c:asset/c:up_axis", NS)
            geometries = root.findall(".//c:library_geometries/c:geometry", NS)
            geometry_blocks += len(geometries)
            if unit is None or unit.get("meter") != "1":
                metadata_errors.append(f"{name}: unit meter != 1")
            if up is None or (up.text or "").strip() != "Z_UP":
                metadata_errors.append(f"{name}: up_axis != Z_UP")
            if len(geometries) != 2:
                metadata_errors.append(f"{name}: expected 2 geometry blocks, found {len(geometries)}")
        if metadata_errors:
            raise RuntimeError("\n".join(metadata_errors))

        mission = next(
            name for name in names
            if name.endswith("/nfsc/main/MissionGroup/items.level.json")
        )
        mission_records = list(records(archive.read(mission).decode("utf-8-sig")))
        zones = {r.get("name"): r for r in mission_records if r.get("class") == "Zone"}
        for zone_name in ("CTTOUGEA", "CTTOUGED"):
            if zone_name not in zones:
                raise RuntimeError(f"Missing mission zone: {zone_name}")

        anchor_csv = audit / "canyon_route_zone_anchors.csv"
        placement_csv = audit / "canyon_road_candidate_placements.csv"
        if not anchor_csv.is_file() or not placement_csv.is_file():
            raise FileNotFoundError("Run build_canyon_zone_anchor_audit.py first")

        with anchor_csv.open(newline="", encoding="utf-8") as handle:
            anchors = list(csv.DictReader(handle))
        with placement_csv.open(newline="", encoding="utf-8") as handle:
            placements = list(csv.DictReader(handle))
        if {row["zone"] for row in anchors} != {"CTTOUGEA", "CTTOUGED"}:
            raise RuntimeError("Zone-anchor CSV does not contain both canyon zones")
        if len(placements) != 3:
            raise RuntimeError(f"Expected 3 candidate road placements, found {len(placements)}")

        print("PASS: ZIP CRC")
        print(f"PASS: {len(dae)} DAE, {geometry_blocks} geometry blocks, {len(dds)} DDS")
        print("PASS: all DAE declare meter=1 and Z_UP")
        print("PASS: CTTOUGEA and CTTOUGED mission zones found")
        print("PASS: 3 road candidate placements present")
        print("NOTE: zone-centre translations remain candidates, not verified transforms")


if __name__ == "__main__":
    main()
