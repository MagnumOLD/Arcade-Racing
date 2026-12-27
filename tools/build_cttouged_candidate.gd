extends SceneTree

const INPUT_REPORT := "res://reports/canyon-route-json-audit.json"
const OUTPUT_SCENE := "res://CTTOUGED_candidate.tscn"
const ROAD_SCENE := "res://Meshes/RD_CTTOUGED_ROAD_01.dae"

var stats := {
    "placements_expected": 0,
    "placements_instantiated": 0,
    "legacy_sign_placements_replaced": 0,
    "inferred_structures_expected": 0,
    "inferred_structures_instantiated": 0,
    "original_structures_expected": 0,
    "original_structures_instantiated": 0,
    "shared_environment_expected": 0,
    "shared_environment_instantiated": 0,
    "shared_environment_excluded": 0,
    "original_environment_groups_expected": 0,
    "original_environment_groups_instantiated": 0,
    "original_environment_mesh_instances": 0,
    "original_environment_collision_bodies": 0,
    "original_environment_collision_triangles": 0,
    "original_environment_offset_godot_y_up": [0.0, 148.0, 0.0],
    "environment_group_mesh_counts": {},
    "vegetation_mesh_instances": 0,
    "procedural_ground_mesh_instances": 0,
    "procedural_ground_triangles": 0,
    "procedural_ground_collision_shapes": 0,
    "barrier_mesh_instances": 0,
    "road_marking_mesh_instances": 0,
    "route_lights_expected": 0,
    "route_lights_instantiated": 0,
    "route_markers_expected": 0,
    "route_markers_instantiated": 0,
    "visual_mesh_instances": 0,
    "collision_shapes": 0,
    "static_bodies": 0,
    "road_surface_collision_shapes": 0,
    "missing_meshes": [],
    "errors": []
}


func _initialize() -> void:
    call_deferred("_build")


