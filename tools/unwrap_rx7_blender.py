#!/usr/bin/env python3
"""Build one global UV atlas for the pivot-preserving RX-7 GLB.

The temporary joined mesh is used only for UV packing. UVs are copied back to
the original 164 objects by stable source-face/source-loop attributes, so the
original mesh topology, names, world transforms and wheel pivots stay intact.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix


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
            "edges": len(obj.data.edges),
            "polygons": len(obj.data.polygons),
            "loops": len(obj.data.loops),
        }
    return result


def make_global_atlas(objects, angle_degrees, island_margin):
    duplicates = []
    source_vertex_count = 0
    welded_vertex_count = 0
    for object_index, source in enumerate(objects):
        duplicate = source.copy()
        duplicate.data = source.data.copy()
        duplicate.name = f"__UVTMP_{object_index:03d}_{source.name}"
        duplicate.data.name = duplicate.name + "_Mesh"
        bpy.context.scene.collection.objects.link(duplicate)

        # The OBJ-derived RX-7 GLB has face-split vertices (three unique
        # vertices per triangle). Weld coincident vertices within each source
        # object on this temporary copy so Smart UV Project sees connected
        # surfaces instead of tens of thousands of isolated triangles.
        duplicate.data.transform(source.matrix_world)
        duplicate.matrix_world = Matrix.Identity(4)
        source_vertex_count += len(duplicate.data.vertices)
        bpy.ops.object.select_all(action="DESELECT")
        duplicate.select_set(True)
        bpy.context.view_layer.objects.active = duplicate
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.merge_by_distance(distance=1e-6)
        bpy.ops.object.mode_set(mode="OBJECT")
        if len(duplicate.data.loops) != len(source.data.loops):
            raise RuntimeError(
                f"Welding changed loop topology for {source.name}: "
                f"{len(source.data.loops)} -> {len(duplicate.data.loops)}"
            )
        welded_vertex_count += len(duplicate.data.vertices)

        obj_attr = duplicate.data.attributes.new("uv_source_object", "INT", "FACE")
        face_attr = duplicate.data.attributes.new("uv_source_face", "INT", "FACE")
        loop_attr = duplicate.data.attributes.new("uv_source_loop", "INT", "CORNER")
        for polygon in duplicate.data.polygons:
            obj_attr.data[polygon.index].value = object_index
            face_attr.data[polygon.index].value = polygon.index
        for loop in duplicate.data.loops:
            loop_attr.data[loop.index].value = loop.index
        duplicates.append(duplicate)

    bpy.ops.object.select_all(action="DESELECT")
    for duplicate in duplicates:
        duplicate.select_set(True)
    bpy.context.view_layer.objects.active = duplicates[0]
    bpy.ops.object.join()
    combined = bpy.context.view_layer.objects.active
    combined.name = "__RX7_GLOBAL_UV_ATLAS__"
    mesh = combined.data

    # A single active mesh makes Smart UV Project pack islands from every
    # source object into one shared 0..1 atlas instead of overlapping 164
    # separately packed per-object layouts.
    while len(mesh.uv_layers):
        mesh.uv_layers.remove(mesh.uv_layers[0])
    mesh.uv_layers.new(name="GlobalAtlas")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(
        angle_limit=math.radians(angle_degrees),
        island_margin=island_margin,
        area_weight=0.0,
        correct_aspect=True,
        scale_to_bounds=True,
    )
    # Smart UV Project creates the islands; an explicit pack with scaling
    # ensures the shared atlas uses its available 0..1 space rather than
    # preserving the source model's metre-scale UV area.
    bpy.ops.uv.pack_islands(
        rotate=True,
        margin=island_margin,
        scale=True,
    )
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()

    required = ("uv_source_object", "uv_source_face", "uv_source_loop")
    missing = [name for name in required if mesh.attributes.get(name) is None]
    if missing:
        raise RuntimeError(f"Joined atlas lost source mapping attributes: {missing}")
    uv_layer = mesh.uv_layers.active
    if uv_layer is None:
        raise RuntimeError("Global atlas UV layer was not created")

    # Map each original mesh loop index to its new global atlas coordinate.
    mapped = [dict() for _ in objects]
    object_attr = mesh.attributes["uv_source_object"]
    loop_attr = mesh.attributes["uv_source_loop"]
    for polygon in mesh.polygons:
        obj_index = object_attr.data[polygon.index].value
        for combined_loop_index in polygon.loop_indices:
            source_loop = loop_attr.data[combined_loop_index].value
            mapped[obj_index][source_loop] = tuple(
                float(v) for v in uv_layer.data[combined_loop_index].uv
            )

    for object_index, source in enumerate(objects):
        coordinates = mapped[object_index]
        if len(coordinates) != len(source.data.loops):
            raise RuntimeError(
                f"UV loop mapping incomplete for {source.name}: "
                f"{len(coordinates)}/{len(source.data.loops)}"
            )
        target = source.data.uv_layers.new(name="UVMap")
        for loop in source.data.loops:
            target.data[loop.index].uv = coordinates[loop.index]

    # Remove only the temporary joined duplicate; original source objects and
    # their object-space origins remain in the scene.
    temp_mesh = combined.data
    bpy.data.objects.remove(combined, do_unlink=True)
    if temp_mesh.users == 0:
        bpy.data.meshes.remove(temp_mesh)
    return mapped, source_vertex_count, welded_vertex_count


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
    _, source_vertex_count, welded_vertex_count = make_global_atlas(
        mesh_objects, opts.angle_degrees, opts.island_margin
    )
    after = snapshot(mesh_objects)
    if before.keys() != after.keys():
        raise RuntimeError("Mesh object names changed during UV unwrap")
    for name in before:
        a, b = before[name], after[name]
        for key in ("vertices", "edges", "polygons", "loops"):
            if a[key] != b[key]:
                raise RuntimeError(f"Mesh topology changed for {name}: {key}")
        if any(abs(a["matrix_world"][row][col] - b["matrix_world"][row][col]) > 1e-7
               for row in range(4) for col in range(4)):
            raise RuntimeError(f"Object transform changed for {name}")
        if len(bpy.data.objects[name].data.uv_layers) == 0:
            raise RuntimeError(f"UV layer missing for {name}")

    wheels = ["t01", "t02", "t03", "t04"]
    absent_wheels = [name for name in wheels if name not in bpy.data.objects]
    if absent_wheels:
        raise RuntimeError(f"Wheel pivot nodes missing: {absent_wheels}")

    uv_values = [
        tuple(float(v) for v in loop.uv)
        for obj in mesh_objects for loop in obj.data.uv_layers.active.data
    ]
    uv_min = [min(v[i] for v in uv_values) for i in range(2)]
    uv_max = [max(v[i] for v in uv_values) for i in range(2)]
    object_uv_bounds = {}
    for obj in mesh_objects:
        values = [tuple(float(v) for v in loop.uv) for loop in obj.data.uv_layers.active.data]
        object_uv_bounds[obj.name] = {
            "min": [min(v[i] for v in values) for i in range(2)],
            "max": [max(v[i] for v in values) for i in range(2)],
        }

    uv_triangle_areas = []
    for obj in mesh_objects:
        layer = obj.data.uv_layers.active
        for polygon in obj.data.polygons:
            loop_indices = list(polygon.loop_indices)
            if len(loop_indices) < 3:
                continue
            uv0 = layer.data[loop_indices[0]].uv
            for i in range(1, len(loop_indices) - 1):
                uv1 = layer.data[loop_indices[i]].uv
                uv2 = layer.data[loop_indices[i + 1]].uv
                area = abs((uv1.x - uv0.x) * (uv2.y - uv0.y) -
                           (uv1.y - uv0.y) * (uv2.x - uv0.x)) * 0.5
                uv_triangle_areas.append(float(area))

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
        "total_uv_loops": len(uv_values),
        "temporary_vertices_before_weld": source_vertex_count,
        "temporary_vertices_after_weld": welded_vertex_count,
        "temporary_vertices_welded": source_vertex_count - welded_vertex_count,
        "uv_triangle_count": len(uv_triangle_areas),
        "uv_triangle_area_sum": sum(uv_triangle_areas),
        "uv_degenerate_triangle_count": sum(1 for area in uv_triangle_areas if area < 1e-12),
        "uv_bounds": {"min": uv_min, "max": uv_max},
        "per_object_uv_bounds": object_uv_bounds,
        "wheel_nodes": {name: [round(float(v), 7) for v in bpy.data.objects[name].matrix_world.translation]
                        for name in wheels},
        "atlas_settings": {
            "method": "Blender Smart UV Project on one temporary joined mesh",
            "angle_degrees": opts.angle_degrees,
            "island_margin": opts.island_margin,
            "single_global_atlas": True,
        },
        "geometry_and_transforms_unchanged": True,
        "limitations": [
            "Automatic first-pass atlas; inspect seams and texel density before final textures.",
            "UV islands are global across the vehicle; material-to-texture painting remains a separate task.",
        ],
    }
    Path(opts.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
