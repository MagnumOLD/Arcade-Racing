#!/usr/bin/env python3
"""Convert an assembled RX-7 OBJ into a pivot-preserving glTF binary.

The source 3DS audit established that OBJ vertex positions are already in
assembled vehicle coordinates, while the separate pivot manifest stores the
original object origins. This converter moves each object's vertices into its
pivot-local space and writes the pivot as the node translation.

Dependencies: numpy, trimesh
"""
import argparse
import csv
from pathlib import Path
import numpy as np
import trimesh

AXIS_MAP = np.array([[1.0, 0.0, 0.0],
                     [0.0, 0.0, 1.0],
                     [0.0, -1.0, 0.0]], dtype=np.float64)


def read_pivots(path):
    with open(path, newline="", encoding="utf-8-sig") as handle:
        rows = list(csv.DictReader(handle))
    return {
        row["object"]: np.array([
            float(row["pivot_x_mm"]),
            float(row["pivot_y_mm"]),
            float(row["pivot_z_mm"]),
        ], dtype=np.float64)
        for row in rows
    }


def read_mtl_colors(path):
    colors = {}
    current = None
    if not path:
        return colors
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("newmtl "):
            current = line[7:].strip()
            colors[current] = [160, 160, 160, 255]
        elif current and line.startswith("Kd "):
            rgb = [max(0, min(255, round(float(x) * 255))) for x in line.split()[1:4]]
            colors[current] = rgb + [255]
    return colors


def parse_obj(path):
    positions, normals = [], []
    objects = {}
    current_object = None
    current_material = ""
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("o "):
            current_object = line[2:].strip()
            objects.setdefault(current_object, [])
        elif line.startswith("v "):
            positions.append([float(x) for x in line.split()[1:4]])
        elif line.startswith("vn "):
            normals.append([float(x) for x in line.split()[1:4]])
        elif line.startswith("usemtl "):
            current_material = line[7:].strip()
        elif line.startswith("f "):
            if current_object is None:
                raise ValueError("OBJ face found before an object declaration")
            corners = []
            for token in line.split()[1:]:
                parts = token.split("/")
                vi = int(parts[0])
                vi = vi - 1 if vi > 0 else len(positions) + vi
                ni = None
                if len(parts) >= 3 and parts[2]:
                    ni = int(parts[2])
                    ni = ni - 1 if ni > 0 else len(normals) + ni
                corners.append((vi, ni, current_material))
            for i in range(1, len(corners) - 1):
                objects[current_object].append((corners[0], corners[i], corners[i + 1]))
    return np.asarray(positions, dtype=np.float64), np.asarray(normals, dtype=np.float64), objects


def convert(obj_path, pivot_path, output_path, mtl_path=None, scale=0.001):
    pivots = read_pivots(pivot_path)
    positions, normals, objects = parse_obj(obj_path)
    colors = read_mtl_colors(mtl_path)

    if set(objects) != set(pivots):
        missing = sorted(set(objects) - set(pivots))
        unused = sorted(set(pivots) - set(objects))
        raise ValueError(f"OBJ/pivot object mismatch; no pivots={missing}; no OBJ objects={unused}")

    scene = trimesh.Scene(base_frame="vehicle")
    face_count = 0
    for name, triangles in objects.items():
        if not triangles:
            continue
        pivot = pivots[name]
        key_to_new = {}
        vertices, vertex_normals, faces, face_colors = [], [], [], []
        for triangle in triangles:
            face = []
            material_name = triangle[0][2]
            for vi, ni, _ in triangle:
                key = (vi, ni)
                if key not in key_to_new:
                    key_to_new[key] = len(vertices)
                    vertices.append(AXIS_MAP @ (positions[vi] - pivot) * scale)
                    if ni is not None and 0 <= ni < len(normals):
                        normal = AXIS_MAP @ normals[ni]
                        length = np.linalg.norm(normal)
                        vertex_normals.append(normal / length if length else normal)
                    else:
                        vertex_normals.append([0.0, 1.0, 0.0])
                face.append(key_to_new[key])
            faces.append(face)
            face_colors.append(colors.get(material_name, [160, 160, 160, 255]))

        mesh = trimesh.Trimesh(vertices=np.asarray(vertices),
                               faces=np.asarray(faces), process=False)
        mesh.vertex_normals = np.asarray(vertex_normals, dtype=np.float64)
        mesh.visual.face_colors = np.asarray(face_colors, dtype=np.uint8)
        target_pivot = AXIS_MAP @ pivot * scale
        transform = np.eye(4)
        transform[:3, 3] = target_pivot
        scene.add_geometry(mesh, node_name=name, geom_name=name,
                           transform=transform,
                           metadata={"source_object": name,
                                     "pivot_source_mm": pivot.tolist()})
        face_count += len(faces)

    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(trimesh.exchange.gltf.export_glb(scene))

    check = trimesh.load(output_path, force="scene")
    if len(check.geometry) != len([x for x in objects.values() if x]):
        raise RuntimeError("glTF round-trip changed the geometry count")
    if len(check.graph.nodes_geometry) != len(check.geometry):
        raise RuntimeError("glTF round-trip changed the node count")
    for wheel in ("t01", "t02", "t03", "t04"):
        if wheel not in check.graph.nodes_geometry:
            raise RuntimeError(f"glTF round-trip lost wheel pivot node {wheel}")
    expected = AXIS_MAP @ pivots["t01"] * scale
    actual, _ = check.graph.get("t01")
    if not np.allclose(actual[:3, 3], expected, atol=1e-5):
        raise RuntimeError("glTF round-trip changed the t01 pivot transform")

    print(f"Objects: {len(check.geometry)}")
    print(f"Triangles: {face_count}")
    print(f"Bounds (m): {check.bounds.tolist()}")
    print(f"Extents (m): {check.extents.tolist()}")
    print(f"Output: {output_path} ({output_path.stat().st_size} bytes)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--obj", required=True)
    parser.add_argument("--pivot-manifest", required=True)
    parser.add_argument("--mtl")
    parser.add_argument("--output", required=True)
    parser.add_argument("--scale", type=float, default=0.001,
                        help="source millimetres to target metres (default: 0.001)")
    args = parser.parse_args()
    convert(args.obj, args.pivot_manifest, args.output, args.mtl, args.scale)


if __name__ == "__main__":
    main()