func _build() -> void:
    if not FileAccess.file_exists(INPUT_REPORT):
        _fail("Missing route JSON audit: " + INPUT_REPORT)
        return

    var parsed = JSON.parse_string(FileAccess.get_file_as_string(INPUT_REPORT))
    if not parsed is Dictionary:
        _fail("Route JSON audit is not a Dictionary")
        return

    var placements: Array = parsed.get("route_placements", [])
    stats["placements_expected"] = placements.size()
    if placements.is_empty():
        _fail("No CTTOUGED placements in route JSON audit")
        return

    var root := Node3D.new()
    root.name = "CTTOUGED_Canyon"
    get_root().add_child(root)

    var road_data: Dictionary = parsed.get("inferred_road_transform_godot_y_up", {})
    var road_position_array: Array = road_data.get("position", [])
    if road_position_array.size() != 3:
        _fail("Missing inferred road translation")
        return
    var road_position := Vector3(
        float(road_position_array[0]),
        float(road_position_array[1]),
        float(road_position_array[2])
    )

    var loaded_road := _instantiate_dae(ROAD_SCENE)
    if loaded_road == null:
        _fail("Could not instantiate CTTOUGED road DAE")
        return
    var road_instance := _unpack_dae_instance(loaded_road, "CTTOUGED_Road", root)
    road_instance.position = road_position
    _process_collision_meshes(road_instance, true, 1, 1.0, root)
    _mark_road_collision_as_drivable(road_instance)

    var shared_environment: Array = parsed.get("shared_route_environment_assets", [])
    stats["shared_environment_expected"] = shared_environment.size()
    stats["shared_environment_excluded"] = 0

    var inferred_structures: Array = parsed.get("inferred_structures", [])
    stats["inferred_structures_expected"] = 0
    stats["inferred_structures_instantiated"] = 0
    stats["original_structures_expected"] = inferred_structures.size()

    var environment_audit_path := "res://reports/canyon03_recovery_report.json"
    if not FileAccess.file_exists(environment_audit_path):
        _fail("Missing original Canyon_03 environment audit report")
        return
    var environment_audit = JSON.parse_string(FileAccess.get_file_as_string(environment_audit_path))
    if not environment_audit is Dictionary or not environment_audit.get("failures", []).is_empty():
        _fail("Original Canyon_03 environment audit is invalid or contains failures")
        return
    var environment_group_audit: Dictionary = environment_audit.get("groups", {})

    var environment_root := Node3D.new()
    environment_root.name = "Original_Canyon_Environment"
    root.add_child(environment_root)

    var group_specs: Array[Dictionary] = [
        {"name": "TN", "path": "res://Canyon03/TN/PalmontCity.dae", "collision": true},
        {"name": "XTu", "path": "res://Canyon03/XTu/PalmontCity.dae", "collision": false},
        {"name": "XSs", "path": "res://Canyon03/XSs/PalmontCity.dae", "collision": false},
        {"name": "XSu", "path": "res://Canyon03/XSu/PalmontCity.dae", "collision": false},
        {"name": "XWs", "path": "res://Canyon03/XWs/PalmontCity.dae", "collision": true},
        {"name": "XWu", "path": "res://Canyon03/XWu/PalmontCity.dae", "collision": true},
        {"name": "RoadMarkings", "path": "res://Canyon03/RoadMarkings/PalmontCity.dae", "collision": false}
    ]
    stats["original_environment_groups_expected"] = group_specs.size()
    for group_spec in group_specs:
        var group_name := String(group_spec.get("name", ""))
        var group_path := String(group_spec.get("path", ""))
        var loaded_group := _instantiate_dae(group_path)
        if loaded_group == null:
            stats["missing_meshes"].append(group_path)
            continue
        var group_instance := _unpack_dae_instance(loaded_group, group_name, environment_root)
        group_instance.position = Vector3(0.0, 148.0, 0.0)
        if group_name == "XTu":
            var vegetation_material_stats := _apply_source_x_tu_material_flags(group_instance)
            for key in vegetation_material_stats:
                stats[key] = vegetation_material_stats[key]

        var group_mesh_nodes := group_instance.find_children("*", "MeshInstance3D", true, false)
        var group_mesh_count := group_mesh_nodes.size()
        stats["original_environment_mesh_instances"] += group_mesh_count
        stats["environment_group_mesh_counts"][group_name] = group_mesh_count
        var expected_group_data: Dictionary = environment_group_audit.get(group_name, {})
        var expected_group_mesh_count := int(expected_group_data.get("geometry_instances", 0))
        if expected_group_mesh_count <= 0 or group_mesh_count != expected_group_mesh_count:
            stats["errors"].append(
                group_name + " imported mesh count mismatch: expected " +
                str(expected_group_mesh_count) + ", got " + str(group_mesh_count)
            )

        if group_name == "XTu":
            stats["vegetation_mesh_instances"] = group_mesh_count
        elif group_name == "XWs" or group_name == "XWu":
            stats["barrier_mesh_instances"] += group_mesh_count
        elif group_name == "RoadMarkings":
            stats["road_marking_mesh_instances"] = group_mesh_count

        if bool(group_spec.get("collision", false)):
            var collision_triangles := _create_combined_group_collision(
                group_instance,
                "Canyon03_" + group_name + "_StaticBody",
                2,
                root
            )
            if collision_triangles <= 0:
                stats["errors"].append("Could not build static environment collision for " + group_name)
            else:
                stats["original_environment_collision_triangles"] += collision_triangles

        stats["original_environment_groups_instantiated"] += 1

    var terrain_group := environment_root.get_node_or_null("TN")
    if terrain_group == null:
        _fail("Original TN terrain/structure group was not instantiated")
        return

    # The source heightfield is for the main NFSC world and does not overlap
    # Canyon_03. Use conservative patches inferred from original XTu root elevations.
    var procedural_ground_path := "res://Canyon03/ProceduralTerrain/Canyon03_ProceduralGround.obj"
    var procedural_ground_mesh := load(procedural_ground_path) as Mesh
    if procedural_ground_mesh == null or procedural_ground_mesh.get_surface_count() == 0:
        _fail("Procedural Canyon_03 ground mesh is missing or empty: " + procedural_ground_path)
        return
    var procedural_ground := MeshInstance3D.new()
    procedural_ground.name = "Canyon03_Procedural_Ground_Patches"
    procedural_ground.mesh = procedural_ground_mesh
    procedural_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    root.add_child(procedural_ground)
    stats["procedural_ground_mesh_instances"] = 1
    var procedural_surface_arrays: Array = procedural_ground_mesh.surface_get_arrays(0)
    var procedural_indices: PackedInt32Array = procedural_surface_arrays[Mesh.ARRAY_INDEX]
    var procedural_vertices: PackedVector3Array = procedural_surface_arrays[Mesh.ARRAY_VERTEX]
    stats["procedural_ground_triangles"] = int(procedural_indices.size() / 3) if not procedural_indices.is_empty() else int(procedural_vertices.size() / 3)
    var procedural_ground_body := StaticBody3D.new()
    procedural_ground_body.name = "Canyon03_ProceduralGround_StaticBody"
    procedural_ground_body.collision_layer = 2
    procedural_ground_body.collision_mask = 0
    var procedural_ground_collision := CollisionShape3D.new()
    procedural_ground_collision.name = "CollisionShape"
    procedural_ground_collision.shape = procedural_ground_mesh.create_trimesh_shape()
    if procedural_ground_collision.shape == null:
        _fail("Could not create procedural ground collision")
        return
    procedural_ground_body.add_child(procedural_ground_collision)
    root.add_child(procedural_ground_body)
    stats["procedural_ground_collision_shapes"] = 1
    stats["collision_shapes"] += 1
    stats["static_bodies"] += 1

    var recovered_asset_names: Array[String] = [
        "lookout_01", "ramp_01", "rock_01", "rock_02", "rock_03",
        "stump_01", "stump_02", "stump_03", "stump_06", "terrain_06", "terrain_07"
    ]
    for asset_name in recovered_asset_names:
        if _find_node_name_contains(terrain_group, asset_name):
            stats["shared_environment_instantiated"] += 1
        else:
            stats["errors"].append("Original TN scene is missing asset family: " + asset_name)

    var original_structure_names: Array[String] = ["bridgea", "tunnela", "tunnelb", "waterfall"]
    for structure_name in original_structure_names:
        if _find_node_name_contains(terrain_group, structure_name):
            stats["original_structures_instantiated"] += 1
        else:
            stats["errors"].append("Original TN scene is missing structure: " + structure_name)

    if stats["shared_environment_expected"] != recovered_asset_names.size():
        stats["errors"].append("Source audit expected " + str(stats["shared_environment_expected"]) +
            " shared environment families, but " + str(recovered_asset_names.size()) + " are catalogued")
    if stats["original_structures_expected"] != original_structure_names.size():
        stats["errors"].append("Expected four marker-derived structures to be superseded by original scene geometry")

    var markers_root := Node3D.new()
    markers_root.name = "Route_Markers"
    root.add_child(markers_root)
    var route_spawn_points: Dictionary = parsed.get("route_spawn_points", {})
    for key in ["start", "finish"]:
        var marker_data: Dictionary = route_spawn_points.get(key, {})
        if marker_data.is_empty():
            continue
        var marker_position: Array = marker_data.get("godot_position", [])
        if marker_position.size() != 3:
            continue
        var route_marker := Marker3D.new()
        route_marker.name = "RaceStart" if key == "start" else "RaceFinish"
        route_marker.position = Vector3(
            float(marker_position[0]),
            float(marker_position[1]),
            float(marker_position[2])
        )
        route_marker.rotation.y = float(marker_data.get("yaw_radians", 0.0))
        markers_root.add_child(route_marker)
        stats["route_markers_instantiated"] += 1
    stats["route_markers_expected"] = 2

    var lights_root := Node3D.new()
    lights_root.name = "Original_Point_Lights"
    root.add_child(lights_root)
    var route_lights: Array = parsed.get("route_lights", [])
    stats["route_lights_expected"] = route_lights.size()
    for light_data in route_lights:
        if not light_data is Dictionary:
            continue
        var position_array: Array = light_data.get("position", [0.0, 0.0, 0.0])
        var source_position := Vector3(
            float(position_array[0]),
            float(position_array[1]),
            float(position_array[2])
        )
        var light := OmniLight3D.new()
        light.name = String(light_data.get("name", "PointLight"))
        light.position = Vector3(source_position.x, source_position.z, -source_position.y)
        var color_value = light_data.get("color", [1.0, 1.0, 1.0, 1.0])
        if color_value is Array and color_value.size() >= 3:
            var color_array: Array = color_value
            light.light_color = Color(
                float(color_array[0]),
                float(color_array[1]),
                float(color_array[2]),
                float(color_array[3]) if color_array.size() > 3 else 1.0
            )
        light.omni_range = float(light_data.get("radius", 10.0))
        light.light_energy = float(light_data.get("brightness", 1.0))
        light.shadow_enabled = bool(light_data.get("castShadows", false))
        light.visible = not bool(light_data.get("hidden", false))
        lights_root.add_child(light)
        stats["route_lights_instantiated"] += 1

    var props_root := Node3D.new()
    props_root.name = "JSON_Placed_Props"
    root.add_child(props_root)

    for placement in placements:
        if not placement is Dictionary:
            continue
        var placement_parent := String(placement.get("parent", ""))
        if placement_parent == "PalmontXSS" or placement_parent == "PalmontXSU":
            # The original XSs/XSu COLLADA groups preserve the authored sign
            # pivots and ground placement. Their JSON TSStatic duplicates are
            # consistently several metres too high in the current route data.
            stats["legacy_sign_placements_replaced"] += 1
            continue
        var shape_path := String(placement.get("shapeName", "")).get_file()
        if shape_path.is_empty():
            continue
        var resource_path := "res://Meshes/" + shape_path
        var loaded_prop := _instantiate_dae(resource_path)
        if loaded_prop == null:
            stats["missing_meshes"].append(resource_path)
            continue

        var instance := _unpack_dae_instance(
            loaded_prop,
            String(placement.get("name", shape_path)),
            props_root
        )
        instance.transform = _placement_transform(placement)
        _process_collision_meshes(instance, false, 2, 0.85, root)
        stats["placements_instantiated"] += 1

    var light := DirectionalLight3D.new()
    light.name = "Preview_Sun"
    light.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
    light.light_energy = 1.25
    root.add_child(light)

    var environment := WorldEnvironment.new()
    environment.name = "Preview_Environment"
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.48, 0.62, 0.72)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.62, 0.66, 0.70)
    env.ambient_light_energy = 0.55
    environment.environment = env
    root.add_child(environment)

    var camera := Camera3D.new()
    camera.name = "Preview_Camera"
    camera.position = road_position + Vector3(0.0, 1500.0, 1900.0)
    camera.far = 12000.0
    root.add_child(camera)
    camera.look_at(road_position, Vector3.UP)
    camera.make_current()

    _count_visual_meshes(root)

    var packed := PackedScene.new()
    _set_owner_recursive(root, root)
    var pack_error := packed.pack(root)
    if pack_error != OK:
        _fail("PackedScene.pack failed: " + error_string(pack_error))
        return
    var save_error := ResourceSaver.save(packed, OUTPUT_SCENE)
    if save_error != OK:
        _fail("ResourceSaver.save failed: " + error_string(save_error))
        return

    var report := {
        "scene": OUTPUT_SCENE,
        "road_mesh": ROAD_SCENE,
        "road_translation_godot_y_up": road_position_array,
        "placements_expected": stats["placements_expected"],
        "placements_instantiated": stats["placements_instantiated"],
        "legacy_sign_placements_replaced": stats["legacy_sign_placements_replaced"],
        "inferred_structures_expected": stats["inferred_structures_expected"],
        "inferred_structures_instantiated": stats["inferred_structures_instantiated"],
        "shared_environment_expected": stats["shared_environment_expected"],
        "shared_environment_instantiated": stats["shared_environment_instantiated"],
        "shared_environment_excluded": stats["shared_environment_excluded"],
        "original_structures_expected": stats["original_structures_expected"],
        "original_structures_instantiated": stats["original_structures_instantiated"],
        "original_environment_groups_expected": stats["original_environment_groups_expected"],
        "original_environment_groups_instantiated": stats["original_environment_groups_instantiated"],
        "original_environment_mesh_instances": stats["original_environment_mesh_instances"],
        "original_environment_group_mesh_counts": stats["environment_group_mesh_counts"],
        "original_environment_collision_bodies": stats["original_environment_collision_bodies"],
        "original_environment_collision_triangles": stats["original_environment_collision_triangles"],
        "original_environment_offset_godot_y_up": stats["original_environment_offset_godot_y_up"],
        "vegetation_mesh_instances": stats["vegetation_mesh_instances"],
        "vegetation_source_material_rules": stats.get("vegetation_source_material_rules", 0),
        "vegetation_source_material_rules_matched": stats.get("vegetation_source_material_rules_matched", 0),
        "vegetation_alpha_scissor_surfaces": stats.get("vegetation_alpha_scissor_surfaces", 0),
        "vegetation_double_sided_surfaces": stats.get("vegetation_double_sided_surfaces", 0),
        "vegetation_material_overrides": stats.get("vegetation_material_overrides", 0),
        "vegetation_unmatched_material_rules": stats.get("vegetation_unmatched_material_rules", []),
        "vegetation_inferred_alpha_materials": stats.get("vegetation_inferred_alpha_materials", 0),
        "vegetation_alpha_textures_detected": stats.get("vegetation_alpha_textures_detected", 0),
        "procedural_ground_mesh_instances": stats["procedural_ground_mesh_instances"],
        "procedural_ground_triangles": stats["procedural_ground_triangles"],
        "procedural_ground_collision_shapes": stats["procedural_ground_collision_shapes"],
        "barrier_mesh_instances": stats["barrier_mesh_instances"],
        "road_marking_mesh_instances": stats["road_marking_mesh_instances"],
        "original_environment_alignment": environment_audit.get("alignment", {}),
        "route_lights_expected": stats["route_lights_expected"],
        "route_lights_instantiated": stats["route_lights_instantiated"],
        "route_markers_expected": stats["route_markers_expected"],
        "route_markers_instantiated": stats["route_markers_instantiated"],
        "visual_mesh_instances": stats["visual_mesh_instances"],
        "collision_shapes": stats["collision_shapes"],
        "static_bodies": stats["static_bodies"],
        "road_surface_collision_shapes": stats["road_surface_collision_shapes"],
        "missing_meshes": stats["missing_meshes"],
        "errors": stats["errors"],
        "rotation_matrix_source": "Torque3D row-major 3x3; converted from Z-up to Godot Y-up",
        "collision_policy": "Original road Colmesh is the sole drivable collision surface on layer 1. Original TN, XWs and XWu COLLADA geometry has three combined static concave collision shapes on scenery collision layer 2. XTu vegetation, RoadMarkings and original XSs/XSu signs are visual-only. The 452 non-sign JSON props and 137 point lights are retained; 157 JSON sign placements are replaced by original XSs/XSu geometry.",
    }
    var file := FileAccess.open("res://candidate-report.json", FileAccess.WRITE)
    if file:
        file.store_string(JSON.stringify(report, "\t"))
        file.close()

    print("CTTOUGED_CANDIDATE_BUILD=" + JSON.stringify(report))
    var failed: bool = false
    if not stats["missing_meshes"].is_empty():
        failed = true
    if not stats["errors"].is_empty():
        failed = true
    if stats["placements_instantiated"] + stats["legacy_sign_placements_replaced"] != stats["placements_expected"]:
        failed = true
    if stats["original_structures_instantiated"] != stats["original_structures_expected"]:
        failed = true
    if stats["original_environment_groups_instantiated"] != stats["original_environment_groups_expected"]:
        failed = true
    if stats["shared_environment_instantiated"] != stats["shared_environment_expected"]:
        failed = true
    if stats["shared_environment_excluded"] != 0:
        failed = true
    if stats["procedural_ground_mesh_instances"] != 1 or stats["procedural_ground_triangles"] <= 0 or stats["procedural_ground_collision_shapes"] != 1:
        failed = true
    if stats["original_environment_collision_bodies"] != 3:
        failed = true
    if stats["original_environment_collision_triangles"] <= 0:
        failed = true
    if stats["route_lights_instantiated"] != stats["route_lights_expected"]:
        failed = true
    if stats["route_markers_instantiated"] != stats["route_markers_expected"]:
        failed = true
    root.queue_free()
    await process_frame
    quit(1 if failed else 0)


