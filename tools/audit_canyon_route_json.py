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

def mesh_triangle_data(mesh_dir, filename):
    path = mesh_dir / filename
    if not path.is_file():
        return None, None
    root = ET.parse(path).getroot()
    for geometry in root.findall(".//c:library_geometries/c:geometry", NS):
        mesh = geometry.find("c:mesh", NS)
        if mesh is None:
            continue
        vertices_node = mesh.find("c:vertices", NS)
        if vertices_node is None:
            continue
        position_input = next(
            (item for item in vertices_node.findall("c:input", NS) if item.attrib.get("semantic") == "POSITION"),
            None,
        )
        if position_input is None:
            continue
        source_id = position_input.attrib.get("source", "").lstrip("#")
        source = mesh.find(f"c:source[@id='{source_id}']", NS)
        array = source.find("c:float_array", NS) if source is not None else None
        if array is None or not array.text:
            continue
        vertices = np.fromstring(array.text, sep=" ", dtype=np.float64).reshape((-1, 3))

        triangles = []
        for primitive in mesh:
            primitive_type = primitive.tag.split("}")[-1]
            if primitive_type not in ("triangles", "polylist"):
                continue
            inputs = primitive.findall("c:input", NS)
            vertex_input = next((item for item in inputs if item.attrib.get("semantic") == "VERTEX"), None)
            p_element = primitive.find("c:p", NS)
            if vertex_input is None or p_element is None or not p_element.text:
                continue
            vertex_offset = int(vertex_input.attrib.get("offset", 0))
            stride = max(int(item.attrib.get("offset", 0)) for item in inputs) + 1
            indices = np.fromstring(p_element.text, sep=" ", dtype=np.int64)
            indices = indices.reshape((-1, stride))[:, vertex_offset]
            if primitive_type == "triangles":
                triangles.extend(indices.reshape((-1, 3)).tolist())
                continue
            vcount_element = primitive.find("c:vcount", NS)
            if vcount_element is None or not vcount_element.text:
                continue
            counts = np.fromstring(vcount_element.text, sep=" ", dtype=np.int64)
            cursor = 0
            for count in counts:
                polygon = indices[cursor:cursor + count]
                for index in range(1, len(polygon) - 1):
                    triangles.append([int(polygon[0]), int(polygon[index]), int(polygon[index + 1])])
                cursor += count
        if not triangles:
            continue
        return vertices, np.asarray(triangles, dtype=np.int64)
    return None, None


def road_surface_height_query(point_xy, tri_a, edge_ab, edge_ac, inv_denom, valid_denom, tri_z):
    relative = np.asarray(point_xy, dtype=np.float64)[None, :] - tri_a
    u = (relative[:, 0] * edge_ac[:, 1] - edge_ac[:, 0] * relative[:, 1]) * inv_denom
    v = (edge_ab[:, 0] * relative[:, 1] - relative[:, 0] * edge_ab[:, 1]) * inv_denom
    inside = valid_denom & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.0 + 1e-6)
    if not np.any(inside):
        return None
    z = tri_z[:, 0] + u * (tri_z[:, 1] - tri_z[:, 0]) + v * (tri_z[:, 2] - tri_z[:, 0])
    return float(np.mean(z[inside]))


