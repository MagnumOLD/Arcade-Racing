#!/usr/bin/env python3
"""Make the canyon road's static collision triangles face upward for Godot physics."""
from __future__ import annotations
import re
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: fix_canyon_road_collision_winding.py CTTOUGED_candidate.tscn")
    scene_path = Path(sys.argv[1])
    text = scene_path.read_text(encoding="utf-8")
    collision_node = re.search(
        r'\[node name="CollisionShape" type="CollisionShape3D" parent="CTTOUGED_Road/base00/start01/RoadSurface_StaticBody"[^\]]*\]\s*\nshape\s*=\s*SubResource\("([^"]+)"\)',
        text,
    )
    if not collision_node:
        raise SystemExit("RoadSurface collision shape node was not found")
    shape_resource_id = collision_node.group(1)
    shape_header = f'[sub_resource type="ConcavePolygonShape3D" id="{shape_resource_id}"]'
    header_start = text.find(shape_header)
    if header_start < 0:
        raise SystemExit(f"Road collision resource {shape_resource_id} was not found")
    header_end = text.find("\n", header_start) + 1
    if header_end <= 0:
        raise SystemExit(f"Road collision resource {shape_resource_id} has an invalid header")
    if not re.match(r"\s*backface_collision\s*=", text[header_end:]):
        text = text[:header_end] + "backface_collision = true\n" + text[header_end:]

    shape_id = re.escape(shape_resource_id)
    resource_pattern = re.compile(
        rf'(\\[sub_resource type="ConcavePolygonShape3D" id="{shape_id}"\\]\\s*\\n'
        rf'(?:backface_collision\\s*=\\s*(?:true|false)\\s*\\n)?'
        rf'data\\s*=\\s*PackedVector3Array\\()(.*?)(\\)\\s*\\n)',
        re.S,
    )
    resource_match = resource_pattern.search(text)
    if not resource_match:
        raise SystemExit(f"Road collision resource {collision_node.group(1)} has no PackedVector3Array data")
    values = [float(value) for value in re.findall(
        r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", resource_match.group(2)
    )]
    if not values or len(values) % 9:
        raise SystemExit(f"Road collision data has invalid vertex count: {len(values) // 3}")
    triangles = [values[index:index + 9] for index in range(0, len(values), 9)]

    def normal_y(t: list[float]) -> float:
        ax, ay, az, bx, by, bz, cx, cy, cz = t
        return (bz - az) * (cx - ax) - (bx - ax) * (cz - az)

    average_before = sum(normal_y(t) for t in triangles) / len(triangles)
    if abs(average_before) < 1e-8:
        raise SystemExit("Road collision triangle winding is degenerate; refusing to guess")
    if average_before < 0.0:
        for triangle in triangles:
            triangle[3:6], triangle[6:9] = triangle[6:9], triangle[3:6]
    average_after = sum(normal_y(t) for t in triangles) / len(triangles)
    if average_after <= 0.0:
        raise SystemExit("Road collision winding correction did not produce upward-facing triangles")
    corrected = ", ".join(format(value, ".9g") for triangle in triangles for value in triangle)
    replacement = resource_match.group(1) + corrected + resource_match.group(3)
    text = text[:resource_match.start()] + replacement + text[resource_match.end():]
    scene_path.write_text(text, encoding="utf-8")
    print(f"ROAD_COLLISION_WINDING_FIXED triangles={len(triangles)} average_normal_y_before={average_before:.6f} average_normal_y_after={average_after:.6f} backface_collision=true")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