func _instantiate_dae(path: String) -> Node3D:
    var packed := load(path) as PackedScene
    if packed == null:
        return null
    var instance := packed.instantiate()
    if instance is Node3D:
        return instance as Node3D
    var wrapper := Node3D.new()
    wrapper.add_child(instance)
    return wrapper


func _placement_transform(placement: Dictionary) -> Transform3D:
    var position_array: Array = placement.get("position", [0.0, 0.0, 0.0])
    var source_position := Vector3(
        float(position_array[0]),
        float(position_array[1]),
        float(position_array[2])
    )
    var godot_position := Vector3(source_position.x, source_position.z, -source_position.y)

    var source_basis := Basis.IDENTITY
    var rotation_value = placement.get("rotationMatrix", [])
    var rotation_values: Array = rotation_value if rotation_value is Array else []
    if rotation_values.size() == 9:
        # Torque3D serializes MatrixF values row-major. Basis takes column vectors.
        source_basis = Basis(
            Vector3(float(rotation_values[0]), float(rotation_values[3]), float(rotation_values[6])),
            Vector3(float(rotation_values[1]), float(rotation_values[4]), float(rotation_values[7])),
            Vector3(float(rotation_values[2]), float(rotation_values[5]), float(rotation_values[8]))
        )

    # Source Z-up -> Godot Y-up: (x, y, z) -> (x, z, -y).
    var conversion := Basis(
        Vector3(1.0, 0.0, 0.0),
        Vector3(0.0, 0.0, -1.0),
        Vector3(0.0, 1.0, 0.0)
    )
    var godot_basis := conversion * source_basis * conversion.inverse()

    var scale_value = placement.get("scale")
    if scale_value is Array and scale_value.size() == 3:
        var scale_array: Array = scale_value
        godot_basis = godot_basis.scaled(Vector3(
            float(scale_array[0]),
            float(scale_array[1]),
            float(scale_array[2])
        ))

    return Transform3D(godot_basis, godot_position)


