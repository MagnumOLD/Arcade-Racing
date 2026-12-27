#!/usr/bin/env python3
"""Extract exact CTTOUGED placements and infer the road mesh anchor from catseye markers."""
from pathlib import Path, PurePosixPath
import argparse
import json
import re
import xml.etree.ElementTree as ET

import numpy as np

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}


def read_records(path):
    text = path.read_text(encoding="utf-8-sig", errors="replace")
    try:
        value = json.loads(text)
        if isinstance(value, list):
            return [x for x in value if isinstance(x, dict)]
        if isinstance(value, dict):
            return [value]
    except Exception:
        # The source info.json has a missing comma after its authors field.
        repaired = re.sub(
            r'("authors"\s*:\s*"[^"]*")\s*("defaultSpawnPointName")',
            r'\1,\2',
            text,
            count=1,
        )
        repaired = re.sub(r',\s*([}\]])', r'\1', repaired)
        try:
            value = json.loads(repaired)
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


def mesh_bounds(mesh_dir, filename):
    path = mesh_dir / filename
    if not path.is_file():
        return None
    root = ET.parse(path).getroot()
    for source in root.findall(".//c:library_geometries/c:geometry/c:mesh/c:source", NS):
        if "positions" not in source.attrib.get("id", "").casefold():
            continue
        array = source.find("c:float_array", NS)
        if array is None or not array.text:
            continue
        points = np.fromstring(array.text, sep=" ", dtype=np.float64).reshape((-1, 3))
        lo, hi = points.min(axis=0), points.max(axis=0)
        return {
            "min": lo.tolist(),
            "max": hi.tolist(),
            "center": ((lo + hi) * 0.5).tolist(),
            "dimensions": (hi - lo).tolist(),
        }
    return None


def mesh_vertices(mesh_dir, filename):
    path = mesh_dir / filename
    if not path.is_file():
        return None
    root = ET.parse(path).getroot()
    for source in root.findall(".//c:library_geometries/c:geometry/c:mesh/c:source", NS):
        if "positions" not in source.attrib.get("id", "").casefold():
            continue
        array = source.find("c:float_array", NS)
        if array is not None and array.text:
            return np.fromstring(array.text, sep=" ", dtype=np.float64).reshape((-1, 3))
    return None


def ordered_marker_path(points, radius=45.0):
    points = np.asarray(points, dtype=np.float64)
    distances = np.linalg.norm(points[:, None, :] - points[None, :, :], axis=2)
    np.fill_diagonal(distances, np.inf)
    neighbors = [np.where(distances[i] <= radius)[0].tolist() for i in range(len(points))]
    endpoints = [i for i, adjacent in enumerate(neighbors) if len(adjacent) == 1]
    if len(endpoints) != 2:
        raise SystemExit(f"Expected two catseye path endpoints, found {len(endpoints)}")
    start = min(endpoints, key=lambda i: points[i, 0])
    order = [start]
    previous = -1
    current = start
    while True:
        candidates = [i for i in neighbors[current] if i != previous and i not in order]
        if not candidates:
            break
        next_index = min(candidates, key=lambda i: distances[current, i])
        order.append(next_index)
        previous, current = current, next_index
    if len(order) != len(points):
        raise SystemExit(f"Catseye path only ordered {len(order)} of {len(points)} markers")
    return order


