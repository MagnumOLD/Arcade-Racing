extends SceneTree

const VISUAL_MODELS := [
    "gvr_casino_restaurant", "gvr_concrete_fence", "gvr_lamp_posts",
    "gvr_metal_fence", "gvr_power_poles", "gvr_road_lighting",
    "gvr_rocks", "gvr_signs", "gvr_skidmarks", "gvr_terrain",
    "gvr_vegetation", "gvr_walls", "gvr_wires"
]
const COLLISION_SOURCE := "res://GoldValleyRun/SourceProject/godot_glb/gvr_collision.glb"
const TERRAIN_SOURCE := "res://GoldValleyRun/SourceProject/godot_glb/gvr_terrain.glb"
const ENVIRONMENT_SCENE := "res://GoldValleyRun/GoldValleyEnvironment.tscn"
const OUTPUT_SCENE := "res://GoldValleyRun/GoldValleyCollisionBody.tscn"
const INVENTORY_OUTPUT := "res://GoldValleyRun/GoldValleyGeometryInventory.json"
const EXPECTED_VISUAL_INSTANCES := 13
const EXPECTED_COLLISION_MESHES := 22

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var failures: Array[String] = []
    var visual_meshes := 0
    var visual_instances := 0
    var collision_face_vertices := 0
    var terrain_inventory: Array[Dictionary] = []

    var env_packed := load(ENVIRONMENT_SCENE) as PackedScene
    if env_packed == null:
        failures.append("Could not load Arcade-Racing Gold Valley environment scene.")
    else:
        var env_root := env_packed.instantiate()
        visual_instances = env_root.get_child_count()
        visual_meshes = _count_meshes(env_root)
        env_root.free()
        if visual_instances != EXPECTED_VISUAL_INSTANCES:
            failures.append("Expected %d environment instances, got %d." % [EXPECTED_VISUAL_INSTANCES, visual_instances])
        if visual_meshes < 100:
            failures.append("Expected at least 100 visual mesh instances, got %d." % visual_meshes)

    var terrain_packed := load(TERRAIN_SOURCE) as PackedScene
    if terrain_packed == null:
        failures.append("Could not load terrain GLB PackedScene.")
    else:
        var terrain_root := terrain_packed.instantiate()
        _collect_mesh_inventory(terrain_root, Transform3D.IDENTITY, terrain_inventory)
        terrain_root.free()
        if terrain_inventory.size() != 21:
            failures.append("Expected 21 terrain mesh objects, got %d." % terrain_inventory.size())
        var inventory_file := FileAccess.open(INVENTORY_OUTPUT, FileAccess.WRITE)
        if inventory_file == null:
            failures.append("Could not write terrain geometry inventory.")
        else:
            inventory_file.store_string(JSON.stringify({"terrain_meshes": terrain_inventory}, "\t"))
            inventory_file.close()

    var collision_packed := load(COLLISION_SOURCE) as PackedScene
    if collision_packed == null:
        failures.append("Could not load collision GLB PackedScene.")
    else:
        var source_root := collision_packed.instantiate()
        var body := StaticBody3D.new()
        body.name = "RoadSurface_StaticBody"
        body.collision_layer = 1
        body.collision_mask = 0
        var shape_count := _collect_collision(source_root, Transform3D.IDENTITY, body)
        source_root.free()
        if shape_count != EXPECTED_COLLISION_MESHES:
            failures.append("Expected %d collision meshes, generated %d." % [EXPECTED_COLLISION_MESHES, shape_count])
        if body.get_child_count() > 0 and body.get_child(0).name != "CollisionShape":
            failures.append("First collision shape does not use the game-facing name CollisionShape.")
        for child in body.get_children():
            if not (child is CollisionShape3D):
                failures.append("Generated collision body contains a non-CollisionShape3D child.")
                continue
            var collision_shape := child as CollisionShape3D
            if not (collision_shape.shape is ConcavePolygonShape3D):
                failures.append("Generated collision shape is not ConcavePolygonShape3D: " + collision_shape.name)
            else:
                var concave := collision_shape.shape as ConcavePolygonShape3D
                collision_face_vertices += concave.get_faces().size()
                if not concave.backface_collision:
                    failures.append("Back-face collision is disabled: " + collision_shape.name)
                if concave.get_faces().is_empty():
                    failures.append("Generated collision shape has no triangles: " + collision_shape.name)

        if failures.is_empty():
            var packed_body := PackedScene.new()
            var pack_error := packed_body.pack(body)
            if pack_error != OK:
                failures.append("Could not pack generated collision body: %s" % pack_error)
            else:
                var save_error := ResourceSaver.save(packed_body, OUTPUT_SCENE)
                if save_error != OK:
                    failures.append("Could not save generated collision scene: %s" % save_error)
        body.free()

    for model_name in VISUAL_MODELS:
        var model_path := "res://GoldValleyRun/SourceProject/godot_glb/%s.glb" % model_name
        if not (load(model_path) is PackedScene):
            failures.append("Visual GLB did not load as PackedScene: " + model_path)

    if failures.is_empty():
        print("GOLD_VALLEY_GODOT_VALIDATION_PASS")
        print("GOLD_VALLEY_ENVIRONMENT_INSTANCES=%d" % visual_instances)
        print("GOLD_VALLEY_VISUAL_MESH_INSTANCES=%d" % visual_meshes)
        print("GOLD_VALLEY_TERRAIN_MESH_OBJECTS=%d" % terrain_inventory.size())
        print("GOLD_VALLEY_COLLISION_SHAPES=%d" % EXPECTED_COLLISION_MESHES)
        print("GOLD_VALLEY_COLLISION_FACE_VERTICES=%d" % collision_face_vertices)
        print("GOLD_VALLEY_COLLISION_SCENE=%s" % OUTPUT_SCENE)
        print("GOLD_VALLEY_GEOMETRY_INVENTORY=%s" % INVENTORY_OUTPUT)
        for item in terrain_inventory:
            print("GOLD_VALLEY_TERRAIN_MESH=%s" % JSON.stringify(item))
        quit(0)
    else:
        for failure in failures:
            push_error(failure)
        print("GOLD_VALLEY_GODOT_VALIDATION_FAIL count=%d" % failures.size())
        quit(1)