func _mark_road_collision_as_drivable(instance: Node3D) -> void:
    var road_bodies := instance.find_children("*_StaticBody", "StaticBody3D", true, false)
    for value in road_bodies:
        var body := value as StaticBody3D
        if body == null:
            continue
        body.name = "RoadSurface_StaticBody"
        body.set_meta("is_drivable_surface", true)
        if body.get_child_count() > 0 and body.get_child(0) is CollisionShape3D:
            stats["road_surface_collision_shapes"] += 1

func _process_collision_meshes(instance: Node3D, force_collision: bool, collision_layer: int, surface_friction: float, owner_root: Node) -> void:
    var mesh_nodes := instance.find_children("*", "MeshInstance3D", true, false)
    for value in mesh_nodes:
        var mesh_instance := value as MeshInstance3D
        if mesh_instance == null:
            continue
        var node_name := mesh_instance.name.to_lower()
        if not node_name.contains("colmesh") and not node_name.contains("collision"):
            continue

        var mesh := mesh_instance.mesh
        if mesh != null and (force_collision or _mesh_max_dimension(mesh) >= 0.75):
            var shape := mesh.create_trimesh_shape()
            if shape != null:
                var body := StaticBody3D.new()
                body.name = mesh_instance.name + "_StaticBody"
                body.transform = _get_transform_relative_to_root(mesh_instance, instance)
                body.collision_layer = collision_layer
                body.collision_mask = 0
                body.set_meta("surface_friction", surface_friction)
                var collision := CollisionShape3D.new()
                collision.name = "CollisionShape"
                collision.shape = shape
                body.add_child(collision)
                instance.add_child(body)
                body.owner = owner_root
                collision.owner = owner_root
                stats["collision_shapes"] += 1
                stats["static_bodies"] += 1

        mesh_instance.owner = owner_root
        mesh_instance.get_parent().remove_child(mesh_instance)
        mesh_instance.free()


