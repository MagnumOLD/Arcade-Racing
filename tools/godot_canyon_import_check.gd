extends SceneTree

var failures: Array[String] = []
var results: Array[Dictionary] = []

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var mesh_dir := DirAccess.open("res://assets/nfsc/Assets/Meshes")
    if mesh_dir == null:
        push_error("Canyon mesh directory is missing")
        quit(2)
        return

    var files: Array[String] = []
    mesh_dir.list_dir_begin()
    var entry := mesh_dir.get_next()
    while entry != "":
        if not mesh_dir.current_is_dir() and entry.to_lower().ends_with(".dae"):
            files.append(entry)
        entry = mesh_dir.get_next()
    mesh_dir.list_dir_end()
    files.sort()

    for filename in files:
        var resource_path := "res://assets/nfsc/Assets/Meshes/" + filename
        var packed := load(resource_path) as PackedScene
        if packed == null:
            failures.append(filename + ": failed to load PackedScene")
            continue
        var instance := packed.instantiate()
        if instance == null:
            failures.append(filename + ": instantiate returned null")
            continue
        var holder := Node3D.new()
        root.add_child(holder)
        holder.add_child(instance)
        var stat := _inspect_scene(filename, instance)
        results.append(stat)
        if int(stat["mesh_nodes"]) == 0 or int(stat["vertices"]) == 0:
            failures.append(filename + ": imported scene contains no usable mesh geometry")
        holder.free()

    var candidate_results: Array[Dictionary] = []
    for candidate_path in [
        "res://CTTOUGEA_roads_candidate.tscn",
        "res://CTTOUGED_road_candidate.tscn"
    ]:
        var candidate := load(candidate_path) as PackedScene
        if candidate == null:
            failures.append(candidate_path + ": candidate scene failed to load")
            continue
        var candidate_instance := candidate.instantiate()
        var candidate_holder := Node3D.new()
        root.add_child(candidate_holder)
        candidate_holder.add_child(candidate_instance)
        var candidate_meshes: Array[MeshInstance3D] = []
        _collect_meshes(candidate_instance, candidate_meshes)
        candidate_results.append({"scene": candidate_path, "mesh_nodes": candidate_meshes.size()})
        if candidate_meshes.is_empty():
            failures.append(candidate_path + ": candidate scene contains no meshes")
        candidate_holder.free()

    print("CANYON_DAE_IMPORT_SUMMARY=" + JSON.stringify({
        "godot_version": Engine.get_version_info(),
        "dae_files_found": files.size(),
        "dae_scenes_loaded": results.size(),
        "candidate_scenes": candidate_results,
        "failures": failures,
        "results": results
    }))
    quit(1 if not failures.is_empty() else 0)

func _inspect_scene(filename: String, scene_root: Node) -> Dictionary:
    var mesh_nodes: Array[MeshInstance3D] = []
    _collect_meshes(scene_root, mesh_nodes)
    var vertex_total := 0
    var triangle_total := 0
    var surface_total := 0
    var uv_surfaces := 0
    var normal_surfaces := 0
    var has_bounds := false
    var combined_bounds := AABB()

    for mesh_instance in mesh_nodes:
        var mesh := mesh_instance.mesh
        if mesh == null:
            continue
        for surface in range(mesh.get_surface_count()):
            var arrays := mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            if vertices != null:
                vertex_total += vertices.size()
                triangle_total += int(vertices.size() / 3)
            var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
            if uvs != null and not uvs.is_empty():
                uv_surfaces += 1
            var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
            if normals != null and not normals.is_empty():
                normal_surfaces += 1
            surface_total += 1
        var world_bounds: AABB = mesh.get_aabb() * mesh_instance.global_transform
        if not has_bounds:
            combined_bounds = world_bounds
            has_bounds = true
        else:
            combined_bounds = combined_bounds.merge(world_bounds)

    return {
        "file": filename,
        "mesh_nodes": mesh_nodes.size(),
        "surfaces": surface_total,
        "vertices": vertex_total,
        "triangles": triangle_total,
        "uv_surfaces": uv_surfaces,
        "normal_surfaces": normal_surfaces,
        "bounds_position": combined_bounds.position if has_bounds else Vector3.ZERO,
        "bounds_size": combined_bounds.size if has_bounds else Vector3.ZERO
    }

func _collect_meshes(node: Node, output: Array[MeshInstance3D]) -> void:
    if node is MeshInstance3D:
        output.append(node)
    for child in node.get_children():
        _collect_meshes(child, output)
