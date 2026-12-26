#!/usr/bin/env python3
"""Build a verified Canyon DAE extraction/placement manifest from NFSC exports.

Inputs:
  --index archive-index.txt
  --placements-root <directory containing PalmontROADS, PalmontTERRAIN,
                     PalmontSJROADS and PalmontSJTERRAIN folders>
Outputs:
  canyon_mesh_extraction_manifest.csv
  canyon_placement_transform_manifest.csv

The index format is the plain text file emitted by the archive-index workflow.
Placement files are newline-delimited JSON (one Torque/BeamNG object per line).
Only Python's standard library is required.
"""
import argparse
import csv
import json
import re
from pathlib import Path

GROUPS = ("PalmontROADS", "PalmontTERRAIN", "PalmontSJROADS", "PalmontSJTERRAIN")


def read_index(path):
    files = {}
    text = Path(path).read_text(encoding="utf-8-sig")
    # Some artifact versions escaped line endings as literal backslash-n.
    if "\\n" in text and "\n" not in text:
        text = text.replace("\\n", "\n")
    for line in text.splitlines():
        match = re.match(r"\\s*(\\d+)\\s+(levels/.*)", line)
        if match:
            files[match.group(2).lower()] = int(match.group(1))
    return files


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--index", required=True)
    parser.add_argument("--placements-root", required=True)
    parser.add_argument("--output-dir", default=".")
    args = parser.parse_args()

    indexed_files = read_index(args.index)
    root = Path(args.placements_root)
    out = Path(args.output_dir)
    out.mkdir(parents=True, exist_ok=True)
    rows = []

    for group in GROUPS:
        source = root / group / "items.level.json"
        if not source.is_file():
            raise FileNotFoundError(source)
        for line_number, line in enumerate(source.read_text(encoding="utf-8-sig").splitlines(), 1):
            if not line.strip():
                continue
            item = json.loads(line)
            shape = item.get("shapeName")
            if not shape:
                continue
            archive_path = shape.lstrip("/").lower()
            size = indexed_files.get(archive_path)
            if size is None:
                raise ValueError(f"{source}:{line_number}: not present in archive index: {shape}")
            position = item.get("position") or ["", "", ""]
            position = (position + ["", "", ""])[:3]
            scale = item.get("scale", "")
            rows.append({
                "group": group,
                "placement_name": item.get("name", ""),
                "shape_path": shape,
                "archive_path": archive_path,
                "archive_bytes": size,
                "position_x": position[0],
                "position_y": position[1],
                "position_z": position[2],
                "rotation_matrix": ";".join(map(str, item.get("rotationMatrix", []))),
                "scale": ";".join(map(str, scale)) if isinstance(scale, list) else scale,
                "collision_type": item.get("collisionType", ""),
                "render_enabled": item.get("isRenderEnabled", ""),
            })

    unique = {}
    for row in rows:
        unique[row["archive_path"]] = row["archive_bytes"]

    placement_path = out / "canyon_placement_transform_manifest.csv"
    with placement_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

    mesh_path = out / "canyon_mesh_extraction_manifest.csv"
    with mesh_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(("archive_path", "archive_bytes", "placement_group"))
        for path, size in sorted(unique.items()):
            groups = ";".join(
                group for group in GROUPS
                if any(row["archive_path"] == path and row["group"] == group for row in rows)
            )
            writer.writerow((path, size, groups))

    print(f"Placements: {len(rows)}")
    print(f"Unique DAE paths: {len(unique)}")
    print(f"Indexed uncompressed bytes: {sum(unique.values())}")
    print(f"Mesh manifest: {mesh_path}")
    print(f"Transform manifest: {placement_path}")


if __name__ == "__main__":
    main()