func _create_combined_group_collision(group_instance: Node3D, body_name: String, collision_layer: int, owner_root: Node) -> int:
    var faces := PackedVector3Array()
    var mesh_nodes := group_instance.find_children("*", "MeshInstance3D", true, false)
    for value in mesh_nodes:
        var mesh_instance := value as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        var mesh := mesh_instance.mesh
        var local_transform: Transform3D = _get_transform_relative_to_root(mesh_instance, group_instance)
        for surface_index in range(mesh.get_surface_count()):
            var arrays := mesh.surface_get_arrays(surface_index)
            var vertices = arrays[Mesh.ARRAY_VERTEX]
            if not (vertices is PackedVector3Array) or vertices.size() < 3:
                continue
            var indices = arrays[Mesh.ARRAY_INDEX]
            if indices is PackedInt32Array and indices.size() >= 3:
                for index in range(0, indices.size() - 2, 3):
                    var a: Vector3 = local_transform * vertices[indices[index]]
                    var b: Vector3 = local_transform * vertices[indices[index + 1]]
                    var c: Vector3 = local_transform * vertices[indices[index + 2]]
                    _append_collision_triangle(faces, a, b, c)
            else:
                for index in range(0, vertices.size() - 2, 3):
                    var a: Vector3 = local_transform * vertices[index]
                    var b: Vector3 = local_transform * vertices[index + 1]
                    var c: Vector3 = local_transform * vertices[index + 2]
                    _append_collision_triangle(faces, a, b, c)

    if faces.is_empty():
        return 0

    var shape := ConcavePolygonShape3D.new()
    shape.set_faces(faces)
    var body := StaticBody3D.new()
    body.name = body_name
    body.collision_layer = collision_layer
    body.collision_mask = 0
    body.set_meta("environment_collision_group", group_instance.name)
    var collision := CollisionShape3D.new()
    collision.name = "CollisionShape"
    collision.shape = shape
    body.add_child(collision)
    group_instance.add_child(body)
    body.owner = owner_root
    collision.owner = owner_root
    stats["collision_shapes"] += 1
    stats["static_bodies"] += 1
    stats["original_environment_collision_bodies"] += 1
    return int(faces.size() / 3)



