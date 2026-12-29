@tool
extends EditorScript

# Run from the Godot editor: FileSystem -> select this script -> File > Run.
# Builds a StaticBody3D scene from the 22 mesh objects in gvr_collision.glb.

const SOURCE_SCENE := "res://godot_glb/gvr_collision.glb"
const OUTPUT_SCENE := "res://GoldValleyCollisionBody.tscn"

func _run() -> void:
    var packed_source := load(SOURCE_SCENE) as PackedScene
    if packed_source == null:
        push_error("Cannot load collision GLB: " + SOURCE_SCENE)
        return

    var source_root := packed_source.instantiate()
    var body := StaticBody3D.new()
    body.name = "GoldValleyStaticCollision"
    body.collision_layer = 1
    body.collision_mask = 1
    _collect_meshes(source_root, Transform3D.IDENTITY, body)
    source_root.free()

    if body.get_child_count() == 0:
        body.free()
        push_error("No MeshInstance3D nodes found in collision GLB.")
        return

    var packed_output := PackedScene.new()
    var pack_error := packed_output.pack(body)
    if pack_error != OK:
        body.free()
        push_error("Failed to pack collision scene. Error: " + str(pack_error))
        return

    var save_error := ResourceSaver.save(packed_output, OUTPUT_SCENE)
    body.free()
    if save_error != OK:
        push_error("Failed to save collision scene. Error: " + str(save_error))
        return

    print("Created ", OUTPUT_SCENE, " with ", packed_output.get_state().get_node_count(), " nodes.")

func _collect_meshes(node: Node, parent_transform: Transform3D, body: StaticBody3D) -> void:
    var node_transform := parent_transform
    if node is Node3D:
        node_transform = parent_transform * (node as Node3D).transform

    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var shape := mesh_instance.mesh.create_trimesh_shape()
            if shape != null:
                var collision_shape := CollisionShape3D.new()
                collision_shape.name = "CollisionShape_%02d" % body.get_child_count()
                collision_shape.shape = shape
                collision_shape.transform = node_transform
                body.add_child(collision_shape)
                collision_shape.owner = body

    for child in node.get_children():
        _collect_meshes(child, node_transform, body)