def build_route_centerline(catseyes, marker_order, road_vertices, road_triangles, road_origin_source):
    triangle_vertices = road_vertices[road_triangles]
    tri_a = triangle_vertices[:, 0, :2]
    tri_b = triangle_vertices[:, 1, :2]
    tri_c = triangle_vertices[:, 2, :2]
    edge_ab = tri_b - tri_a
    edge_ac = tri_c - tri_a
    denominator = edge_ab[:, 0] * edge_ac[:, 1] - edge_ac[:, 0] * edge_ab[:, 1]
    valid_denom = np.abs(denominator) > 1e-10
    inv_denom = np.zeros_like(denominator)
    inv_denom[valid_denom] = 1.0 / denominator[valid_denom]
    tri_z = triangle_vertices[:, :, 2]

    ordered = catseyes[marker_order]
    raw_offsets = []
    raw_widths = []
    lateral_vectors = []
    local_markers = []
    sample_offsets = np.arange(-15.0, 15.01, 0.5)

    for index, marker_world in enumerate(ordered):
        if index == 0:
            tangent = ordered[1, :2] - ordered[0, :2]
        elif index == len(ordered) - 1:
            tangent = ordered[-1, :2] - ordered[-2, :2]
        else:
            tangent = ordered[index + 1, :2] - ordered[index - 1, :2]
        tangent /= max(float(np.linalg.norm(tangent)), 1e-9)
        lateral = np.asarray([-tangent[1], tangent[0]], dtype=np.float64)
        local_marker = marker_world[:2] - road_origin_source[:2]

        covered = []
        for offset in sample_offsets:
            height = road_surface_height_query(
                local_marker + lateral * offset,
                tri_a, edge_ab, edge_ac, inv_denom, valid_denom, tri_z,
            )
            covered.append(height is not None)

        covered_indices = np.where(np.asarray(covered, dtype=bool))[0]
        if covered_indices.size == 0:
            raise SystemExit(f"Road cross-section does not cover route marker {index}")

        groups = np.split(covered_indices, np.where(np.diff(covered_indices) > 1)[0] + 1)
        selected = min(
            groups,
            key=lambda group: 0.0 if sample_offsets[group[0]] <= 0.0 <= sample_offsets[group[-1]]
            else min(abs(sample_offsets[group[0]]), abs(sample_offsets[group[-1]])),
        )
        low_offset = float(sample_offsets[selected[0]])
        high_offset = float(sample_offsets[selected[-1]])
        raw_offsets.append((low_offset + high_offset) * 0.5)
        raw_widths.append(high_offset - low_offset)
        lateral_vectors.append(lateral)
        local_markers.append(local_marker)

    # Smooth small triangle-boundary variations while preserving the road's broad centerline.
    offsets = np.asarray(raw_offsets, dtype=np.float64)
    kernel = np.asarray([1.0, 2.0, 3.0, 2.0, 1.0], dtype=np.float64)
    kernel /= kernel.sum()
    padded = np.pad(offsets, (2, 2), mode="edge")
    smoothed_offsets = np.convolve(padded, kernel, mode="valid")

    centerline_records = []
    centerline_world = []
    for index, (marker_world, local_marker, lateral, offset, width) in enumerate(
        zip(ordered, local_markers, lateral_vectors, smoothed_offsets, raw_widths)
    ):
        center_xy = local_marker + lateral * float(offset)
        road_height_local = road_surface_height_query(
            center_xy, tri_a, edge_ab, edge_ac, inv_denom, valid_denom, tri_z,
        )
        if road_height_local is None:
            center_xy = local_marker + lateral * float(raw_offsets[index])
            offset = raw_offsets[index]
            road_height_local = road_surface_height_query(
                center_xy, tri_a, edge_ab, edge_ac, inv_denom, valid_denom, tri_z,
            )
        if road_height_local is None:
            raise SystemExit(f"Could not resolve road height at route centerline marker {index}")
        world_source = np.asarray([
            center_xy[0] + road_origin_source[0],
            center_xy[1] + road_origin_source[1],
            road_height_local + road_origin_source[2],
        ], dtype=np.float64)
        centerline_world.append(world_source)
        centerline_records.append({
            "marker_index": int(index),
            "anchor_catseye_source": marker_world.tolist(),
            "centerline_source": world_source.tolist(),
            "centerline_godot_y_up": [
                float(world_source[0]),
                float(world_source[2] + 0.7),
                float(-world_source[1]),
            ],
            "lateral_offset_from_marker_m": float(offset),
            "road_width_m": float(width),
        })
    return centerline_records, np.asarray(centerline_world, dtype=np.float64)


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