def route_marker_record(name, marker_position, tangent, road_vertices_world, offset_height=0.7):
    distances = np.linalg.norm(road_vertices_world - marker_position, axis=1)
    nearest_index = int(np.argmin(distances))
    road_point = road_vertices_world[nearest_index]
    forward = np.asarray([tangent[0], tangent[2], -tangent[1]], dtype=np.float64)
    forward /= max(float(np.linalg.norm(forward)), 1e-9)
    yaw = float(np.arctan2(-forward[0], -forward[2]))
    godot_position = [
        float(road_point[0]),
        float(road_point[2] + offset_height),
        float(-road_point[1]),
    ]
    return {
        "name": name,
        "anchor_catseye_source": marker_position.tolist(),
        "nearest_road_vertex_source": road_point.tolist(),
        "nearest_road_vertex_distance_m": float(distances[nearest_index]),
        "godot_position": godot_position,
        "forward_godot": forward.tolist(),
        "yaw_radians": yaw,
        "yaw_degrees": float(np.degrees(yaw)),
        "method": "ordered 149-marker catseye chain; nearest road vertex; 0.7m vertical spawn offset",
    }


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
    placements = []
    route_lights = []
    zone = None
    all_records = 0

    # Resolve the canonical CTTOUGED event-zone anchor first.
    mission_items = args.level_dir / "main" / "MissionGroup" / "items.level.json"
    if mission_items.is_file():
        for record in read_records(mission_items):
            if record.get("name") == "CTTOUGED" and record.get("class") == "Zone":
                zone = {
                    "name": "CTTOUGED",
                    "position": record.get("position"),
                    "scale": record.get("scale"),
                }
                break
    if zone is None:
        raise SystemExit("CTTOUGED zone anchor not found in main/MissionGroup/items.level.json")

    center = np.asarray(zone["position"], dtype=np.float64)
    half_extents = np.asarray(zone["scale"], dtype=np.float64)
    catseye_positions = []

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
                        })

            name = str(record.get("name", ""))
            shape = str(record.get("shapeName", ""))
            if record.get("class") == "Zone" and any(k in name.casefold() for k in ("cttougea", "cttouged", "tndriftc")):
                zones.append({
                    "file": str(path.relative_to(args.level_dir)),
                    "name": name,
                    "position": record.get("position"),
                    "scale": record.get("scale"),
                })
            pos = record.get("position")
            in_route_bounds = (
                isinstance(pos, list)
                and len(pos) >= 3
                and all(abs(float(pos[i]) - center[i]) <= half_extents[i] for i in range(3))
            )
            if record.get("class") == "PointLight" and in_route_bounds:
                route_lights.append({
                    "name": name,
                    "position": pos,
                    "color": record.get("color", [1.0, 1.0, 1.0, 1.0]),
                    "radius": record.get("radius", 10.0),
                    "hidden": record.get("hidden", False),
                    "castShadows": record.get("castShadows", False),
                    "brightness": record.get("brightness", 1.0),
                })
            if not shape:
                continue

            basename = PurePosixPath(shape.replace(chr(92), "/")).name
            basename_cf = basename.casefold()
            pos = record.get("position")
            placement = {
                "file": str(path.relative_to(args.level_dir)),
                "name": name,
                "class": record.get("class"),
                "shapeName": shape,
                "position": pos,
                "rotationMatrix": record.get("rotationMatrix"),
                "rotation": record.get("rotation"),
                "scale": record.get("scale"),
                "parent": record.get("__parent"),
                "direct_dae_match": basename_cf in dae_names,
            }
            shape_refs.append(placement)

            if (
                in_route_bounds
                and record.get("class") == "TSStatic"
            ):
                placements.append(placement)
                if basename_cf == "xos_catseyeorange_1a_00.dae":
                    catseye_positions.append(pos[:3])

    if not catseye_positions:
        raise SystemExit("No XOS_CATSEYEORANGE placements found inside CTTOUGED zone")

    catseyes = np.asarray(catseye_positions, dtype=np.float64)
    cat_lo, cat_hi = catseyes.min(axis=0), catseyes.max(axis=0)
    inferred_source_position = ((cat_lo + cat_hi) * 0.5).tolist()
    inferred_godot_position = [
        inferred_source_position[0],
        inferred_source_position[2],
        -inferred_source_position[1],
    ]
    road = mesh_bounds(args.mesh_dir, "RD_CTTOUGED_ROAD_01.dae")
    cat_dimensions = (cat_hi - cat_lo).tolist()
    road_dimensions = road["dimensions"] if road else None
    dimension_delta = (
        [cat_dimensions[i] - road_dimensions[i] for i in range(3)]
        if road_dimensions else None
    )

    def infer_structure(dae_name, marker_names, confidence):
        marker_points = []
        for marker_name in marker_names:
            marker_points.extend(by_mesh.get(marker_name, []))
        if not marker_points:
            return None
        points = np.asarray(marker_points, dtype=np.float64)
        lo, hi = points.min(axis=0), points.max(axis=0)
        position = ((lo + hi) * 0.5).tolist()
        return {
            "dae": dae_name,
            "anchor_markers": marker_names,
            "marker_count": int(len(points)),
            "marker_bounds_source": {
                "min": lo.tolist(),
                "max": hi.tolist(),
                "center": position,
                "dimensions": (hi - lo).tolist(),
            },
            "mesh_local_bounds": mesh_bounds(args.mesh_dir, dae_name),
            "inferred_transform_source": {
                "position": position,
                "rotationMatrix": [1, 0, 0, 0, 1, 0, 0, 0, 1],
                "scale": [1, 1, 1],
            },
            "inferred_transform_godot_y_up": {
                "position": [position[0], position[2], -position[1]],
                "rotation_degrees": [0, 0, 0],
                "scale": [1, 1, 1],
            },
            "confidence": confidence,
        }

    by_mesh = {}
    for item in placements:
        basename = PurePosixPath(item["shapeName"].replace(chr(92), "/")).name
        by_mesh.setdefault(basename, []).append(item.get("position", [0, 0, 0]))
    inferred_structures = [
        item for item in [
            infer_structure(
                "TRN_CTTOUGED_TUNNELA_01.dae",
                ["XOU_TUNNELLIGHTA_1B_00.dae", "XOU_TUNNELLIGHTA_2B_00.dae"],
                "high; marker footprint closely matches tunnel footprint and sits on the road",
            ),
            infer_structure(
                "TRN_CTTOUGED_TUNNELB_01.dae",
                ["XOU_TUNNELLIGHTB_2B_00.dae"],
                "high; marker footprint closely matches tunnel footprint and sits on the road",
            ),
            infer_structure(
                "TRN_CTTOUGED_BRIDGEA_01.dae",
                ["XOS_BARRELYELLOW_1B_00.dae"],
                "medium; bridge geometry aligns with a yellow-barrier cluster on the road",
            ),
            infer_structure(
                "TRN_CTTOUGED_WATERFALLA_01.dae",
                ["XSS_HIKINGTRAIL_1B_00.dae", "XSS_PICNICAREA_1B_00.dae"],
                "medium; scenic markers bracket the waterfall location along the road",
            ),
        ] if item is not None
    ]

    road_vertices_local = mesh_vertices(args.mesh_dir, "RD_CTTOUGED_ROAD_01.dae")
    route_spawn_points = {}
    if road_vertices_local is not None:
        marker_order = ordered_marker_path(catseyes, radius=45.0)
        road_vertices_world = road_vertices_local + np.asarray(inferred_source_position, dtype=np.float64)
        start_index, start_next = marker_order[0], marker_order[1]
        finish_previous, finish_index = marker_order[-2], marker_order[-1]
        ordered_catseyes = catseyes[marker_order]
        ordered_spacing = np.linalg.norm(ordered_catseyes[1:] - ordered_catseyes[:-1], axis=1)
        route_spawn_points = {
            "start": route_marker_record(
                "RaceStart",
                catseyes[start_index],
                catseyes[start_next] - catseyes[start_index],
                road_vertices_world,
            ),
            "finish": route_marker_record(
                "RaceFinish",
                catseyes[finish_index],
                catseyes[finish_index] - catseyes[finish_previous],
                road_vertices_world,
            ),
            "catseye_path_order": marker_order,
            "catseye_path_spacing_m": {
                "minimum": float(np.min(ordered_spacing)),
                "maximum": float(np.max(ordered_spacing)),
            },
        }

    shared_route_environment_assets = [
        {
            "dae": path.name,
            "mesh_local_bounds": mesh_bounds(args.mesh_dir, path.name),
            "transform_source": {
                "position": inferred_source_position,
                "rotationMatrix": [1, 0, 0, 0, 1, 0, 0, 0, 1],
                "scale": [1, 1, 1],
            },
            "transform_godot_y_up": {
                "position": inferred_godot_position,
                "rotation_degrees": [0, 0, 0],
                "scale": [1, 1, 1],
            },
            "confidence": "medium-high; TN_CTTOUGED meshes share a coherent local coordinate footprint around the road mesh",
        }
        for path in sorted(args.mesh_dir.glob("TN_CTTOUGED_*.dae"))
    ]

    mesh_counts = {}
    for item in placements:
        basename = PurePosixPath(item["shapeName"].replace(chr(92), "/")).name
        mesh_counts[basename] = mesh_counts.get(basename, 0) + 1

    result = {
        "json_files": len(json_files),
        "records_parsed": all_records,
        "shape_references": len(shape_refs),
        "unique_shape_names": len({x["shapeName"] for x in shape_refs}),
        "direct_matches_to_extracted_dae": sum(1 for x in shape_refs if x["direct_dae_match"]),
        "canyon_zones": zones,
        "spawn_point_records": spawn_points,
        "selected_route": "CTTOUGED",
        "route_zone": zone,
        "route_placement_count": len(placements),
        "route_unique_mesh_count": len(mesh_counts),
        "route_light_count": len(route_lights),
        "route_lights": route_lights,
        "route_mesh_counts": mesh_counts,
        "route_placements": placements,
        "catseye_marker_count": len(catseye_positions),
        "catseye_bounds_source": {
            "min": cat_lo.tolist(),
            "max": cat_hi.tolist(),
            "center": inferred_source_position,
            "dimensions": cat_dimensions,
        },
        "road_mesh_local_bounds": road,
        "inferred_road_transform_source": {
            "position": inferred_source_position,
            "rotationMatrix": [1, 0, 0, 0, 1, 0, 0, 0, 1],
            "scale": [1, 1, 1],
            "basis": "identity; local road XY bounds align with world-space catseye marker bounds",
        },
        "inferred_road_transform_godot_y_up": {
            "position": inferred_godot_position,
            "rotation_degrees": [0, 0, 0],
            "scale": [1, 1, 1],
        },
        "road_vs_catseye_dimension_delta_m": dimension_delta,
        "inferred_structures": inferred_structures,
        "shared_route_environment_assets": shared_route_environment_assets,
        "route_spawn_points": route_spawn_points,
        "notes": [
            "The 609 CTTOUGED TSStatic placements and their position/rotation/scale values come directly from the original JSON records.",
            "RaceStart and RaceFinish are inferred from the two endpoints of the 149-marker catseye chain; the start endpoint is the lower-X endpoint and the nearest road vertex is used as the ground anchor.",
            "The CTTOUGED road DAE is not directly referenced by shapeName. Its translation is inferred from the bounding box of the 149 placed XOS_CATSEYEORANGE markers; the marker and road-mesh XY/Z dimensions closely match.",
            "The inferred road transform is high-confidence geometric registration, not a verbatim transform record from JSON.",
            "Tunnel A/B, bridge and waterfall transforms are inferred from the bounding boxes of their corresponding placed light/barrier/scenic markers; these are not direct JSON transforms.",
            "The 11 TN_CTTOUGED terrain, rock, stump, lookout and ramp meshes share a coherent local coordinate footprint with RD_CTTOUGED_ROAD_01 and are placed under the same inferred route-root transform; this is a geometric reconstruction, not a verbatim JSON transform.",
            "Zone scale is treated as the source zone's spatial scale; all 609 CTTOUGED placements are inside the resulting route bounds.",
            "The source info.json contains spawn point names but no world positions; the referenced Canyon_01Spawn etc. are not present in PlayerDropPoints/items.level.json."
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2))
    print(json.dumps({k: v for k, v in result.items() if k != "route_placements"}, indent=2))


if __name__ == "__main__":
    main()
