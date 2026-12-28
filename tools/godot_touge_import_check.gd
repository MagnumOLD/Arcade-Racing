extends SceneTree

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var packed := load("res://TNDRIFTC_touge_roads_candidate.tscn") as PackedScene
    if packed == null:
        push_error("Could not load TNDRIFTC candidate scene")
        quit(1)
        return
    var instance := packed.instantiate()
    root.add_child(instance)
    await process_frame

    var meshes: Array[MeshInstance3D] = []
    _collect_meshes(instance, meshes)
    var surface_count := 0
    var vertices := 0
    var triangles := 0
    var uv_surfaces := 0
    var normal_surfaces := 0
    for node in meshes:
        if node.mesh == null:
            continue
        for surface in range(node.mesh.get_surface_count()):
            surface_count += 1
            var arrays := node.mesh.surface_get_arrays(surface)
            var positions = arrays[Mesh.ARRAY_VERTEX]
            var indices = arrays[Mesh.ARRAY_INDEX]
            var uvs = arrays[Mesh.ARRAY_TEX_UV]
            var normals = arrays[Mesh.ARRAY_NORMAL]
            if positions is PackedVector3Array:
                vertices += positions.size()
                triangles += (indices.size() if indices is PackedInt32Array and not indices.is_empty() else positions.size()) / 3
            if uvs is PackedVector2Array and not uvs.is_empty():
                uv_surfaces += 1
            if normals is PackedVector3Array and not normals.is_empty():
                normal_surfaces += 1

    var result := {
        "godot_version": Engine.get_version_info(),
        "mesh_nodes": meshes.size(),
        "surfaces": surface_count,
        "vertices": vertices,
        "triangles": triangles,
        "uv_surfaces": uv_surfaces,
        "normal_surfaces": normal_surfaces
    }
    print("TNDRIFTC_GODOT_IMPORT_RESULT=" + JSON.stringify(result))
    if meshes.size() != 4 or surface_count == 0 or uv_surfaces != surface_count or normal_surfaces != surface_count:
        push_error("TNDRIFTC import validation failed")
        quit(1)
        return
    print("PASS: both touge road DAE assets loaded with UVs and normals")
    quit(0)

func _collect_meshes(node: Node, output: Array[MeshInstance3D]) -> void:
    if node is MeshInstance3D:
        output.append(node)
    for child in node.get_children():
        _collect_meshes(child, output)