def route_marker_record(
    name,
    marker_position,
    tangent,
    road_vertices_world,
    offset_height=0.7,
    anchor_catseye_source=None,
):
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
        "anchor_catseye_source": (
            np.asarray(anchor_catseye_source, dtype=np.float64).tolist()
            if anchor_catseye_source is not None
            else marker_position.tolist()
        ),
        "centerline_source": marker_position.tolist(),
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
    catseye_center_source = list(inferred_source_position)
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

    road_vertices_local, road_triangles = mesh_triangle_data(args.mesh_dir, "RD_CTTOUGED_ROAD_01.dae")
    route_spawn_points = {}
    route_centerline_records = []
    route_centerline_points_godot = []
    road_vertical_registration = {"status": "not_checked"}
    if road_vertices_local is not None and road_triangles is not None:
        marker_order = ordered_marker_path(catseyes, radius=45.0)[::-1].copy()
        road_origin_source = np.asarray(inferred_source_position, dtype=np.float64)

        # The catseye placements are the strongest available world-space road-height
        # anchors. Register the road mesh vertically against all 149 markers instead
        # of assuming that the marker bounding-box center is also the road's Z origin.
        triangle_vertices = road_vertices_local[road_triangles]
        tri_a = triangle_vertices[:, 0, :2]
        edge_ab = triangle_vertices[:, 1, :2] - tri_a
        edge_ac = triangle_vertices[:, 2, :2] - tri_a
        denominator = edge_ab[:, 0] * edge_ac[:, 1] - edge_ac[:, 0] * edge_ab[:, 1]
        valid_denom = np.abs(denominator) > 1e-10
        inv_denom = np.zeros_like(denominator)
        inv_denom[valid_denom] = 1.0 / denominator[valid_denom]
        tri_z = triangle_vertices[:, :, 2]
        # The current JSON catseye TSStatic origins are consistently about
        # 2 m above the original scene's catseye origins. Use the original
        # Canyon_03 XOs DAE markers, which also anchor the legacy environment,
        # so road and scenery share the same source-space registration.
        legacy_marker_path = Path("Canyon03/XOs/PalmontCity.dae")
        if not legacy_marker_path.is_file():
            raise SystemExit(f"Missing legacy catseye registration source: {legacy_marker_path}")
        legacy_root = ET.parse(legacy_marker_path).getroot()
        legacy_catseyes = []
        for node in legacy_root.findall(".//c:library_visual_scenes/c:visual_scene/c:node", NS):
            node_name = node.attrib.get("name") or node.attrib.get("id") or ""
            if "CatsEyeOrange" not in node_name:
                continue
            matrix_node = node.find("c:matrix", NS)
            if matrix_node is not None and matrix_node.text:
                matrix_values = np.fromstring(matrix_node.text, sep=" ", dtype=np.float64)
                if matrix_values.size == 16:
                    legacy_catseyes.append(np.asarray(
                        [matrix_values[3], matrix_values[7], matrix_values[11]],
                        dtype=np.float64,
                    ))
                    continue
            translate_node = node.find("c:translate", NS)
            if translate_node is not None and translate_node.text:
                translation = np.fromstring(translate_node.text, sep=" ", dtype=np.float64)
                if translation.size >= 3:
                    legacy_catseyes.append(translation[:3])
        if len(legacy_catseyes) != 149:
            raise SystemExit(
                f"Expected 149 legacy catseye markers in {legacy_marker_path}, found {len(legacy_catseyes)}"
            )

        marker_height_deltas = []
        for marker in legacy_catseyes:
            local_height = road_surface_height_query(
                marker[:2] - road_origin_source[:2],
                tri_a, edge_ab, edge_ac, inv_denom, valid_denom, tri_z,
            )
            if local_height is not None:
                marker_height_deltas.append(
                    float(marker[2] + 148.0 - (local_height + road_origin_source[2]))
                )
        if len(marker_height_deltas) < int(len(legacy_catseyes) * 0.95):
            raise SystemExit(
                f"Road vertical registration only matched {len(marker_height_deltas)} of {len(legacy_catseyes)} legacy catseye markers"
            )
        road_z_correction = float(np.median(marker_height_deltas))
        residuals = np.asarray(marker_height_deltas, dtype=np.float64) - road_z_correction
        road_vertical_registration = {
            "status": "registered",
            "method": "median vertical delta from original Canyon_03 XOs catseye markers (registered at +148m) to road surface at matching XY",
            "anchor_source": str(legacy_marker_path),
            "legacy_marker_offset_z_m": 148.0,
            "markers_matched": len(marker_height_deltas),
            "markers_expected": len(legacy_catseyes),
            "translation_z_correction_m": road_z_correction,
            "residual_median_abs_m": float(np.median(np.abs(residuals))),
            "residual_p95_abs_m": float(np.percentile(np.abs(residuals), 95)),
            "residual_max_abs_m": float(np.max(np.abs(residuals))),
        }
        road_origin_source[2] += road_z_correction
        inferred_source_position[2] += road_z_correction
        inferred_godot_position[1] += road_z_correction
        road_vertices_world = road_vertices_local + road_origin_source
        centerline_records, centerline_world = build_route_centerline(
            catseyes,
            marker_order,
            road_vertices_local,
            road_triangles,
            road_origin_source,
        )
        route_centerline_records = centerline_records
        route_centerline_points_godot = [item["centerline_godot_y_up"] for item in centerline_records]
        start_index, start_next = marker_order[0], marker_order[1]
        finish_previous, finish_index = marker_order[-2], marker_order[-1]
        ordered_catseyes = catseyes[marker_order]
        ordered_centerline = centerline_world
        catseye_spacing = np.linalg.norm(ordered_catseyes[1:] - ordered_catseyes[:-1], axis=1)
        centerline_spacing = np.linalg.norm(ordered_centerline[1:] - ordered_centerline[:-1], axis=1)
        route_spawn_points = {
            "start": route_marker_record(
                "RaceStart",
                ordered_centerline[0],
                ordered_centerline[1] - ordered_centerline[0],
                road_vertices_world,
                anchor_catseye_source=catseyes[start_index],
            ),
            "finish": route_marker_record(
                "RaceFinish",
                ordered_centerline[-1],
                ordered_centerline[-1] - ordered_centerline[-2],
                road_vertices_world,
                anchor_catseye_source=catseyes[finish_index],
            ),
            "catseye_path_order": marker_order,
            "catseye_path_spacing_m": {
                "minimum": float(np.min(catseye_spacing)),
                "maximum": float(np.max(catseye_spacing)),
            },
            "route_centerline_spacing_m": {
                "minimum": float(np.min(centerline_spacing)),
                "maximum": float(np.max(centerline_spacing)),
            },
        }

    shared_route_environment_assets = [
        {
            "dae": path.name,
            "mesh_local_bounds": mesh_bounds(args.mesh_dir, path.name),
            "placement_status": "excluded_unverified",
            "confidence": "unverified; no individual source transform record is available",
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
            "center": catseye_center_source,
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
        "road_vertical_registration": road_vertical_registration,
        "inferred_structures": inferred_structures,
        "shared_route_environment_assets": shared_route_environment_assets,
        "route_spawn_points": route_spawn_points,
        "route_centerline_points_godot": route_centerline_points_godot,
        "route_centerline_records": route_centerline_records,
        "notes": [
            "The 609 CTTOUGED TSStatic placements and their position/rotation/scale values come directly from the original JSON records.",
            "RaceStart and RaceFinish are inferred from the two endpoints of the 149-marker catseye chain in reversed order; RaceStart is the former finish endpoint and the nearest road vertex is used as the ground anchor.",
            "The CTTOUGED road DAE is not directly referenced by shapeName. Its XY translation is inferred from the 149 placed XOS_CATSEYEORANGE markers; its vertical translation is corrected by the median catseye-to-road-surface height delta across the route.",
            "The inferred road transform is high-confidence geometric registration, not a verbatim transform record from JSON. The vertical registration report includes matched-marker count and residual percentiles.",
            "Tunnel A/B, bridge and waterfall transforms are inferred from the bounding boxes of their corresponding placed light/barrier/scenic markers; these are not direct JSON transforms.",
            "The 11 TN_CTTOUGED terrain, rock, stump, lookout and ramp meshes have no verified individual transforms and are excluded from the Godot candidate until their original placements are recovered.",
            "The 149 catseye objects are not consistently centered across the road. Route test waypoints are derived from the road mesh cross-section centerline, not the raw catseye placement line.",
            "Zone scale is treated as the source zone's spatial scale; all 609 CTTOUGED placements are inside the resulting route bounds.",
            "The source info.json contains spawn point names but no world positions; the referenced Canyon_01Spawn etc. are not present in PlayerDropPoints/items.level.json."
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2))
    print(json.dumps({k: v for k, v in result.items() if k != "route_placements"}, indent=2))


if __name__ == "__main__":
    main()
