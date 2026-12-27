#!/usr/bin/env python3
"""Extract canyon event zones, spawn metadata and mesh placement references from NFS Carbon JSON."""
from pathlib import Path, PurePosixPath
import argparse
import json


def read_records(path):
    text = path.read_text(encoding="utf-8-sig", errors="replace")
    try:
        value = json.loads(text)
        if isinstance(value, list):
            return [x for x in value if isinstance(x, dict)]
        if isinstance(value, dict):
            return [value]
    except Exception:
        pass
    records = []
    for line in text.splitlines():
        try:
            value = json.loads(line)
            if isinstance(value, dict):
                records.append(value)
        except Exception:
            continue
    return records


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--level-dir", required=True, type=Path)
    parser.add_argument("--mesh-dir", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    json_files = sorted(args.level_dir.rglob("*.json"))
    dae_names = {p.name.casefold() for p in args.mesh_dir.glob("*.dae")}
    zones = []
    spawn_points = []
    shape_refs = []
    all_records = 0

    for path in json_files:
        records = read_records(path)
        all_records += len(records)
        for record in records:
            spawns = record.get("spawnPoints", [])
            if isinstance(spawns, list):
                for spawn in spawns:
                    if isinstance(spawn, dict):
                        spawn_points.append({
                            "file": str(path.relative_to(args.level_dir)),
                            "translationId": spawn.get("translationId"),
                            "objectname": spawn.get("objectname"),
                            "position": spawn.get("position"),
                            "rotation": spawn.get("rotation"),
                        })
            name = str(record.get("name", ""))
            shape = str(record.get("shapeName", ""))
            if record.get("class") == "Zone" and any(k in name.casefold() for k in ("cttougea", "cttouged", "tndriftc")):
                zones.append({
                    "file": str(path.relative_to(args.level_dir)),
                    "name": name,
                    "position": record.get("position"),
                    "rotation": record.get("rotation"),
                    "rotationMatrix": record.get("rotationMatrix"),
                    "scale": record.get("scale"),
                })
            if "spawn" in name.casefold() or "spawn" in str(record.get("objectname", "")).casefold():
                spawn_points.append({
                    "file": str(path.relative_to(args.level_dir)),
                    "name": name,
                    "objectname": record.get("objectname"),
                    "position": record.get("position"),
                    "rotation": record.get("rotation"),
                    "rotationMatrix": record.get("rotationMatrix"),
                })
            if shape:
                basename = PurePosixPath(shape.replace(chr(92), "/")).name.casefold()
                shape_refs.append({
                    "file": str(path.relative_to(args.level_dir)),
                    "name": name,
                    "shapeName": shape,
                    "position": record.get("position"),
                    "rotation": record.get("rotation"),
                    "rotationMatrix": record.get("rotationMatrix"),
                    "scale": record.get("scale"),
                    "direct_dae_match": basename in dae_names,
                })

    direct_matches = [x for x in shape_refs if x["direct_dae_match"]]
    result = {
        "json_files": len(json_files),
        "records_parsed": all_records,
        "shape_references": len(shape_refs),
        "unique_shape_names": len({x["shapeName"] for x in shape_refs}),
        "direct_matches_to_extracted_dae": len(direct_matches),
        "canyon_zones": zones,
        "spawn_point_records": spawn_points,
        "direct_mesh_placement_matches": direct_matches,
        "notes": [
            "Zone positions are event-region anchors, not proof of individual DAE mesh transforms.",
            "Only direct shapeName-to-DAE basename matches are counted; an indirect prefab or runtime placement reference may still exist outside these JSON files."
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
