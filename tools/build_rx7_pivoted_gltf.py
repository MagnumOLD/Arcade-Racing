#!/usr/bin/env python3
"""Convert the RX-7 OBJ into a pivot-preserving GLB with restored MTL PBR colors.

OBJ object transforms are represented by the original pivot manifest. Legacy
MTL diffuse colors and opacity are restored into glTF material factors; the
source MTL contains no image maps, so this is a material-color restoration,
not a texture-map restoration.
"""
import argparse
import csv
import json
import math
import struct
from pathlib import Path

import numpy as np
import trimesh
from trimesh.visual.material import PBRMaterial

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


def read_mtl_materials(path):
    """Parse MTL Kd/Ks/Ns and invert legacy 3DS transparency stored in d."""
    materials = {}
    current = None
    if not path:
        return materials
    for raw_line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        parts = raw_line.split()
        if not parts:
            continue
        key = parts[0]
        if key == "newmtl":
            current = " ".join(parts[1:]).strip()
            materials[current] = {
                "diffuse": [0.627, 0.627, 0.627],
                "specular": [0.1, 0.1, 0.1],
                "shininess": 20.0,
                "opacity": 1.0,
            }
        elif current and key == "Kd" and len(parts) >= 4:
            materials[current]["diffuse"] = [max(0.0, min(1.0, float(x))) for x in parts[1:4]]
        elif current and key == "Ks" and len(parts) >= 4:
            materials[current]["specular"] = [max(0.0, min(1.0, float(x))) for x in parts[1:4]]
        elif current and key == "Ns" and len(parts) >= 2:
            materials[current]["shininess"] = max(0.0, float(parts[1]))
        elif current and key == "d" and len(parts) >= 2:
            legacy_transparency = max(0.0, min(1.0, float(parts[1])))
            materials[current]["opacity"] = 1.0 - legacy_transparency
        elif current and key == "Tr" and len(parts) >= 2:
            materials[current]["opacity"] = 1.0 - max(0.0, min(1.0, float(parts[1])))
    return materials


def pbr_appearance(name, source):
    """Translate legacy material names and Ns into sensible automotive PBR."""
    key = name.casefold()
    shininess = float(source.get("shininess", 20.0))
    roughness = max(0.08, min(0.92, math.sqrt(2.0 / (shininess + 2.0))))
    metallic = 0.12

    if key == "body-color":
        metallic, roughness = 0.32, 0.24
    elif key in {"metal", "plt1"}:
        metallic, roughness = 0.82, 0.27
    elif key == "plt2":
        metallic, roughness = 0.42, 0.32
    elif "glass" in key:
        metallic, roughness = 0.0, 0.12
    elif "plastic" in key:
        metallic, roughness = 0.0, 0.62
    elif "wireframe" in key:
        metallic, roughness = 0.18, 0.56
    elif "control" in key or "interior" in key:
        metallic, roughness = 0.0, 0.72

    opacity = float(source.get("opacity", 1.0))
    return {
        "metallic": metallic,
        "roughness": roughness,
        "opacity": opacity,
        "alpha_mode": "BLEND" if opacity < 0.999 else "OPAQUE",
        "double_sided": opacity < 0.999,
    }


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


def read_glb_json(path):
    data = Path(path).read_bytes()
    offset = 12
    while offset < len(data):
        size, chunk_type = struct.unpack_from("<I4s", data, offset)
        offset += 8
        chunk = data[offset:offset + size]
        offset += size
        if chunk_type == b"JSON":
            return json.loads(chunk.decode("utf-8").rstrip())
    raise RuntimeError("GLB JSON chunk missing")


