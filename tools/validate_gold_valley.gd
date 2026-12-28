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
const ROAD_DATA_OUTPUT := "res://GoldValleyRun/GoldValleyRoadMeshData.json"
const ROAD_MATERIAL_KEYWORDS := ["PAVB", "CDCONC", "CONC_WDIAL", "EXPANSIONJOINT"]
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
    var road_mesh_data: Array[Dictionary] = []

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
        _collect_mesh_inventory(terrain_root, Transform3D.IDENTITY, terrain_inventory, road_mesh_data)
        terrain_root.free()
        if terrain_inventory.size() != 21:
            failures.append("Expected 21 terrain mesh objects, got %d." % terrain_inventory.size())
        var inventory_file := FileAccess.open(INVENTORY_OUTPUT, FileAccess.WRITE)
        if inventory_file == null:
            failures.append("Could not write terrain geometry inventory.")
        else:
            inventory_file.store_string(JSON.stringify({"terrain_meshes": terrain_inventory}, "\t"))
            inventory_file.close()
        var road_file := FileAccess.open(ROAD_DATA_OUTPUT, FileAccess.WRITE)
        if road_file == null:
            failures.append("Could not write road candidate mesh data.")
        else:
            road_file.store_string(JSON.stringify({"road_candidate_meshes": road_mesh_data}, "\t"))
            road_file.close()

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
        print("GOLD_VALLEY_ROAD_CANDIDATE_MESHES=%d" % road_mesh_data.size())
        print("GOLD_VALLEY_ROAD_MESH_DATA=%s" % ROAD_DATA_OUTPUT)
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

func _collect_mesh_inventory(node: Node, parent_transform: Transform3D, records: Array[Dictionary], road_data: Array[Dictionary]) -> void:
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
            var surface_arrays := mesh_instance.mesh.surface_get_arrays(0)
            var vertices: PackedVector3Array = surface_arrays[Mesh.ARRAY_VERTEX]
            var indices: PackedInt32Array = surface_arrays[Mesh.ARRAY_INDEX]
            var triangle_count := int(indices.size() / 3) if not indices.is_empty() else int(vertices.size() / 3)
            var material_name := materials[0] if not materials.is_empty() else "<none>"
            records.append({
                "node": mesh_instance.name,
                "mesh_resource": mesh_instance.mesh.resource_name,
                "surface_count": mesh_instance.mesh.get_surface_count(),
                "vertex_count": vertices.size(),
                "triangle_count": triangle_count,
                "materials": materials,
                "bounds_min": [bounds.position.x, bounds.position.y, bounds.position.z],
                "bounds_max": [bounds.end.x, bounds.end.y, bounds.end.z]
            })
            var is_road_candidate := false
            for keyword in ROAD_MATERIAL_KEYWORDS:
                if material_name.contains(keyword):
                    is_road_candidate = true
                    break
            if is_road_candidate:
                var world_vertices: Array = []
                for vertex in vertices:
                    var world_vertex: Vector3 = node_transform * vertex
                    world_vertices.append([world_vertex.x, world_vertex.y, world_vertex.z])
                var triangle_indices: Array = []
                if indices.is_empty():
                    for vertex_index in range(vertices.size()):
                        triangle_indices.append(vertex_index)
                else:
                    for index_value in indices:
                        triangle_indices.append(index_value)
                road_data.append({
                    "terrain_mesh_index": records.size() - 1,
                    "node": mesh_instance.name,
                    "material": material_name,
                    "vertices": world_vertices,
                    "indices": triangle_indices
                })
    for child in node.get_children():
        _collect_mesh_inventory(child, node_transform, records, road_data)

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
