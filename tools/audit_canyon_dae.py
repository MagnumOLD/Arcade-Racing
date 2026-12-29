#!/usr/bin/env python3
"""Audit COLLADA canyon meshes, transforms, UVs, material groups and duplicate geometry."""
from pathlib import Path
import argparse
import hashlib
import json
import xml.etree.ElementTree as ET

import numpy as np

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}


def parse_matrix(node):
    matrix = np.eye(4, dtype=float)
    element = node.find("c:matrix", NS)
    if element is not None and element.text:
        values = np.fromstring(element.text, sep=" ")
        if values.size == 16:
            matrix = values.reshape((4, 4)).T
    else:
        translate = node.find("c:translate", NS)
        if translate is not None and translate.text:
            values = np.fromstring(translate.text, sep=" ")
            if values.size >= 3:
                matrix[:3, 3] = values[:3]
    return matrix


def geometry_info(geometry):
    mesh = geometry.find("c:mesh", NS)
    if mesh is None:
        return None
    arrays = {}
    position_source = None
    for source in mesh.findall("c:source", NS):
        array = source.find("c:float_array", NS)
        if array is None or not array.text:
            continue
        values = np.fromstring(array.text, sep=" ", dtype=np.float64)
        source_id = source.attrib.get("id", "")
        semantic = source_id.rsplit("-", 1)[-1]
        arrays[semantic] = values
        if "positions" in source_id.casefold():
            position_source = values

    if position_source is not None and position_source.size % 3 == 0:
        positions = position_source.reshape((-1, 3))
        bounds = {
            "min": positions.min(axis=0).tolist(),
            "max": positions.max(axis=0).tolist(),
            "center": ((positions.min(axis=0) + positions.max(axis=0)) * 0.5).tolist(),
            "dimensions": (positions.max(axis=0) - positions.min(axis=0)).tolist(),
        }
    else:
        positions = np.zeros((0, 3), dtype=np.float64)
        bounds = None

    primitives = []
    digest = hashlib.sha256()
    for key in sorted(arrays):
        digest.update(key.encode("utf-8"))
        digest.update(arrays[key].tobytes())
    total_triangles = 0
    for primitive in list(mesh):
        kind = primitive.tag.rsplit("}", 1)[-1]
        if kind not in {"triangles", "polylist", "polygons"}:
            continue
        p = primitive.find("c:p", NS)
        indices = np.fromstring(p.text, sep=" ", dtype=np.int64) if p is not None and p.text else np.array([], dtype=np.int64)
        material = primitive.attrib.get("material")
        count = int(primitive.attrib.get("count", "0"))
        inputs = [
            {
                "semantic": item.attrib.get("semantic"),
                "source": item.attrib.get("source"),
                "offset": int(item.attrib.get("offset", "0")),
                "set": item.attrib.get("set"),
            }
            for item in primitive.findall("c:input", NS)
        ]
        primitives.append({"kind": kind, "material": material, "count": count, "inputs": inputs})
        if kind == "triangles":
            total_triangles += count
        digest.update(str(material).encode("utf-8"))
        digest.update(indices.tobytes())

    return {
        "id": geometry.attrib.get("id"),
        "name": geometry.attrib.get("name"),
        "vertex_count": int(len(positions)),
        "bounds": bounds,
        "source_arrays": {key: int(len(value)) for key, value in arrays.items()},
        "primitive_count": len(primitives),
        "triangle_count": total_triangles,
        "primitives": primitives,
        "geometry_sha256": digest.hexdigest(),
    }


def walk_nodes(node, parent_matrix=None):
    if parent_matrix is None:
        parent_matrix = np.eye(4, dtype=float)
    local = parse_matrix(node)
    world = parent_matrix @ local
    for instance in node.findall("c:instance_geometry", NS):
        yield {
            "node_name": node.attrib.get("name") or node.attrib.get("id"),
            "geometry_id": instance.attrib.get("url", "").lstrip("#"),
            "world_transform": world.tolist(),
            "is_collision_named": any(word in (node.attrib.get("name", "") + " " + node.attrib.get("id", "")).casefold() for word in ("colmesh", "collision", "coll")),
        }
    for child in node.findall("c:node", NS):
        yield from walk_nodes(child, world)


def audit_file(path):
    root = ET.parse(path).getroot()
    geometries = [
        info for geometry in root.findall(".//c:library_geometries/c:geometry", NS)
        if (info := geometry_info(geometry)) is not None
    ]
    scenes = []
    for scene in root.findall(".//c:library_visual_scenes/c:visual_scene", NS):
        for node in scene.findall("c:node", NS):
            scenes.extend(walk_nodes(node))

    by_hash = {}
    for geometry in geometries:
        by_hash.setdefault(geometry["geometry_sha256"], []).append(geometry["id"])
    duplicate_groups = [ids for ids in by_hash.values() if len(ids) > 1]
    geometry_by_id = {g["id"]: g for g in geometries}
    for instance in scenes:
        geometry = geometry_by_id.get(instance["geometry_id"])
        instance["geometry_name"] = geometry["name"] if geometry else None
        instance["geometry_sha256"] = geometry["geometry_sha256"] if geometry else None
        instance["bounds"] = geometry["bounds"] if geometry else None

    return {
        "file": path.name,
        "unit_meter": (
            float(root.find(".//c:asset/c:unit", NS).attrib.get("meter", "1"))
            if root.find(".//c:asset/c:unit", NS) is not None else 1.0
        ),
        "up_axis": (
            root.find(".//c:asset/c:up_axis", NS).text
            if root.find(".//c:asset/c:up_axis", NS) is not None else None
        ),
        "geometries": geometries,
        "scene_instances": scenes,
        "duplicate_geometry_groups": duplicate_groups,
        "geometry_count": len(geometries),
        "instance_count": len(scenes),
        "collision_named_instances": [x["node_name"] for x in scenes if x["is_collision_named"]],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh-dir", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    reports = [audit_file(path) for path in sorted(args.mesh_dir.glob("*.dae"))]
    result = {
        "mesh_files": len(reports),
        "geometry_blocks": sum(r["geometry_count"] for r in reports),
        "scene_instances": sum(r["instance_count"] for r in reports),
        "duplicate_geometry_files": [r["file"] for r in reports if r["duplicate_geometry_groups"]],
        "collision_named_instances": sum(len(r["collision_named_instances"]) for r in reports),
        "files": reports,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2))
    print(json.dumps({k: v for k, v in result.items() if k != "files"}, indent=2))
    for report in reports:
        print(
            f"{report['file']}: geometries={report['geometry_count']} "
            f"instances={report['instance_count']} duplicates={len(report['duplicate_geometry_groups'])} "
            f"collision-named={len(report['collision_named_instances'])}"
        )


if __name__ == "__main__":
    main()
