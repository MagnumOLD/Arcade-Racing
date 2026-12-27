#!/usr/bin/env python3
"""Restore semantic Challenger materials from the supplied TGA texture set."""
from pathlib import Path
import math

import bpy


class TextureLoader:
    def __init__(self, texture_dir):
        self.texture_dir = Path(texture_dir)
        self.cache = {}
        self.used = set()
        self.missing = set()

    def load(self, filename, colorspace="sRGB"):
        if not filename:
            return None
        path = self.texture_dir / filename
        if not path.is_file():
            self.missing.add(filename)
            return None
        key = (filename, colorspace)
        if key in self.cache:
            self.used.add(filename)
            return self.cache[key]
        image = bpy.data.images.load(str(path.resolve()), check_existing=True)
        image.colorspace_settings.name = colorspace
        try:
            image.pack()
        except Exception:
            pass
        self.cache[key] = image
        self.used.add(filename)
        return image


def _texture_node(nodes, image, label):
    if image is None:
        return None
    node = nodes.new("ShaderNodeTexImage")
    node.name = label
    node.label = label
    node.image = image
    node.interpolation = "Linear"
    node.extension = "REPEAT"
    return node


def _make_material(loader, name, base_texture=None, mask_texture=None,
                   overlays=(), normal_texture=None, metallic_texture=None,
                   roughness_texture=None, base_color=(0.8, 0.8, 0.8, 1.0),
                   metallic=0.0, roughness=0.5, alpha=1.0, invert_mask=False,
                   use_base_alpha=False):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()

    output = nodes.new("ShaderNodeOutputMaterial")
    output.location = (800, 80)
    shader = nodes.new("ShaderNodeBsdfPrincipled")
    shader.location = (520, 80)
    shader.inputs["Base Color"].default_value = base_color
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Alpha"].default_value = alpha
    links.new(shader.outputs["BSDF"], output.inputs["Surface"])

    base_image = loader.load(base_texture, "sRGB") if base_texture else None
    base_node = _texture_node(nodes, base_image, "Base Color")
    color_output = None
    if base_node:
        base_node.location = (-700, 180)
        color_output = base_node.outputs["Color"]
        # Only connect alpha where the baked/source texture contains meaningful
        # transparency. Opaque maps must stay OPAQUE in glTF.
        if use_base_alpha:
            links.new(base_node.outputs["Alpha"], shader.inputs["Alpha"])

    # Overlay decals/badges using their own alpha channel or a separate mask.
    x = -420
    for overlay_name, overlay_mask in overlays:
        overlay_image = loader.load(overlay_name, "sRGB")
        overlay_node = _texture_node(nodes, overlay_image, overlay_name)
        if overlay_node is None:
            continue
        overlay_node.location = (x, 280)
        if overlay_mask == "__luminance__":
            bw = nodes.new("ShaderNodeRGBToBW")
            bw.location = (x + 180, -80)
            links.new(overlay_node.outputs["Color"], bw.inputs["Color"])
            factor_output = bw.outputs["Val"]
        elif overlay_mask:
            mask_image = loader.load(overlay_mask, "Non-Color")
            mask_node = _texture_node(nodes, mask_image, overlay_mask)
            if mask_node:
                mask_node.location = (x, -100)
                bw = nodes.new("ShaderNodeRGBToBW")
                bw.location = (x + 180, -80)
                links.new(mask_node.outputs["Color"], bw.inputs["Color"])
                factor_output = bw.outputs["Val"]
            else:
                factor_output = overlay_node.outputs["Alpha"]
        else:
            factor_output = overlay_node.outputs["Alpha"]
        mix = nodes.new("ShaderNodeMixRGB")
        mix.blend_type = "MIX"
        mix.location = (x + 220, 220)
        mix.inputs[1].default_value = (0.5, 0.5, 0.5, 1.0)
        if color_output:
            links.new(color_output, mix.inputs[1])
        links.new(factor_output, mix.inputs[0])
        links.new(overlay_node.outputs["Color"], mix.inputs[2])
        color_output = mix.outputs["Color"]
        x += 440

    if color_output:
        links.new(color_output, shader.inputs["Base Color"])

    if mask_texture:
        mask_image = loader.load(mask_texture, "Non-Color")
        mask_node = _texture_node(nodes, mask_image, "Opacity Mask")
        if mask_node:
            mask_node.location = (-700, -240)
            bw = nodes.new("ShaderNodeRGBToBW")
            bw.location = (-420, -220)
            links.new(mask_node.outputs["Color"], bw.inputs["Color"])
            factor_output = bw.outputs["Val"]
            if invert_mask:
                invert = nodes.new("ShaderNodeMath")
                invert.operation = "SUBTRACT"
                invert.inputs[0].default_value = 1.0
                invert.location = (-220, -220)
                links.new(factor_output, invert.inputs[1])
                factor_output = invert.outputs["Value"]
            multiply = nodes.new("ShaderNodeMath")
            multiply.operation = "MULTIPLY"
            multiply.inputs[1].default_value = alpha
            multiply.location = (40, -180)
            links.new(factor_output, multiply.inputs[0])
            links.new(multiply.outputs["Value"], shader.inputs["Alpha"])

    if metallic_texture:
        image = loader.load(metallic_texture, "Non-Color")
        node = _texture_node(nodes, image, "Metallic Map")
        if node:
            node.location = (-700, -500)
            bw = nodes.new("ShaderNodeRGBToBW")
            bw.location = (-420, -480)
            links.new(node.outputs["Color"], bw.inputs["Color"])
            links.new(bw.outputs["Val"], shader.inputs["Metallic"])

    if roughness_texture:
        image = loader.load(roughness_texture, "Non-Color")
        node = _texture_node(nodes, image, "Roughness Map")
        if node:
            node.location = (-700, -720)
            bw = nodes.new("ShaderNodeRGBToBW")
            bw.location = (-420, -700)
            links.new(node.outputs["Color"], bw.inputs["Color"])
            links.new(bw.outputs["Val"], shader.inputs["Roughness"])

    if normal_texture:
        image = loader.load(normal_texture, "Non-Color")
        node = _texture_node(nodes, image, "Normal Map")
        if node:
            node.location = (-700, -940)
            normal = nodes.new("ShaderNodeNormalMap")
            normal.location = (-180, -900)
            links.new(node.outputs["Color"], normal.inputs["Color"])
            links.new(normal.outputs["Normal"], shader.inputs["Normal"])

    material.diffuse_color = base_color
    if alpha < 1.0 or mask_texture or use_base_alpha:
        try:
            material.surface_render_method = "DITHERED"
        except Exception:
            pass
    return material


