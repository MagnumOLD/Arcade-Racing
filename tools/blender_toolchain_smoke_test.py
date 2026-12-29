import json
import math
import sys
from pathlib import Path
import bpy
# Toolchain validation fixture; not a production asset.

maxdrop_parent = Path(sys.argv[sys.argv.index("--") + 1])
sys.path.insert(0, str(maxdrop_parent))

# Exercise Blender Smart UV Project.
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_cube_add(size=2.0)
cube = bpy.context.object
cube.data.uv_layers.new(name="UVMap")
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.006, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
bpy.ops.object.mode_set(mode="OBJECT")
uv_layer = cube.data.uv_layers.active
if uv_layer is None or len(uv_layer.data) != len(cube.data.loops):
    raise RuntimeError("Smart UV Project did not create a complete UV layer")
uvs = [tuple(loop.uv) for loop in uv_layer.data]
if not uvs or any(not math.isfinite(c) for uv in uvs for c in uv):
    raise RuntimeError("Smart UV Project produced invalid UV coordinates")

# Exercise Blender's glTF export/import round-trip.
glb_path = "/tmp/blender-toolchain-check.glb"
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", export_apply=False, export_yup=True, export_materials="EXPORT", export_normals=True, export_texcoords=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb_path)
if not any(obj.type == "MESH" for obj in bpy.context.scene.objects):
    raise RuntimeError("glTF round-trip did not restore mesh geometry")

# Build a disposable pivoted vehicle GLB to test the actual RX-7 unwrap script.
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_cube_add(size=2.0, location=(0.0, 0.7, 0.0))
body = bpy.context.object
body.name = "Body"
wheel_positions = {
    "t01": (-0.75, 0.3, -1.2),
    "t02": (0.75, 0.3, -1.2),
    "t03": (-0.75, 0.3, 1.2),
    "t04": (0.75, 0.3, 1.2),
}
for name, location in wheel_positions.items():
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.3, depth=0.2, location=location)
    bpy.context.object.name = name
synthetic_glb = "/tmp/rx7-uv-smoke-input.glb"
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=synthetic_glb, export_format="GLB", export_apply=False, export_yup=True, export_materials="EXPORT", export_normals=True, export_texcoords=True)

# Register MaxDrop and verify the operator surface.
import maxdrop
maxdrop.register()
if not hasattr(bpy.ops.import_scene, "maxdrop"):
    raise RuntimeError("MaxDrop did not register import_scene.maxdrop")
properties = {p.identifier for p in bpy.ops.import_scene.maxdrop.get_rna_type().properties}
required = {"filepath", "units", "scale_objects", "use_image_search", "object_filter", "modifiers", "axis_forward", "axis_up", "text_encoding"}
missing = sorted(required - properties)
if missing:
    raise RuntimeError(f"MaxDrop operator is missing expected properties: {missing}")
print("BLENDER_TOOLCHAIN_RESULT=" + json.dumps({
    "blender_version": bpy.app.version_string,
    "smart_uv": "PASS",
    "uv_loop_count": len(uvs),
    "gltf_round_trip": "PASS",
    "synthetic_rx7_glb": synthetic_glb,
    "maxdrop_version": "1.3.0",
    "maxdrop_operator": "PASS",
    "maxdrop_properties": sorted(required)
}, sort_keys=True))
