#!/usr/bin/env python3
"""Import CHALLENGERN.max with MaxDrop and export a diagnostic GLB + report.

Run in Blender 4.2+ with MaxDrop 1.3.0 installed:
  blender --background --python import_challenger_maxdrop.py -- \
    --input CHALLENGERN.max --output CHALLENGERN_maxdrop.glb \
    --report CHALLENGERN_maxdrop_report.json

The script does not repair missing meshes, assign guessed textures, or modify
the source MAX file. Review the report before treating the GLB as final.
"""
import argparse
import json
import os
import sys
from pathlib import Path

import bpy


def args_after_separator():
    argv = sys.argv
    return argv[argv.index("--") + 1:] if "--" in argv else []


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--report", required=True)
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
        units="AUTO",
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

    mesh_objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    material_names = sorted({m.name for o in mesh_objects for m in o.data.materials if m})
    expected_wheels = ["TireFR", "TireFL", "TireRR", "TireRL"]
    all_names = set(bpy.data.objects.keys())
    wheel_presence = {name: name in all_names for name in expected_wheels}

    report_text = bpy.data.texts.get("MaxDrop Report")
    report_body = report_text.as_string() if report_text else "MaxDrop Report text block not found"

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
        "material_count": len(material_names),
        "materials": material_names,
        "expected_wheel_nodes": wheel_presence,
        "maxdrop_report": report_body,
        "warning": "Diagnostic export only. Confirm all four wheels, transforms, UVs and material maps before acceptance.",
    }
    Path(opts.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