def apply_challenger_materials(mesh_objects, texture_dir):
    loader = TextureLoader(texture_dir)
    mats = {
        "BodyPaint": _make_material(
            loader, "Challenger_BodyPaint", "challenger_bodypaint.png",
            normal_texture="CHALLENGERN BADGING NORMAL.tga",
            metallic=0.12, roughness=0.34,
        ),
        "Carbon": _make_material(loader, "Challenger_Carbon", "CARBON.tga",
                                 metallic=0.18, roughness=0.48),
        "BacklightHousing": _make_material(loader, "Challenger_BacklightHousing",
                                           "CHALLENGERN BRAKELIGHT.tga",
                                           metallic=0.08, roughness=0.38),
        "BacklightGlass": _make_material(loader, "Challenger_BacklightGlass",
                                         "challenger_backlight_glass.png",
                                         metallic=0.0, roughness=0.22, use_base_alpha=True),
        "HeadlightHousing": _make_material(loader, "Challenger_HeadlightHousing",
                                           "CHALLENGERN HEADLIGHT.tga",
                                           metallic=0.22, roughness=0.32),
        "HeadlightGlass": _make_material(loader, "Challenger_HeadlightGlass",
                                         "challenger_headlight_glass.png",
                                         metallic=0.0, roughness=0.16, use_base_alpha=True),
        "Window": _make_material(loader, "Challenger_Window",
                                 "challenger_window.png",
                                 metallic=0.0, roughness=0.18, use_base_alpha=True),
        "RearGlass": _make_material(loader, "Challenger_RearGlass",
                                    "challenger_rear_glass.png",
                                    metallic=0.0, roughness=0.18, use_base_alpha=True),
        "DoorLine": _make_material(loader, "Challenger_DoorLine",
                                   "challenger_doorline.png",
                                   metallic=0.0, roughness=0.62, use_base_alpha=True),
        "Driver": _make_material(loader, "Challenger_Driver",
                                 "challenger_driver.png",
                                 metallic=0.0, roughness=0.78, use_base_alpha=True),
        "Interior": _make_material(loader, "Challenger_Interior",
                                   "CHALLENGERN INTERIOR.tga",
                                   metallic=0.0, roughness=0.82),
        "Chrome": _make_material(loader, "Challenger_Chrome",
                                 "CHALLENGERN MISC.tga",
                                 metallic_texture="CHALLENGERN MISC MIRROR.tga",
                                 metallic=0.82, roughness=0.24),
        "Tire": _make_material(loader, "Challenger_Tire", "TIRE.tga",
                               roughness_texture="TIRE MIRROR.tga",
                               metallic=0.0, roughness=0.88),
        "Rim": _make_material(loader, "Challenger_Rim", "CHALLENGERN RIM.tga",
                              metallic=0.86, roughness=0.28),
        "BrakeDisc": _make_material(loader, "Challenger_BrakeDisc", "BRAKDISC.tga",
                                    metallic=0.68, roughness=0.46, use_base_alpha=True),
        "BrakePad": _make_material(loader, "Challenger_BrakePad",
                                   "challenger_brakepad.png",
                                   base_color=(0.12, 0.12, 0.12, 1.0),
                                   metallic=0.18, roughness=0.82),
        "Bottom": _make_material(loader, "Challenger_Bottom", "BOTTOM.tga",
                                 metallic=0.08, roughness=0.78),
        "License": _make_material(loader, "Challenger_License",
                                  "challenger_license.png",
                                  base_color=(0.82, 0.82, 0.78, 1.0),
                                  metallic=0.0, roughness=0.58),
    }

    assignment = {
        "Base": "Bottom",
        "BLightLG": "BacklightGlass",
        "BLight": "BacklightHousing",
        "BLightRG": "BacklightGlass",
        "Body": "BodyPaint",
        "BumperF": "BodyPaint",
        "BumperFB": "BodyPaint",
        "BumperR": "BodyPaint",
        "BumperRB": "DoorLine",
        "DoorL": "BodyPaint",
        "DoorLine": "DoorLine",
        "DoorR": "BodyPaint",
        "Driver": "Driver",
        "Exhaust": "Chrome",
        "HiInt": "Interior",
        "HLightL": "HeadlightHousing",
        "HLightLG": "HeadlightGlass",
        "HLightR": "HeadlightHousing",
        "HLightRG": "HeadlightGlass",
        "Hood": "BodyPaint",
        "Interior": "Interior",
        "MirrorL": "Chrome",
        "MirrorR": "Chrome",
        "Roof": "BodyPaint",
        "Skirt": "BodyPaint",
        "Steering": "Interior",
        "USpoiler": "BodyPaint",
        "WindF": "Window",
        "WindFL": "Window",
        "WindFR": "Window",
        "WindR": "RearGlass",
        "WindRL": "Window",
        "WindRR": "Window",
        "RotorFR": "BrakeDisc",
        "TireFR": "WheelSplit",
        "BrakeFR": "BrakePad",
        "BrakeRR": "BrakePad",
        "TireRR": "WheelSplit",
        "RotorRR": "BrakeDisc",
        "BrakeRL": "BrakePad",
        "RotorRL": "BrakeDisc",
        "TireRL": "WheelSplit",
        "RotorFL": "BrakeDisc",
        "TireFL": "WheelSplit",
        "BrakeFL": "BrakePad",
        "Hood Carbon": "Carbon",
        "LicenseF": "License",
        "LicenseR": "License",
    }

    by_name = {obj.name: obj for obj in mesh_objects}
    unmapped = sorted(set(by_name) - set(assignment))
    wheel_face_counts = {}
    for object_name, material_key in assignment.items():
        obj = by_name.get(object_name)
        if obj is None:
            continue
        obj.data.materials.clear()
        if material_key == "WheelSplit":
            obj.data.materials.append(mats["Tire"])
            obj.data.materials.append(mats["Rim"])
            tire_faces = 0
            rim_faces = 0
            for polygon in obj.data.polygons:
                radii = []
                for vertex_index in polygon.vertices:
                    vertex = obj.data.vertices[vertex_index].co
                    radii.append(math.sqrt(vertex.x * vertex.x + vertex.z * vertex.z))
                radius = sum(radii) / max(1, len(radii))
                if radius > 0.23:
                    polygon.material_index = 0
                    tire_faces += 1
                else:
                    polygon.material_index = 1
                    rim_faces += 1
            wheel_face_counts[object_name] = {"tire_faces": tire_faces, "rim_faces": rim_faces}
        else:
            obj.data.materials.append(mats[material_key])
            for polygon in obj.data.polygons:
                polygon.material_index = 0

    # The source pack has no LICENSE.tga, LICENSE MASK.tga, or brake-pad map.
    # Procedural replacements are baked into the texture folder before this
    # material assignment step; retain the source gaps explicitly in the report.
    missing_source_textures = ["LICENSE.tga", "LICENSE MASK.tga", "BRAKEPAD.tga"]
    final_object_materials = {
        obj.name: [slot.material.name if slot.material else None for slot in obj.material_slots]
        for obj in mesh_objects
    }
    return {
        "material_names": sorted({mat.name for mat in mats.values()}),
        "object_materials": final_object_materials,
        "unmapped_objects": unmapped,
        "wheel_face_material_counts": wheel_face_counts,
        "textures_loaded": sorted(loader.used),
        "textures_loaded_count": len(loader.used),
        "missing_textures": sorted(loader.missing),
        "missing_source_textures": missing_source_textures,
        "procedural_replacements": {
            "challenger_license.png": "Neutral blank plate texture; no invented registration text.",
            "challenger_brakepad.png": "Dark friction-material texture for all four brake pads.",
        },
        "texture_directory": str(Path(texture_dir).resolve()),
        "legacy_3ds_material_definitions": 56,
        "maxdrop_semantic_materials_before_rebuild": 12,
        "notes": [
            "MAX scene imported only 12 semantic materials across 21 slots; the 56 generic 3DS material definitions are not present as 56 named MAX slots.",
            "Textures were assigned by semantic material/object names from the supplied asset pack because MaxDrop could not resolve the MAX bitmap file references.",
            "Original license-plate and brake-pad maps are absent; procedural non-branded replacements are applied to the corresponding materials.",
            "Wheel tire/rim faces are split by local radial distance (0.23 m) using the supplied tire and rim atlases.",
        ],
    }
