#!/usr/bin/env python3
"""Extract a candidate Gold Valley Run road centreline from imported road-surface meshes."""

from __future__ import annotations

import heapq
import json
import math
from pathlib import Path

import numpy as np
from scipy.ndimage import gaussian_filter1d, label
from skimage.draw import polygon
from skimage.morphology import skeletonize

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "GoldValleyRun" / "GoldValleyRoadMeshData.json"
OUTPUT = ROOT / "GoldValleyRun" / "GoldValleyRouteData.json"

X_MIN, X_MAX = -1100.0, 1000.0
Z_MIN, Z_MAX = -900.0, 1000.0
GRID_M = 0.5
SMOOTH_SIGMA_CELLS = 4.0
SAMPLE_SPACING_M = 10.0
OFFICIAL_LENGTH_M = 3.4 * 1609.344
RACE_START_HEIGHT_OFFSET_M = 0.8

NEIGHBORS = [
    (-1, -1, math.sqrt(2.0)), (-1, 0, 1.0), (-1, 1, math.sqrt(2.0)),
    (0, -1, 1.0), (0, 1, 1.0),
    (1, -1, math.sqrt(2.0)), (1, 0, 1.0), (1, 1, math.sqrt(2.0)),
]


def load_road_meshes():
    data = json.loads(SOURCE.read_text(encoding="utf-8"))
    meshes = data.get("road_candidate_meshes", [])
    if not meshes:
        raise RuntimeError("No candidate road meshes were exported by Godot.")
    return meshes


def rasterize(meshes):
    nx = int(round((X_MAX - X_MIN) / GRID_M)) + 1
    nz = int(round((Z_MAX - Z_MIN) / GRID_M)) + 1
    mask = np.zeros((nz, nx), dtype=bool)
    for mesh in meshes:
        vertices = np.asarray(mesh["vertices"], dtype=np.float64)
        indices = np.asarray(mesh["indices"], dtype=np.int32).reshape(-1, 3)
        for tri_indices in indices:
            points = vertices[tri_indices][:, (0, 2)]
            cols = (points[:, 0] - X_MIN) / GRID_M
            rows = (points[:, 1] - Z_MIN) / GRID_M
            rr, cc = polygon(rows, cols, shape=mask.shape)
            mask[rr, cc] = True
    return mask


def build_skeleton(mask):
    skeleton = skeletonize(mask)
    _, component_count = label(skeleton, structure=np.ones((3, 3), dtype=np.uint8))
    if component_count != 1:
        raise RuntimeError(
            f"Road-surface raster produced {component_count} disconnected skeleton components."
        )

    degree = np.zeros_like(skeleton, dtype=np.uint8)
    for dr in (-1, 0, 1):
        for dc in (-1, 0, 1):
            if dr == 0 and dc == 0:
                continue
            degree[
                max(0, dr):degree.shape[0] + min(0, dr),
                max(0, dc):degree.shape[1] + min(0, dc),
            ] += skeleton[
                max(0, -dr):skeleton.shape[0] - max(0, dr),
                max(0, -dc):skeleton.shape[1] - max(0, dc),
            ]

    endpoints = [tuple(map(int, p)) for p in np.argwhere(skeleton & (degree == 1))]
    if len(endpoints) < 2:
        raise RuntimeError(f"Expected at least two route endpoints, found {len(endpoints)}.")
    return skeleton, endpoints


def shortest_path(skeleton, start, finish):
    h, w = skeleton.shape
    distance = {start: 0.0}
    previous = {}
    queue = [(0.0, start)]
    while queue:
        current_distance, current = heapq.heappop(queue)
        if current_distance != distance[current]:
            continue
        if current == finish:
            break
        r, c = current
        for dr, dc, edge_weight in NEIGHBORS:
            nr, nc = r + dr, c + dc
            if nr < 0 or nr >= h or nc < 0 or nc >= w or not skeleton[nr, nc]:
                continue
            neighbor = (nr, nc)
            candidate = current_distance + edge_weight * GRID_M
            if candidate < distance.get(neighbor, float("inf")):
                distance[neighbor] = candidate
                previous[neighbor] = current
                heapq.heappush(queue, (candidate, neighbor))

    if finish not in distance:
        raise RuntimeError("Could not connect the selected route endpoints.")
    path = [finish]
    while path[-1] != start:
        path.append(previous[path[-1]])
    path.reverse()
    coordinates = np.asarray(
        [[X_MIN + col * GRID_M, Z_MIN + row * GRID_M] for row, col in path],
        dtype=np.float64,
    )
    return coordinates, float(distance[finish])


