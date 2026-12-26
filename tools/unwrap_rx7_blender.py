#!/usr/bin/env python3
"""Create a first packed UV atlas for the pivot-preserving RX-7 GLB.

Run with Blender 4.2+ in background mode:
  blender --background --python unwrap_rx7_blender.py -- \
    --input RX7_pivoted.glb --output RX7_uv.glb --report RX7_uv_report.json

The operation changes UV data only. It does not apply transforms, join meshes,
rename objects, or move wheel/object origins. This is a technical first-pass
atlas, not a final hand-authored unwrap for hero close-ups.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy


def args_after_separator():
    argv = sys.argv
    return argv[argv.index("--") + 1:] if "--" in argv else []


def snapshot(objects):
    result = {}
    for obj in objects:
        if obj.type != "MESH":
            continue
        result[obj.name] = {
            "matrix_world": [list(row) for row in obj.matrix_world],
            "vertices": len(obj.data.vertices),
            "polygons": len(obj.data.polygons),
        }
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--angle-degrees", type=float, default=66.0)
    parser.add_argument("--island-margin", type=float, default=0.006)
    opts = parser.parse_args(args_after_separator())

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(Path(opts.input).resolve()))
    mesh_objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not mesh_objects:
        raise RuntimeError("Input GLB contains no mesh objects")

    before = snapshot(mesh_objects)
    missing = [o.name for o in mesh_objects if len(o.data.uv_layers) == 0]
    if missing:
        for obj in mesh_objects:
            if obj.type == "MESH" and len(obj.data.uv_layers) == 0:
                obj.data.uv_layers.new(name="UVMap")
        bpy.ops.object.select_all(action="DESELECT")
        for obj in mesh_objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = mesh_objects[0]
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(
            angle_limit=math.radians(opts.angle_degrees),
            island_margin=opts.island_margin,
            area_weight=0.0,
            correct_aspect=True,
            scale_to_bounds=False,
        )
        bpy.ops.object.mode_set(mode="OBJECT")

    after = snapshot(mesh_objects)
    if before.keys() != after.keys():
        raise RuntimeError("Mesh object names changed during UV unwrap")
    for name in before:
        a, b = before[name], after[name]
        if a["vertices"] != b["vertices"] or a["polygons"] != b["polygons"]:
            raise RuntimeError(f"Geometry topology changed for {name}")
        if any(abs(a["matrix_world"][row][col] - b["matrix_world"][row][col]) > 1e-7\n               for row in range(4) for col in range(4)):
            raise RuntimeError(f"Object transform changed for {name}")
        if len(bpy.data.objects[name].data.uv_layers) == 0:
            raise RuntimeError(f"UV layer missing for {name}")

    wheels = ["t01", "t02", "t03", "t04"]
    absent_wheels = [name for name in wheels if name not in bpy.data.objects]
    if absent_wheels:
        raise RuntimeError(f"Wheel pivot nodes missing: {absent_wheels}")

    output = Path(opts.output).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=str(output),
        export_format="GLB",
        export_apply=False,
        export_yup=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
    )

    report = {
        "blender_version": bpy.app.version_string,
        "input": str(Path(opts.input).resolve()),
        "output": str(output),
        "mesh_objects": len(mesh_objects),
        "total_vertices": sum(len(o.data.vertices) for o in mesh_objects),
        "total_polygons": sum(len(o.data.polygons) for o in mesh_objects),
        "objects_with_uv": sum(1 for o in mesh_objects if len(o.data.uv_layers) > 0),
        "wheel_nodes": {name: [round(float(v), 7) for v in bpy.data.objects[name].matrix_world.translation]
                        for name in wheels},
        "atlas_settings": {
            "method": "Blender Smart UV Project",
            "angle_degrees": opts.angle_degrees,
            "island_margin": opts.island_margin,
            "global_multi_object_edit": True,
        },
        "geometry_and_transforms_unchanged": True,
        "limitations": [
            "Automatic first-pass atlas; inspect seams and texel density before final textures.",
            "Separate objects share the packed atlas; material-to-texture painting remains a separate task.",
        ],
    }
    Path(opts.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