func _apply_source_x_tu_material_flags(group_root: Node) -> Dictionary:
    var result := {
        "vegetation_source_material_rules": 0,
        "vegetation_source_material_rules_matched": 0,
        "vegetation_inferred_alpha_materials": 0,
        "vegetation_alpha_textures_detected": 0,
        "vegetation_alpha_scissor_surfaces": 0,
        "vegetation_double_sided_surfaces": 0,
        "vegetation_material_overrides": 0,
        "vegetation_unmatched_material_rules": []
    }
    var path := "res://Canyon03/XTu/main.materials.json"
    if not FileAccess.file_exists(path):
        result["errors"] = ["Missing original XTu material flags: " + path]
        return result

    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    if not parsed is Dictionary:
        result["errors"] = ["Original XTu material flags JSON is invalid"]
        return result

    var rules: Dictionary = {}
    for entry_key in parsed.keys():
        var entry = parsed[entry_key]
        if not entry is Dictionary:
            continue
        if not bool(entry.get("alphaTest", false)) and not bool(entry.get("doubleSided", false)):
            continue
        var material_name := String(entry.get("name", entry_key)).trim_prefix("_")
        var token := material_name.get_slice("_", 0).to_lower()
        if token.begins_with("0x"):
            rules[token] = {
                "alpha_test": bool(entry.get("alphaTest", false)),
                "alpha_ref": int(entry.get("alphaRef", 55)),
                "double_sided": bool(entry.get("doubleSided", false))
            }
    result["vegetation_source_material_rules"] = rules.size()
    if rules.is_empty():
        result["errors"] = ["No alpha-test/double-sided rules found in original XTu materials"]
        return result

    var material_cache: Dictionary = {}
    var texture_alpha_cache: Dictionary = {}
    var matched_rules: Dictionary = {}
    var inferred_rules: Dictionary = {}
    var alpha_textures: Dictionary = {}
    var mesh_nodes := group_root.find_children("*", "MeshInstance3D", true, false)
    for mesh_node in mesh_nodes:
        var mesh_instance := mesh_node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        for surface_index in range(mesh_instance.mesh.get_surface_count()):
            var source_material := mesh_instance.get_active_material(surface_index)
            if source_material == null or not source_material is StandardMaterial3D:
                continue

            var standard_material := source_material as StandardMaterial3D
            var source_texture := standard_material.albedo_texture
            var search_text := (source_material.resource_name + " " + source_material.resource_path).to_lower()
            if source_texture != null:
                search_text += " " + source_texture.resource_name.to_lower() + " " + source_texture.resource_path.to_lower()

            var matched_token := ""
            var applied_rule: Dictionary = {}
            for token in rules.keys():
                if search_text.contains(String(token)):
                    matched_token = String(token)
                    applied_rule = rules[token]
                    break

            # Some source foliage DDS textures carry alpha but their shared
            # material flags are absent from this group's JSON. Detect the
            # actual texture alpha and restore the same source-style cutout.
            if matched_token.is_empty() and source_texture != null:
                var texture_id := source_texture.get_instance_id()
                var has_alpha := false
                if texture_alpha_cache.has(texture_id):
                    has_alpha = bool(texture_alpha_cache[texture_id])
                else:
                    var texture_image := source_texture.get_image()
                    if texture_image != null:
                        has_alpha = texture_image.detect_alpha() != Image.ALPHA_NONE
                    texture_alpha_cache[texture_id] = has_alpha
                if has_alpha:
                    matched_token = "inferred:" + str(texture_id)
                    applied_rule = {
                        "alpha_test": true,
                        "alpha_ref": 55,
                        "double_sided": true
                    }
                    inferred_rules[matched_token] = true
                    alpha_textures[texture_id] = true

            if matched_token.is_empty():
                continue

            var material_id := source_material.get_instance_id()
            var fixed_material: StandardMaterial3D
            if material_cache.has(material_id):
                fixed_material = material_cache[material_id] as StandardMaterial3D
            else:
                fixed_material = standard_material.duplicate() as StandardMaterial3D
                if bool(applied_rule.get("double_sided", false)):
                    fixed_material.cull_mode = BaseMaterial3D.CULL_DISABLED
                if bool(applied_rule.get("alpha_test", false)):
                    fixed_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
                    fixed_material.alpha_scissor_threshold = clampf(float(applied_rule.get("alpha_ref", 55)) / 255.0, 0.0, 1.0)
                material_cache[material_id] = fixed_material

            mesh_instance.set_surface_override_material(surface_index, fixed_material)
            result["vegetation_material_overrides"] += 1
            if bool(applied_rule.get("alpha_test", false)):
                result["vegetation_alpha_scissor_surfaces"] += 1
            if bool(applied_rule.get("double_sided", false)):
                result["vegetation_double_sided_surfaces"] += 1
            if rules.has(matched_token):
                matched_rules[matched_token] = true

    result["vegetation_source_material_rules_matched"] = matched_rules.size()
    result["vegetation_inferred_alpha_materials"] = inferred_rules.size()
    result["vegetation_alpha_textures_detected"] = alpha_textures.size()
    for token in rules.keys():
        if not matched_rules.has(token):
            result["vegetation_unmatched_material_rules"].append(token)
    return result

