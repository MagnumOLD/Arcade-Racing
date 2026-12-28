extends SceneTree

const VEHICLES := [
    {
        "label": "Mazda RX-7 FD3S",
        "path": "res://assets/rx7/vehicles/mazda_rx7/RX7_uv_firstpass.glb",
        "expected_meshes": 164,
        "wheels": ["t01", "t02", "t03", "t04"],
        "minimum_textured_materials": 0
    },
    {
        "label": "Dodge Challenger",
        "path": "res://assets/challenger/CHALLENGERN_maxdrop_diagnostic.glb",
        "expected_meshes": 48,
        "wheels": ["TireFR", "TireFL", "TireRR", "TireRL"],
        "minimum_textured_materials": 15
    }
]


func _initialize() -> void:
    call_deferred("_validate_vehicles")


func _validate_vehicles() -> void:
    var failed := false
    for vehicle in VEHICLES:
        var packed := load(vehicle["path"]) as PackedScene
        if packed == null:
            push_error("%s: failed to load PackedScene %s" % [vehicle["label"], vehicle["path"]])
            failed = true
            continue

        var root := packed.instantiate()
        var meshes: Array[MeshInstance3D] = []
        _collect_mesh_instances(root, meshes)

        var missing_wheels: Array[String] = []
        for wheel_name in vehicle["wheels"]:
            if root.find_child(wheel_name, true, false) == null:
                missing_wheels.append(wheel_name)

        var surface_count := 0
        var textured_material_ids := {}
        var material_ids := {}
        for instance in meshes:
            if instance.mesh == null:
                continue
            for surface in range(instance.mesh.get_surface_count()):
                surface_count += 1
                var material := instance.get_active_material(surface)
                if material == null:
                    continue
                var material_id := material.get_instance_id()
                material_ids[material_id] = true
                if material is BaseMaterial3D:
                    var texture = material.get("albedo_texture")
                    if texture is Texture2D:
                        textured_material_ids[material_id] = true

        var textured_count := textured_material_ids.size()
        print(
            "%s: meshes=%d surfaces=%d materials=%d textured_materials=%d missing_wheels=%s"
            % [
                vehicle["label"],
                meshes.size(),
                surface_count,
                material_ids.size(),
                textured_count,
                str(missing_wheels)
            ]
        )

        if meshes.size() != vehicle["expected_meshes"]:
            push_error(
                "%s: expected %d MeshInstance3D nodes, got %d"
                % [vehicle["label"], vehicle["expected_meshes"], meshes.size()]
            )
            failed = true
        if not missing_wheels.is_empty():
            push_error("%s: missing wheel nodes %s" % [vehicle["label"], str(missing_wheels)])
            failed = true
        if textured_count < vehicle["minimum_textured_materials"]:
            push_error(
                "%s: expected at least %d textured materials, got %d"
                % [vehicle["label"], vehicle["minimum_textured_materials"], textured_count]
            )
            failed = true

        root.free()

    if failed:
        quit(1)
    else:
        print("GODOT_4_8_VEHICLE_IMPORT=PASS")
        quit(0)


func _collect_mesh_instances(node: Node, result: Array[MeshInstance3D]) -> void:
    if node is MeshInstance3D:
        result.append(node)
    for child in node.get_children():
        _collect_mesh_instances(child, result)