func _count_meshes(node: Node) -> int:
    var total := 1 if node is MeshInstance3D and (node as MeshInstance3D).mesh != null else 0
    for child in node.get_children():
        total += _count_meshes(child)
    return total

func _collect_mesh_inventory(node: Node, parent_transform: Transform3D, records: Array[Dictionary]) -> void:
    var node_transform := parent_transform
    if node is Node3D:
        node_transform = parent_transform * (node as Node3D).transform
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var materials: Array[String] = []
            for surface_index in range(mesh_instance.mesh.get_surface_count()):
                var material := mesh_instance.mesh.surface_get_material(surface_index)
                materials.append(material.resource_name if material != null else "<none>")
            var bounds: AABB = mesh_instance.mesh.get_aabb() * node_transform
            records.append({
                "node": mesh_instance.name,
                "mesh_resource": mesh_instance.mesh.resource_name,
                "surface_count": mesh_instance.mesh.get_surface_count(),
                "materials": materials,
                "bounds_min": [bounds.position.x, bounds.position.y, bounds.position.z],
                "bounds_max": [bounds.end.x, bounds.end.y, bounds.end.z]
            })
    for child in node.get_children():
        _collect_mesh_inventory(child, node_transform, records)

func _collect_collision(node: Node, parent_transform: Transform3D, body: StaticBody3D) -> int:
    var node_transform := parent_transform
    if node is Node3D:
        node_transform = parent_transform * (node as Node3D).transform
    var created := 0
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var shape := mesh_instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
            if shape == null:
                push_error("Could not create trimesh shape for " + mesh_instance.name)
                return created
            shape.backface_collision = true
            var collision_shape := CollisionShape3D.new()
            collision_shape.name = "CollisionShape" if body.get_child_count() == 0 else "CollisionShape_%02d" % body.get_child_count()
            collision_shape.shape = shape
            collision_shape.transform = node_transform
            body.add_child(collision_shape)
            collision_shape.owner = body
            created += 1
    for child in node.get_children():
        created += _collect_collision(child, node_transform, body)
    return created