def choose_main_route(skeleton, endpoints):
    # The longest geodesic endpoint pair is the full sprint. Short endpoint branches
    # are source-surface artifacts (e.g. short shoulder/marking pieces), not the race.
    best = None
    for i, start in enumerate(endpoints):
        for finish in endpoints[i + 1:]:
            path, length = shortest_path(skeleton, start, finish)
            if best is None or length > best[0]:
                best = (length, start, finish, path)
    if best is None:
        raise RuntimeError("Could not identify a start-to-finish route.")
    return best[1], best[2], best[3], best[0]


def build_triangle_index(meshes):
    triangle_points = []
    triangle_materials = []
    for mesh in meshes:
        vertices = np.asarray(mesh["vertices"], dtype=np.float64)
        indices = np.asarray(mesh["indices"], dtype=np.int32).reshape(-1, 3)
        points = vertices[indices]
        triangle_points.extend(points)
        triangle_materials.extend([mesh["material"]] * len(points))

    triangles = np.asarray(triangle_points, dtype=np.float64)
    a = triangles[:, 0][:, (0, 2)]
    b = triangles[:, 1][:, (0, 2)]
    c = triangles[:, 2][:, (0, 2)]
    v0 = b - a
    v1 = c - a
    denominator = v0[:, 0] * v1[:, 1] - v1[:, 0] * v0[:, 1]
    bounds_min = np.min(triangles[:, :, (0, 2)], axis=1)
    bounds_max = np.max(triangles[:, :, (0, 2)], axis=1)
    materials = np.asarray(triangle_materials, dtype=object)
    return triangles, a, v0, v1, denominator, bounds_min, bounds_max, materials


def sample_height(x, z, triangle_index):
    triangles, a, v0, v1, denominator, bounds_min, bounds_max, materials = triangle_index
    candidates = np.where(
        (bounds_min[:, 0] - 1e-5 <= x)
        & (bounds_max[:, 0] + 1e-5 >= x)
        & (bounds_min[:, 1] - 1e-5 <= z)
        & (bounds_max[:, 1] + 1e-5 >= z)
        & (np.abs(denominator) > 1e-8)
    )[0]

    heights = []
    for index in candidates:
        point = np.asarray([x, z]) - a[index]
        u = (point[0] * v1[index, 1] - v1[index, 0] * point[1]) / denominator[index]
        v = (v0[index, 0] * point[1] - point[0] * v0[index, 1]) / denominator[index]
        w = 1.0 - u - v
        if u >= -1e-4 and v >= -1e-4 and w >= -1e-4:
            y_values = triangles[index, :, 1]
            y = w * y_values[0] + u * y_values[1] + v * y_values[2]
            heights.append((float(y), str(materials[index])))

    if not heights:
        raise RuntimeError(f"No road surface triangle covers centreline point ({x:.2f}, {z:.2f}).")
    median_height = float(np.median([item[0] for item in heights]))
    selected = min(heights, key=lambda item: abs(item[0] - median_height))
    return selected[0], selected[1]


def resample_route(path_xz, triangle_index):
    smoothed = np.column_stack(
        [
            gaussian_filter1d(path_xz[:, 0], SMOOTH_SIGMA_CELLS, mode="nearest"),
            gaussian_filter1d(path_xz[:, 1], SMOOTH_SIGMA_CELLS, mode="nearest"),
        ]
    )
    smoothed[0] = path_xz[0]
    smoothed[-1] = path_xz[-1]

    segment_lengths = np.linalg.norm(np.diff(smoothed, axis=0), axis=1)
    cumulative = np.concatenate(([0.0], np.cumsum(segment_lengths)))
    route_length = float(cumulative[-1])

    distances = np.arange(0.0, route_length, SAMPLE_SPACING_M)
    if distances.size == 0 or route_length - distances[-1] > 1e-3:
        distances = np.append(distances, route_length)

    x = np.interp(distances, cumulative, smoothed[:, 0])
    z = np.interp(distances, cumulative, smoothed[:, 1])

    points = []
    materials_used = set()
    for px, pz in zip(x, z):
        py, material = sample_height(float(px), float(pz), triangle_index)
        materials_used.add(material)
        points.append([round(float(px), 3), round(py, 3), round(float(pz), 3)])
    return points, distances, route_length, sorted(materials_used)


def interpolate_point(points, distances, target_distance):
    x = np.interp(target_distance, distances, [p[0] for p in points])
    y = np.interp(target_distance, distances, [p[1] for p in points])
    z = np.interp(target_distance, distances, [p[2] for p in points])
    return [round(float(x), 3), round(float(y), 3), round(float(z), 3)]


