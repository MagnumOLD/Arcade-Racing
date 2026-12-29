@tool
extends EditorScript

const SOURCE_SCENE := "res://GoldValleyRun/SourceProject/godot_glb/gvr_collision.glb"
const OUTPUT_SCENE := "res://GoldValleyRun/GoldValleyCollisionBody.tscn"
const EXPECTED_MESH_COUNT := 22


func _run() -> void:
    var packed_source := load(SOURCE_SCENE) as PackedScene
    if packed_source == null:
        push_error("Cannot load Gold Valley collision GLB: " + SOURCE_SCENE)
        return

    var source_root := packed_source.instantiate()
    var body := StaticBody3D.new()
    body.name = "RoadSurface_StaticBody"
    body.collision_layer = 1
    body.collision_mask = 0

    var mesh_count := _collect_meshes(source_root, Transform3D.IDENTITY, body)
    source_root.free()

    if mesh_count != EXPECTED_MESH_COUNT:
        body.free()
        push_error(
            "Expected %d collision meshes, generated %d. Refusing to save an incomplete collision scene."
            % [EXPECTED_MESH_COUNT, mesh_count]
        )
        return

    var packed_output := PackedScene.new()
    var pack_error := packed_output.pack(body)
    if pack_error != OK:
        body.free()
        push_error("Failed to pack Gold Valley collision scene. Error: " + str(pack_error))
        return

    var save_error := ResourceSaver.save(packed_output, OUTPUT_SCENE)
    body.free()
    if save_error != OK:
        push_error("Failed to save Gold Valley collision scene. Error: " + str(save_error))
        return

    print(
        "GOLD_VALLEY_COLLISION_CREATED body=RoadSurface_StaticBody shapes=%d path=%s"
        % [mesh_count, OUTPUT_SCENE]
    )


func _collect_meshes(
    node: Node,
    parent_transform: Transform3D,
    body: StaticBody3D
) -> int:
    var node_transform := parent_transform
    if node is Node3D:
        node_transform = parent_transform * (node as Node3D).transform

    var created := 0
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var shape := mesh_instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
            if shape == null:
                push_error("Could not create concave collision shape for " + mesh_instance.name)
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
        created += _collect_meshes(child, node_transform, body)

    return created