def convert(obj_path, pivot_path, output_path, mtl_path=None, scale=0.001):
    pivots = read_pivots(pivot_path)
    positions, normals, objects = parse_obj(obj_path)
    materials = read_mtl_materials(mtl_path)
    if not materials:
        raise ValueError("RX-7 MTL contains no material definitions")

    if set(objects) != set(pivots):
        missing = sorted(set(objects) - set(pivots))
        unused = sorted(set(pivots) - set(objects))
        raise ValueError(f"OBJ/pivot object mismatch; no pivots={missing}; no OBJ objects={unused}")

    scene = trimesh.Scene(base_frame="vehicle")
    face_count = 0
    material_usage = {}
    material_cache = {}
    for name, triangles in objects.items():
        if not triangles:
            continue
        pivot = pivots[name]
        key_to_new = {}
        vertices, vertex_normals, faces = [], [], []
        object_materials = {triangle[0][2] for triangle in triangles}
        if len(object_materials) != 1:
            raise ValueError(f"RX-7 object {name} has multiple MTL materials: {sorted(object_materials)}")
        material_name = next(iter(object_materials))
        source_material = materials.get(material_name)
        if source_material is None:
            raise ValueError(f"RX-7 object {name} references missing MTL material {material_name!r}")

        for triangle in triangles:
            face = []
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

        mesh = trimesh.Trimesh(
            vertices=np.asarray(vertices),
            faces=np.asarray(faces),
            process=False,
        )
        mesh.vertex_normals = np.asarray(vertex_normals, dtype=np.float64)

        if material_name not in material_cache:
            appearance = pbr_appearance(material_name, source_material)
            diffuse = source_material["diffuse"]
            opacity = appearance["opacity"]
            base_color = [
                round(diffuse[0] * 255),
                round(diffuse[1] * 255),
                round(diffuse[2] * 255),
                round(opacity * 255),
            ]
            material_cache[material_name] = PBRMaterial(
                name=material_name,
                baseColorFactor=base_color,
                metallicFactor=appearance["metallic"],
                roughnessFactor=appearance["roughness"],
                alphaMode=appearance["alpha_mode"],
                doubleSided=appearance["double_sided"],
            )
        mesh.visual.material = material_cache[material_name]
        material_usage[material_name] = material_usage.get(material_name, 0) + 1

        target_pivot = AXIS_MAP @ pivot * scale
        transform = np.eye(4)
        transform[:3, 3] = target_pivot
        scene.add_geometry(
            mesh,
            node_name=name,
            geom_name=name,
            transform=transform,
            metadata={"source_object": name, "source_mtl_material": material_name, "pivot_source_mm": pivot.tolist()},
        )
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

    document = read_glb_json(output_path)
    exported_materials = {item.get("name"): item for item in document.get("materials", [])}
    body = exported_materials.get("body-color")
    if body is None:
        raise RuntimeError("RX-7 body-color material missing from exported GLB")
    body_color = body.get("pbrMetallicRoughness", {}).get("baseColorFactor", [])
    if len(body_color) != 4 or body_color[0] < 0.85 or body_color[1] > 0.05 or body_color[2] > 0.05:
        raise RuntimeError(f"RX-7 body paint color was not restored as red: {body_color}")
    for glass_name in ("glass1", "glass2"):
        glass = exported_materials.get(glass_name)
        if glass is None or glass.get("alphaMode") != "BLEND":
            raise RuntimeError(f"RX-7 transparent material not restored: {glass_name}")
    black_glass = exported_materials.get("Black_glass")
    if black_glass is None or black_glass.get("alphaMode", "OPAQUE") != "OPAQUE":
        raise RuntimeError("RX-7 Black_glass material should remain opaque according to the source MTL")
    metal = exported_materials.get("metal")
    if metal is None or metal.get("pbrMetallicRoughness", {}).get("metallicFactor", 0.0) < 0.7:
        raise RuntimeError("RX-7 metallic material properties were not restored")

    print(f"Objects: {len(check.geometry)}")
    print(f"Triangles: {face_count}")
    print(f"Materials: {len(exported_materials)} ({len(material_usage)} MTL names used)")
    print(f"Material usage: {json.dumps(material_usage, sort_keys=True)}")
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
