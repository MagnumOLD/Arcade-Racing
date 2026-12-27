#!/usr/bin/env python3
"""Import CHALLENGERN.max with MaxDrop and export a measured diagnostic GLB.

The source scene's automatic unit detection resolves to inches, but the paired
3DS export is approximately 5.025 m long. This pipeline explicitly imports the
MAX scene in meters and records world-space dimensions so scale is verified,
not assumed.
"""
import argparse
import json
import os
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils import Vector


def args_after_separator():
    argv = sys.argv
    return argv[argv.index("--") + 1:] if "--" in argv else []


def bounds_for_object(obj):
    points = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    minimum = [min(float(p[i]) for p in points) for i in range(3)]
    maximum = [max(float(p[i]) for p in points) for i in range(3)]
    return {
        "min": minimum,
        "max": maximum,
        "dimensions": [maximum[i] - minimum[i] for i in range(3)],
    }


def world_bounds(objects):
    points = []
    for obj in objects:
        if obj.type != "MESH":
            continue
        points.extend(obj.matrix_world @ Vector(corner) for corner in obj.bound_box)
    if not points:
        raise RuntimeError("No mesh bounds available")
    minimum = [min(float(p[i]) for p in points) for i in range(3)]
    maximum = [max(float(p[i]) for p in points) for i in range(3)]
    return {
        "min": minimum,
        "max": maximum,
        "dimensions": [maximum[i] - minimum[i] for i in range(3)],
        "center": [(maximum[i] + minimum[i]) * 0.5 for i in range(3)],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--units", default="METERS",
                        choices=("AUTO", "MILLIMETERS", "CENTIMETERS", "METERS", "INCHES", "FEET"))
    opts = parser.parse_args(args_after_separator())

    maxdrop_parent = os.environ.get("MAXDROP_PARENT")
    if maxdrop_parent:
        sys.path.insert(0, maxdrop_parent)
    try:
        import maxdrop
        maxdrop.register()
    except Exception as exc:
        raise RuntimeError(f"Unable to register MaxDrop 1.3.0: {exc}") from exc

    if not hasattr(bpy.ops.import_scene, "maxdrop"):
        raise RuntimeError("MaxDrop operator is unavailable; install MaxDrop 1.3.0 in Blender")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    result = bpy.ops.import_scene.maxdrop(
        filepath=str(Path(opts.input).resolve()),
        units=opts.units,
        scale_objects=1.0,
        use_image_search=True,
        object_filter={"MATERIAL", "UV"},
        modifiers="KEEP",
        axis_forward="Y",
        axis_up="Z",
        text_encoding="AUTO",
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"MaxDrop import did not finish: {result}")

    bpy.context.view_layer.update()
    imported_mesh_objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    body = bpy.data.objects.get("Body")
    if body is None:
        raise RuntimeError("Canonical Body mesh is missing from the imported MAX scene")

    # MaxDrop 1.3.0 leaves some identity-transform roots in the MAX file's
    # source axis frame while applying the scene axis conversion to other
    # roots. The four identity roots were checked against the paired 3DS OBJ:
    # their vertices are still (length, width, height). Bring them into the
    # same local frame and root transform as Body before exporting.
    source_to_body = Matrix((
        (1.0, 0.0, 0.0, 0.0),
        (0.0, 0.0, 1.0, 0.0),
        (0.0, -1.0, 0.0, 0.0),
        (0.0, 0.0, 0.0, 1.0),
    ))
    axis_repaired_objects = []
    body_matrix = body.matrix_world.copy()
    for obj in imported_mesh_objects:
        if obj is body:
            continue
        if all(abs(obj.matrix_world[row][col] - (1.0 if row == col else 0.0)) < 1e-6
               for row in range(4) for col in range(4)):
            obj.data.transform(source_to_body)
            obj.matrix_world = body_matrix.copy()
            axis_repaired_objects.append(obj.name)

    removed_non_vehicle_objects = []
    light_fx = bpy.data.objects.get("*Light FX*")
    if light_fx is not None:
        removed_non_vehicle_objects.append({
            "name": light_fx.name,
            "reason": "MaxDrop reports an unreadable Light FX primitive; it is a zero-area marker, not vehicle geometry.",
        })
        bpy.data.objects.remove(light_fx, do_unlink=True)

    bpy.context.view_layer.update()
    mesh_objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from assign_challenger_materials import apply_challenger_materials
    texture_report = apply_challenger_materials(
        mesh_objects, Path(opts.input).resolve().parent / "maps"
    )
    material_names = sorted({m.name for o in mesh_objects for m in o.data.materials if m})
    material_slots = sum(len(o.material_slots) for o in mesh_objects)
    object_materials = {
        o.name: [slot.material.name if slot.material else None for slot in o.material_slots]
        for o in mesh_objects
    }
    expected_wheels = ["TireFR", "TireFL", "TireRR", "TireRL"]
    all_objects = set(bpy.data.objects.keys())
    wheel_presence = {name: name in all_objects for name in expected_wheels}
    wheel_transforms = {
        name: {
            "location": [round(float(v), 7) for v in bpy.data.objects[name].matrix_world.translation],
            "scale": [round(float(v), 7) for v in bpy.data.objects[name].matrix_world.to_scale()],
        }
        for name in expected_wheels if name in all_objects
    }
    bounds = world_bounds(mesh_objects)
    dimensions = bounds["dimensions"]
    if max(dimensions) < 4.0 or max(dimensions) > 6.0:
        raise RuntimeError(f"Unexpected Challenger scale for {opts.units}: dimensions={dimensions}; expected ~5m")
    if min(dimensions) < 1.5 or min(dimensions) > 2.8:
        raise RuntimeError(f"Unexpected Challenger narrow dimension for {opts.units}: dimensions={dimensions}")

    report_text = bpy.data.texts.get("MaxDrop Report")
    report_body = report_text.as_string() if report_text else "MaxDrop Report text block not found"
    images = sorted({image.name for image in bpy.data.images if image.source == "FILE"})
    material_detail = []
    for name in material_names:
        mat = bpy.data.materials.get(name)
        image_nodes = []
        if mat and mat.use_nodes and mat.node_tree:
            image_nodes = sorted({node.image.name for node in mat.node_tree.nodes
                                  if node.type == "TEX_IMAGE" and node.image})
        material_detail.append({"name": name, "image_nodes": image_nodes})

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
        "units_override": opts.units,
        "maxdrop_mesh_objects_before_cleanup": len(imported_mesh_objects),
        "mesh_objects": len(mesh_objects),
        "axis_repaired_objects": sorted(axis_repaired_objects),
        "removed_non_vehicle_objects": removed_non_vehicle_objects,
        "per_object_bounds_m": {o.name: bounds_for_object(o) for o in mesh_objects},
        "total_vertices": sum(len(o.data.vertices) for o in mesh_objects),
        "total_polygons": sum(len(o.data.polygons) for o in mesh_objects),
        "objects_with_uv": sum(1 for o in mesh_objects if len(o.data.uv_layers) > 0),
        "world_bounds_m": bounds,
        "material_count": len(material_names),
        "material_slot_count": material_slots,
        "object_materials": object_materials,
        "materials": material_detail,
        "images_loaded": images,
        "images_loaded_count": len(images),
        "texture_assignment_report": texture_report,
        "expected_wheel_nodes": wheel_presence,
        "wheel_transforms_m": wheel_transforms,
        "maxdrop_report": report_body,
        "warning": "Diagnostic import only. Material/texture completeness and visual fidelity still require inspection.",
    }
    Path(opts.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()

# Workflow rerun trigger: source texture maps are staged beside CHALLENGERN.max/maps.
