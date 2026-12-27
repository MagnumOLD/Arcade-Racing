extends SceneTree

const INPUT_REPORT := "res://reports/canyon-route-json-audit.json"
const OUTPUT_SCENE := "res://CTTOUGED_candidate.tscn"
const ROAD_SCENE := "res://Meshes/RD_CTTOUGED_ROAD_01.dae"

var stats := {
    "placements_expected": 0,
    "placements_instantiated": 0,
    "inferred_structures_expected": 0,
    "inferred_structures_instantiated": 0,
    "shared_environment_expected": 0,
    "shared_environment_instantiated": 0,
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

    var road_instance := _instantiate_dae(ROAD_SCENE)
    if road_instance == null:
        _fail("Could not instantiate CTTOUGED road DAE")
        return
    road_instance.name = "CTTOUGED_Road"
    road_instance.position = road_position
    _process_collision_meshes(road_instance, true, 1, 1.0)
    _add_road_surface_collisions(road_instance)
    root.add_child(road_instance)

    var shared_environment_root := Node3D.new()
    shared_environment_root.name = "Shared_Route_Environment"
    root.add_child(shared_environment_root)
    var shared_environment: Array = parsed.get("shared_route_environment_assets", [])
    stats["shared_environment_expected"] = shared_environment.size()
    for asset_data in shared_environment:
        if not asset_data is Dictionary:
            continue
        var asset_name := String(asset_data.get("dae", ""))
        var asset_path := "res://Meshes/" + asset_name
        var asset_instance := _instantiate_dae(asset_path)
        if asset_instance == null:
            stats["missing_meshes"].append(asset_path)
            continue
        var asset_transform: Dictionary = asset_data.get("transform_godot_y_up", {})
        var asset_position: Array = asset_transform.get("position", [])
        if asset_position.size() != 3:
            stats["errors"].append("Missing shared environment transform for " + asset_name)
            continue
        asset_instance.name = asset_name.get_basename()
        asset_instance.position = Vector3(
            float(asset_position[0]),
            float(asset_position[1]),
            float(asset_position[2])
        )
        _process_collision_meshes(asset_instance, false, 1, 0.72)
        shared_environment_root.add_child(asset_instance)
        stats["shared_environment_instantiated"] += 1

    var structures_root := Node3D.new()
    structures_root.name = "Inferred_Bridge_And_Tunnels"
    root.add_child(structures_root)
    var structures: Array = parsed.get("inferred_structures", [])
    stats["inferred_structures_expected"] = structures.size()
    for structure in structures:
        if not structure is Dictionary:
            continue
        var structure_name := String(structure.get("dae", ""))
        var structure_path := "res://Meshes/" + structure_name
        var structure_instance := _instantiate_dae(structure_path)
        if structure_instance == null:
            stats["missing_meshes"].append(structure_path)
            continue
        var transform_data: Dictionary = structure.get("inferred_transform_godot_y_up", {})
        var position_array: Array = transform_data.get("position", [])
        if position_array.size() != 3:
            stats["errors"].append("Missing inferred transform for " + structure_name)
            continue
        structure_instance.name = structure_name.get_basename()
        structure_instance.position = Vector3(
            float(position_array[0]),
            float(position_array[1]),
            float(position_array[2])
        )
        _process_collision_meshes(structure_instance, true, 1, 0.92)
        structures_root.add_child(structure_instance)
        stats["inferred_structures_instantiated"] += 1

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
        var shape_path := String(placement.get("shapeName", "")).get_file()
        if shape_path.is_empty():
            continue
        var resource_path := "res://Meshes/" + shape_path
        var instance := _instantiate_dae(resource_path)
        if instance == null:
            stats["missing_meshes"].append(resource_path)
            continue

        instance.name = String(placement.get("name", shape_path))
        instance.transform = _placement_transform(placement)
        _process_collision_meshes(instance, false, 2, 0.85)
        props_root.add_child(instance)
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
        "inferred_structures_expected": stats["inferred_structures_expected"],
        "inferred_structures_instantiated": stats["inferred_structures_instantiated"],
        "shared_environment_expected": stats["shared_environment_expected"],
        "shared_environment_instantiated": stats["shared_environment_instantiated"],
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
        "collision_policy": "Colmesh duplicates are removed from rendering; meshes >= 0.75m max dimension become static concave collision shapes. Road collision is always enabled.",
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
    if stats["placements_instantiated"] != stats["placements_expected"]:
        failed = true
    if stats["inferred_structures_instantiated"] != stats["inferred_structures_expected"]:
        failed = true
    if stats["shared_environment_instantiated"] != stats["shared_environment_expected"]:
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


func _add_road_surface_collisions(instance: Node3D) -> void:
    var mesh_nodes := instance.find_children("*", "MeshInstance3D", true, false)
    for value in mesh_nodes:
        var mesh_instance := value as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        var node_name := mesh_instance.name.to_lower()
        if not node_name.contains("road") or node_name.contains("colmesh") or node_name.contains("collision"):
            continue

        var shape := mesh_instance.mesh.create_trimesh_shape()
        if shape == null:
            stats["errors"].append("Could not create road surface collision for " + mesh_instance.name)
            continue

        var body := StaticBody3D.new()
        body.name = mesh_instance.name + "_RoadSurfaceCollision"
        body.transform = mesh_instance.transform
        body.collision_layer = 1
        body.collision_mask = 0
        body.set_meta("surface_friction", 1.0)
        body.set_meta("is_drivable_surface", true)
        var collision := CollisionShape3D.new()
        collision.name = "RoadSurfaceCollisionShape"
        collision.shape = shape
        body.add_child(collision)
        mesh_instance.get_parent().add_child(body)
        stats["collision_shapes"] += 1
        stats["static_bodies"] += 1
        stats["road_surface_collision_shapes"] += 1


func _process_collision_meshes(instance: Node3D, force_collision: bool, collision_layer: int, surface_friction: float) -> void:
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
                body.transform = mesh_instance.transform
                body.collision_layer = collision_layer
                body.collision_mask = 0
                body.set_meta("surface_friction", surface_friction)
                var collision := CollisionShape3D.new()
                collision.name = "CollisionShape"
                collision.shape = shape
                body.add_child(collision)
                mesh_instance.get_parent().add_child(body)
                stats["collision_shapes"] += 1
                stats["static_bodies"] += 1

        mesh_instance.get_parent().remove_child(mesh_instance)
        mesh_instance.free()


func _mesh_max_dimension(mesh: Mesh) -> float:
    var size := mesh.get_aabb().size
    return maxf(size.x, maxf(size.y, size.z))


func _set_owner_recursive(node: Node, owner_root: Node) -> void:
    for child in node.get_children():
        child.owner = owner_root
        _set_owner_recursive(child, owner_root)


func _count_visual_meshes(node: Node) -> void:
    if node is MeshInstance3D:
        stats["visual_mesh_instances"] += 1
    for child in node.get_children():
        _count_visual_meshes(child)


func _fail(message: String) -> void:
    stats["errors"].append(message)
    push_error(message)
    print("CTTOUGED_CANDIDATE_BUILD=FAILED " + message)
    quit(1)
