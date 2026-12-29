#!/usr/bin/env python3
"""Extract the CTTOUGED canyon scene assets referenced by level JSON."""
from pathlib import Path, PurePosixPath
import hashlib
import json
import os
import re
import zipfile
import xml.etree.ElementTree as ET

PREFIXES = (
    "RD_CTTOUGEA_ROAD_", "RD_CTTOUGED_ROAD_",
    "TN_CTTOUGEA_", "TN_CTTOUGED_", "TRN_CTTOUGED_",
    "RD_TNDRIFTC_TOUGE_",
)
HASH_PREFIX = re.compile(r"^(?:_x|0x)[0-9a-f]{8}_", re.IGNORECASE)


def parse_records(data):
    text = data.decode("utf-8-sig", errors="replace")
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


def texture_refs(raw_dae):
    root = ET.fromstring(raw_dae)
    refs = []
    for node in root.iter():
        if node.tag.rsplit("}", 1)[-1] == "init_from" and node.text:
            value = node.text.strip().replace(chr(92), "/")
            if ".dds" in value.casefold():
                refs.append(value)
    return refs


def main():
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = parser.parse_args()

    out = args.output_dir.resolve()
    mesh_dir = out / "Meshes"
    texture_dir = out / "Textures"
    json_dir = out / "JSON"
    mesh_dir.mkdir(parents=True, exist_ok=True)
    texture_dir.mkdir(parents=True, exist_ok=True)
    json_dir.mkdir(parents=True, exist_ok=True)

    unresolved_meshes = []
    unresolved_textures = []
    with zipfile.ZipFile(args.archive) as archive:
        files = [item for item in archive.infolist() if not item.is_dir()]
        by_path = {item.filename.casefold(): item for item in files}
        json_entries = [
            item for item in files
            if item.filename.casefold().startswith("levels/nfsc/")
            and item.filename.casefold().endswith(".json")
        ]

        # Recover every JSON file first; all transforms remain source-authentic.
        json_manifest = []
        json_data = {}
        for item in json_entries:
            raw = archive.read(item)
            rel = PurePosixPath(item.filename).relative_to("levels/nfsc")
            target = json_dir.joinpath(*rel.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(raw)
            json_manifest.append({
                "archive_path": item.filename,
                "output": str(target.relative_to(out)),
                "bytes": len(raw),
            })
            json_data[item.filename.casefold()] = raw

        mission_path = "levels/nfsc/main/MissionGroup/items.level.json"
        mission_records = parse_records(json_data.get(mission_path.casefold(), b""))
        zone = next(
            (r for r in mission_records if r.get("name") == "CTTOUGED" and r.get("class") == "Zone"),
            None,
        )
        if zone is None:
            raise SystemExit("CTTOUGED zone not found in original level JSON")
        center = zone.get("position")
        scale = zone.get("scale")
        if not isinstance(center, list) or not isinstance(scale, list):
            raise SystemExit("CTTOUGED zone is missing position/scale")

        placements = []
        unique_route_paths = {}
        for source_path, raw in json_data.items():
            for record in parse_records(raw):
                position = record.get("position")
                shape = record.get("shapeName")
                if (
                    record.get("class") != "TSStatic"
                    or not shape
                    or not isinstance(position, list)
                    or len(position) < 3
                    or not all(abs(float(position[i]) - float(center[i])) <= float(scale[i]) for i in range(3))
                ):
                    continue
                shape_path = str(shape).replace(chr(92), "/").lstrip("/")
                placements.append({
                    "name": record.get("name"),
                    "shapeName": "/" + shape_path,
                    "position": position,
                    "rotationMatrix": record.get("rotationMatrix"),
                    "rotation": record.get("rotation"),
                    "scale": record.get("scale"),
                    "parent": record.get("__parent"),
                    "source_json": source_path,
                })
                unique_route_paths[shape_path.casefold()] = shape_path

        # Add known event road/terrain/tunnel candidates, even when not direct TSStatic refs.
        candidate_paths = {
            item.filename.casefold(): item for item in files
            if "/assets/meshes/" in item.filename.casefold()
            and item.filename.casefold().endswith(".dae")
            and PurePosixPath(item.filename).name.casefold().startswith(tuple(p.casefold() for p in PREFIXES))
        }
        selected_dae = dict(candidate_paths)
        for shape_path in unique_route_paths.values():
            archive_path = shape_path.casefold()
            item = by_path.get(archive_path)
            if item is None:
                unresolved_meshes.append(shape_path)
            else:
                selected_dae[item.filename.casefold()] = item

        if unresolved_meshes:
            raise SystemExit(f"Could not find {len(unresolved_meshes)} JSON-referenced DAE meshes: {unresolved_meshes[:10]}")

        dds_entries = [
            item for item in files
            if "/assets/textures/" in item.filename.casefold()
            and item.filename.casefold().endswith(".dds")
        ]
        by_basename = {}
        for item in dds_entries:
            by_basename.setdefault(PurePosixPath(item.filename).name.casefold(), []).append(item)

        selected_dds = {}
        dae_manifest = []
        for item in sorted(selected_dae.values(), key=lambda x: x.filename.casefold()):
            raw = archive.read(item)
            refs = texture_refs(raw)
            for value in refs:
                basename = HASH_PREFIX.sub("", PurePosixPath(value).name).casefold()
                candidates = by_basename.get(basename, [])
                if not candidates:
                    unresolved_textures.append({
                        "dae": item.filename, "reference": value, "basename": basename
                    })
                else:
                    chosen = sorted(candidates, key=lambda x: x.filename.casefold())[0]
                    selected_dds[chosen.filename.casefold()] = chosen

            target = mesh_dir / PurePosixPath(item.filename).name
            target.write_bytes(raw)
            dae_manifest.append({
                "archive_path": item.filename,
                "output": str(target.relative_to(out)),
                "bytes": len(raw),
                "sha256": hashlib.sha256(raw).hexdigest(),
                "texture_references": refs,
                "is_json_placed_mesh": item.filename.casefold() in unique_route_paths,
            })

        if unresolved_textures:
            raise SystemExit(f"Could not resolve {len(unresolved_textures)} DDS references: {unresolved_textures[:10]}")

        texture_manifest = []
        for item in sorted(selected_dds.values(), key=lambda x: x.filename.casefold()):
            parts = list(PurePosixPath(item.filename).parts)
            index = next((i for i, part in enumerate(parts) if part.casefold() == "textures"), None)
            subpath = PurePosixPath(*parts[index + 1:]) if index is not None else PurePosixPath(PurePosixPath(item.filename).name)
            target = texture_dir.joinpath(*subpath.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read(item))
            texture_manifest.append({
                "archive_path": item.filename,
                "output": str(target.relative_to(out)),
                "bytes": item.file_size,
                "sha256": hashlib.sha256(archive.read(item)).hexdigest(),
            })

        report = {
            "source_archive": args.archive.name,
            "archive_entries": len(files),
            "json_file_count": len(json_manifest),
            "route_zone": {
                "name": "CTTOUGED",
                "position": center,
                "scale_half_extents": scale,
            },
            "route_placement_count": len(placements),
            "route_unique_mesh_count": len(unique_route_paths),
            "route_mesh_paths": sorted(unique_route_paths.values()),
            "dae_mesh_count": len(dae_manifest),
            "dds_texture_count": len(texture_manifest),
            "unresolved_meshes": unresolved_meshes,
            "unresolved_texture_references": unresolved_textures,
            "dae_meshes": dae_manifest,
            "dds_textures": texture_manifest,
            "json_files": json_manifest,
            "notes": [
                "CTTOUGED TSStatic placements and their transforms are extracted from original level JSON.",
                "Additional RD/TN/TRN event mesh candidates are included even when their transform is not directly present in JSON.",
                "The road DAE transform is inferred separately from the placed catseye marker bounds during route audit."
            ],
        }
        (out / "extraction-report.json").write_text(json.dumps(report, indent=2))
        print(json.dumps({
            "archive_entries": len(files),
            "json_file_count": len(json_manifest),
            "route_placement_count": len(placements),
            "route_unique_mesh_count": len(unique_route_paths),
            "dae_mesh_count": len(dae_manifest),
            "dds_texture_count": len(texture_manifest),
            "unresolved_meshes": len(unresolved_meshes),
            "unresolved_texture_references": len(unresolved_textures),
        }, indent=2))


if __name__ == "__main__":
    main()
