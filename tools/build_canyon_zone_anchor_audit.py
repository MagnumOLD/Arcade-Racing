#!/usr/bin/env python3
"""Extract CTTOUGEA/CTTOUGED mission-zone anchors and road-mesh local bounds.

Input:
  --archive nfsc-canyon-touge.zip
  --output-dir canyon_audit

This produces candidate translations only. A trigger zone centre is evidence
for the route's world-space area, not proof that every DAE mesh uses that exact
translation. The generated CSV deliberately labels the transform unconfirmed.
"""
import argparse
import csv
import json
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}
ROAD_FILES = (
    "RD_CTTOUGEA_ROAD_01.dae",
    "RD_CTTOUGEA_ROAD_02.dae",
    "RD_CTTOUGED_ROAD_01.dae",
)


def line_records(text):
    for line in text.splitlines():
        if line.strip():
            try:
                yield json.loads(line)
            except json.JSONDecodeError:
                continue


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", required=True)
    parser.add_argument("--output-dir", default="canyon_audit")
    args = parser.parse_args()
    out = Path(args.output_dir)
    out.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(args.archive) as archive:
        level_path = next(
            name for name in archive.namelist()
            if name.endswith("/nfsc/main/MissionGroup/items.level.json")
        )
        records = list(line_records(archive.read(level_path).decode("utf-8-sig")))
        zones = {}
        for item in records:
            name = item.get("name")
            if name not in ("CTTOUGEA", "CTTOUGED") or item.get("class") != "Zone":
                continue
            position = item.get("position", [0, 0, 0])
            scale = item.get("scale", [0, 0, 0])
            zones[name] = {
                "zone": name,
                "position_x": position[0], "position_y": position[1], "position_z": position[2],
                "scale_x": scale[0], "scale_y": scale[1], "scale_z": scale[2],
                "rotation_matrix": ";".join(map(str, item.get("rotationMatrix", []))),
                "source_json": level_path,
            }
        if set(zones) != {"CTTOUGEA", "CTTOUGED"}:
            raise RuntimeError(f"Expected both route zones, found {sorted(zones)}")

        zone_path = out / "canyon_route_zone_anchors.csv"
        with zone_path.open("w", newline="", encoding="utf-8") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(next(iter(zones.values()))))
            writer.writeheader()
            writer.writerows(zones.values())

        rows = []
        for filename in ROAD_FILES:
            path = next(name for name in archive.namelist() if name.endswith("/" + filename))
            root = ET.fromstring(archive.read(path))
            arrays = []
            for source in root.findall(".//c:geometry/c:mesh/c:source", NS):
                if "positions" not in source.get("id", "").lower():
                    continue
                float_array = source.find("c:float_array", NS)
                if float_array is None or not float_array.text:
                    continue
                values = [float(value) for value in float_array.text.split()]
                if len(values) % 3:
                    raise RuntimeError(f"Malformed position array in {filename}")
                arrays.extend(zip(values[0::3], values[1::3], values[2::3]))
            if not arrays:
                raise RuntimeError(f"No position arrays found in {filename}")
            lo = [min(point[i] for point in arrays) for i in range(3)]
            hi = [max(point[i] for point in arrays) for i in range(3)]
            zone_name = "CTTOUGED" if "CTTOUGED" in filename else "CTTOUGEA"
            anchor = zones[zone_name]
            row = {
                "mesh": filename, "zone": zone_name,
                "local_min_x": lo[0], "local_min_y": lo[1], "local_min_z": lo[2],
                "local_max_x": hi[0], "local_max_y": hi[1], "local_max_z": hi[2],
                "candidate_translation_x": anchor["position_x"],
                "candidate_translation_y": anchor["position_y"],
                "candidate_translation_z": anchor["position_z"],
                "candidate_world_min_x": lo[0] + anchor["position_x"],
                "candidate_world_min_y": lo[1] + anchor["position_y"],
                "candidate_world_min_z": lo[2] + anchor["position_z"],
                "candidate_world_max_x": hi[0] + anchor["position_x"],
                "candidate_world_max_y": hi[1] + anchor["position_y"],
                "candidate_world_max_z": hi[2] + anchor["position_z"],
                "transform_status": "CANDIDATE_FROM_ZONE_CENTER_NOT_CONFIRMED",
            }
            rows.append(row)

    placement_path = out / "canyon_road_candidate_placements.csv"
    with placement_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print(f"Route zones: {len(zones)}")
    print(f"Road candidate placements: {len(rows)}")
    print(f"Zone manifest: {zone_path}")
    print(f"Candidate road manifest: {placement_path}")


if __name__ == "__main__":
    main()