def main():
    meshes = load_road_meshes()
    mask = rasterize(meshes)
    skeleton, endpoints = build_skeleton(mask)
    _, _, path_xz, raw_length = choose_main_route(skeleton, endpoints)
    triangle_index = build_triangle_index(meshes)
    points, plan_distances, plan_length, materials_used = resample_route(path_xz, triangle_index)
    point_array = np.asarray(points, dtype=np.float64)
    segment_lengths_3d = np.linalg.norm(np.diff(point_array, axis=0), axis=1)
    distances_3d = np.concatenate(([0.0], np.cumsum(segment_lengths_3d)))
    route_length_3d = float(distances_3d[-1])

    race_start_index = min(25, len(points) - 2)
    race_start_distance = float(distances_3d[race_start_index])
    race_length_3d = route_length_3d - race_start_distance

    checkpoints = []
    checkpoint_distance = 500.0
    checkpoint_index = 1
    while checkpoint_distance < race_length_3d - 100.0:
        checkpoints.append(
            {
                "id": checkpoint_index,
                "distance_m": round(checkpoint_distance, 1),
                "position": interpolate_point(
                    points, distances_3d, race_start_distance + checkpoint_distance
                ),
            }
        )
        checkpoint_index += 1
        checkpoint_distance += 500.0

    scale_candidate = OFFICIAL_LENGTH_M / race_length_3d
    race_start_surface_position = points[race_start_index]
    race_start_position = [
        race_start_surface_position[0],
        round(race_start_surface_position[1] + RACE_START_HEIGHT_OFFSET_M, 3),
        race_start_surface_position[2],
    ]
    output = {
        "track": "Gold Valley Run",
        "source": "Gold Valley Run GTA V conversion of the NFS Carbon canyon sprint",
        "extraction_method": "0.5m XZ raster of imported road/pavement material meshes, medial-axis skeleton, longest endpoint-to-endpoint geodesic, 2m Gaussian smoothing, road-triangle height interpolation",
        "grid_resolution_m": GRID_M,
        "smoothing_sigma_m": GRID_M * SMOOTH_SIGMA_CELLS,
        "sample_spacing_m": SAMPLE_SPACING_M,
        "raw_skeleton_length_m": round(raw_length, 2),
        "estimated_plan_length_m": round(plan_length, 2),
        "estimated_centerline_length_m": round(route_length_3d, 2),
        "race_start_index": race_start_index,
        "race_start_distance_m": round(race_start_distance, 2),
        "race_start_height_offset_m": RACE_START_HEIGHT_OFFSET_M,
        "race_length_m": round(race_length_3d, 2),
        "official_reference_length_m": round(OFFICIAL_LENGTH_M, 2),
        "uniform_scale_candidate_to_match_reference": round(scale_candidate, 6),
        "scale_candidate_applied": False,
        "route_origin_position": points[0],
        "race_start_surface_position": race_start_surface_position,
        "race_start_position": race_start_position,
        "finish_position": points[-1],
        "checkpoint_count": len(checkpoints),
        "checkpoints": checkpoints,
        "materials_used": materials_used,
        "points": points,
    }
    OUTPUT.write_text(json.dumps(output, indent=2), encoding="utf-8")

    print("GOLD_VALLEY_ROUTE_DATA_PASS")
    print(f"GOLD_VALLEY_ROUTE_POINTS={len(points)}")
    print(f"GOLD_VALLEY_ROUTE_PLAN_LENGTH_M={plan_length:.2f}")
    print(f"GOLD_VALLEY_ROUTE_LENGTH_3D_M={route_length_3d:.2f}")
    print(f"GOLD_VALLEY_RACE_START_OFFSET_M={race_start_distance:.2f}")
    print(f"GOLD_VALLEY_RACE_LENGTH_3D_M={race_length_3d:.2f}")
    print(f"GOLD_VALLEY_ROUTE_OFFICIAL_REFERENCE_M={OFFICIAL_LENGTH_M:.2f}")
    print(f"GOLD_VALLEY_ROUTE_SCALE_CANDIDATE={scale_candidate:.6f}")
    print(f"GOLD_VALLEY_ROUTE_CHECKPOINTS={len(checkpoints)}")
    print(f"GOLD_VALLEY_ROUTE_START={race_start_position}")
    print(f"GOLD_VALLEY_ROUTE_FINISH={points[-1]}")
    print(f"GOLD_VALLEY_ROUTE_DATA={OUTPUT}")


if __name__ == "__main__":
    main()