func _unpack_dae_instance(instance: Node3D, instance_name: String, parent: Node3D) -> Node3D:
    var wrapper := Node3D.new()
    wrapper.name = instance_name
    wrapper.transform = instance.transform
    wrapper.visible = instance.visible
    wrapper.top_level = instance.top_level
    parent.add_child(wrapper)
    for child in instance.get_children():
        instance.remove_child(child)
        wrapper.add_child(child)
    instance.free()
    return wrapper


func _get_transform_relative_to_root(node: Node3D, root_node: Node3D) -> Transform3D:
    var result := Transform3D.IDENTITY
    var current: Node = node
    while current != null and current != root_node:
        if current is Node3D:
            result = (current as Node3D).transform * result
        current = current.get_parent()
    return result


func _append_collision_triangle(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
    if (b - a).cross(c - a).length_squared() <= 0.000001:
        return
    faces.append(a)
    faces.append(b)
    faces.append(c)


func _find_node_name_contains(node: Node, needle: String) -> bool:
    if node.name.to_lower().contains(needle):
        return true
    for child in node.get_children():
        if _find_node_name_contains(child, needle):
            return true
    return false


func _mesh_max_dimension(mesh: Mesh) -> float:
    var size := mesh.get_aabb().size
    return maxf(size.x, maxf(size.y, size.z))


func _set_owner_recursive(node: Node, owner_root: Node) -> void:
    for child in node.get_children():
        child.owner = owner_root
        _set_owner_recursive(child, owner_root)


func _count_visual_meshes(node: Node) -> void:
    if node is MeshInstance3D and node.visible:
        stats["visual_mesh_instances"] += 1
    for child in node.get_children():
        _count_visual_meshes(child)


func _fail(message: String) -> void:
    stats["errors"].append(message)
    push_error(message)
    print("CTTOUGED_CANDIDATE_BUILD=FAILED " + message)
    quit(1)
