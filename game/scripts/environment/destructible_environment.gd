extends Node

const PROP_SCRIPT := preload("res://game/scripts/environment/destructible_prop.gd")
const SIGN_JOIN_DISTANCE := 0.05
const FENCE_CELL_SIZE := 5.0
const POSITION_QUANTIZATION := 10000.0
const COLLISION_MATCH_CELL_SIZE := 0.1
const COLLISION_MATCH_DISTANCE_SQUARED := 0.01
const COLLISION_PATCH_CELL_SIZE := 0.5
const COLLISION_SURFACE_THICKNESS := 0.012


func build(track_root: Node3D) -> Dictionary:
    var environment_root := track_root.get_node_or_null("GoldValleyEnvironment") as Node3D
    if environment_root == null:
        push_warning("Gold Valley destructibles: environment root was not found.")
        return {"signs": 0, "fence_sections": 0}

    var signs_root := environment_root.get_node_or_null("gvr_signs_07") as Node3D
    var fence_root := environment_root.get_node_or_null("gvr_metal_fence_03") as Node3D
    if signs_root == null or fence_root == null:
        push_warning("Gold Valley destructibles: one or both source GLB instances are missing.")
        return {"signs": 0, "fence_sections": 0}

    var sign_data := _collect_triangles(signs_root)
    var sign_groups := _cluster_sign_triangles(sign_data)
    var sign_index := 0
    for group in sign_groups:
        _create_prop(track_root, sign_data["surfaces"], group, &"sign", sign_index)
        sign_index += 1

    var fence_data := _collect_triangles(fence_root)
    var collision_triangles_removed := _remove_static_prop_collision(track_root, sign_data, fence_data)
    var fence_groups := _partition_fence_triangles(fence_data["triangles"])
    var fence_index := 0
    for group in fence_groups:
        _create_prop(track_root, fence_data["surfaces"], group, &"fence", fence_index)
        fence_index += 1

    signs_root.visible = false
    fence_root.visible = false

    var report := {
        "signs": sign_index,
        "fence_sections": fence_index,
        "source_sign_triangles": sign_data["triangles"].size(),
        "source_fence_triangles": fence_data["triangles"].size(),
        "collision_triangles_removed": collision_triangles_removed,
    }
    set_meta("build_report", report)
    print("GOLD_VALLEY_DESTRUCTIBLES_BUILT=" + JSON.stringify(report))
    return report


func _collect_triangles(source_root: Node3D) -> Dictionary:
    var surfaces: Array[Dictionary] = []
    var triangles: Array[Dictionary] = []
    var mesh_nodes := source_root.find_children("*", "MeshInstance3D", true, false)

    for node in mesh_nodes:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance == null or mesh_instance.mesh == null:
            continue
        var source_mesh := mesh_instance.mesh
        var transform := mesh_instance.global_transform

        for surface_index in range(source_mesh.get_surface_count()):
            var arrays: Array = source_mesh.surface_get_arrays(surface_index)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
            if vertices.is_empty():
                continue
            if indices.is_empty():
                for vertex_index in range(vertices.size()):
                    indices.append(vertex_index)

            var surface_id := surfaces.size()
            surfaces.append({
                "mesh": source_mesh,
                "mesh_instance": mesh_instance,
                "surface_index": surface_index,
                "arrays": arrays,
                "transform": transform,
                "material": source_mesh.surface_get_material(surface_index),
            })

            for index in range(0, indices.size() - 2, 3):
                var triangle_indices := PackedInt32Array([
                    indices[index],
                    indices[index + 1],
                    indices[index + 2],
                ])
                var points := PackedVector3Array([
                    transform * vertices[triangle_indices[0]],
                    transform * vertices[triangle_indices[1]],
                    transform * vertices[triangle_indices[2]],
                ])
                triangles.append({
                    "surface_id": surface_id,
                    "indices": triangle_indices,
                    "points": points,
                })

    return {"surfaces": surfaces, "triangles": triangles}


func _remove_static_prop_collision(track_root: Node3D, sign_data: Dictionary, fence_data: Dictionary) -> int:
    var road_body := track_root.get_node_or_null("RoadSurface_StaticBody") as StaticBody3D
    if road_body == null:
        push_warning("Gold Valley destructibles: static collision body was not found.")
        return 0

    var target_grid: Dictionary = {}
    var target_exact: Dictionary = {}
    for data in [sign_data, fence_data]:
        for triangle in data["triangles"]:
            for point in triangle["points"]:
                var exact_key := _position_key(point)
                if target_exact.has(exact_key):
                    continue
                target_exact[exact_key] = true
                var cell := _collision_grid_cell(point)
                if not target_grid.has(cell):
                    target_grid[cell] = []
                target_grid[cell].append(point)

    var removed_triangles := 0
    var collision_shapes := road_body.find_children("*", "CollisionShape3D", true, false)
    for node in collision_shapes:
        var collision := node as CollisionShape3D
        if collision == null or not collision.shape is ConcavePolygonShape3D:
            continue

        var source_shape := collision.shape as ConcavePolygonShape3D
        var source_data: PackedVector3Array = source_shape.data
        if source_data.size() < 3:
            continue

        var filtered_data := PackedVector3Array()
        var shape_transform := collision.global_transform
        for vertex_index in range(0, source_data.size() - 2, 3):
            var p0 := shape_transform * source_data[vertex_index]
            var p1 := shape_transform * source_data[vertex_index + 1]
            var p2 := shape_transform * source_data[vertex_index + 2]
            var belongs_to_prop := (
                _is_target_vertex(p0, target_grid, target_exact)
                and _is_target_vertex(p1, target_grid, target_exact)
                and _is_target_vertex(p2, target_grid, target_exact)
            )
            if belongs_to_prop:
                removed_triangles += 1
            else:
                filtered_data.append(source_data[vertex_index])
                filtered_data.append(source_data[vertex_index + 1])
                filtered_data.append(source_data[vertex_index + 2])

        if filtered_data.size() != source_data.size():
            var filtered_shape := source_shape.duplicate() as ConcavePolygonShape3D
            filtered_shape.data = filtered_data
            collision.shape = filtered_shape

    if removed_triangles == 0:
        push_warning("Gold Valley destructibles: no matching static prop collision triangles were removed.")
    return removed_triangles


func _collision_grid_cell(point: Vector3) -> Vector3i:
    return Vector3i(
        floori(point.x / COLLISION_MATCH_CELL_SIZE),
        floori(point.y / COLLISION_MATCH_CELL_SIZE),
        floori(point.z / COLLISION_MATCH_CELL_SIZE)
    )


func _is_target_vertex(point: Vector3, target_grid: Dictionary, target_exact: Dictionary) -> bool:
    if target_exact.has(_position_key(point)):
        return true
    var cell := _collision_grid_cell(point)
    for x in range(-1, 2):
        for y in range(-1, 2):
            for z in range(-1, 2):
                var bucket: Array = target_grid.get(cell + Vector3i(x, y, z), [])
                for target_point in bucket:
                    if point.distance_squared_to(target_point) <= COLLISION_MATCH_DISTANCE_SQUARED:
                        return true
    return false


func _position_key(point: Vector3) -> Vector3i:
    return Vector3i(
        roundi(point.x * 1000.0),
        roundi(point.y * 1000.0),
        roundi(point.z * 1000.0)
    )

func _cluster_sign_triangles(data: Dictionary) -> Array:
    var triangles: Array = data["triangles"]
    var triangle_count := triangles.size()
    var parents: Array[int] = []
    parents.resize(triangle_count)
    for index in range(triangle_count):
        parents[index] = index

    var vertex_owners: Dictionary = {}
    for triangle_index in range(triangle_count):
        var triangle: Dictionary = triangles[triangle_index]
        var surface_id: int = triangle["surface_id"]
        var points: PackedVector3Array = triangle["points"]
        for point in points:
            var quantized := Vector3i(
                roundi(point.x * POSITION_QUANTIZATION),
                roundi(point.y * POSITION_QUANTIZATION),
                roundi(point.z * POSITION_QUANTIZATION)
            )
            var key := str(surface_id) + ":" + str(quantized)
            if vertex_owners.has(key):
                _union(parents, triangle_index, int(vertex_owners[key]))
            else:
                vertex_owners[key] = triangle_index

    var components: Array[Dictionary] = []
    var component_lookup: Dictionary = {}
    for triangle_index in range(triangle_count):
        var component_root := _find_root(parents, triangle_index)
        if not component_lookup.has(component_root):
            component_lookup[component_root] = components.size()
            components.append({
                "triangles": [],
                "minimum": Vector3(INF, INF, INF),
                "maximum": Vector3(-INF, -INF, -INF),
            })
        var component_index: int = component_lookup[component_root]
        var component: Dictionary = components[component_index]
        component["triangles"].append(triangles[triangle_index])
        for point in triangles[triangle_index]["points"]:
            component["minimum"] = component["minimum"].min(point)
            component["maximum"] = component["maximum"].max(point)
        components[component_index] = component

    var component_parents: Array[int] = []
    component_parents.resize(components.size())
    for index in range(components.size()):
        component_parents[index] = index

    for first in range(components.size()):
        var first_component: Dictionary = components[first]
        var first_minimum: Vector3 = first_component["minimum"]
        var first_maximum: Vector3 = first_component["maximum"]
        for second in range(first + 1, components.size()):
            var second_component: Dictionary = components[second]
            var second_minimum: Vector3 = second_component["minimum"]
            var second_maximum: Vector3 = second_component["maximum"]
            var gap := Vector3(
                maxf(0.0, maxf(first_minimum.x - second_maximum.x, second_minimum.x - first_maximum.x)),
                maxf(0.0, maxf(first_minimum.y - second_maximum.y, second_minimum.y - first_maximum.y)),
                maxf(0.0, maxf(first_minimum.z - second_maximum.z, second_minimum.z - first_maximum.z))
            )
            if gap.length_squared() <= SIGN_JOIN_DISTANCE * SIGN_JOIN_DISTANCE:
                _union(component_parents, first, second)

    var grouped: Dictionary = {}
    for component_index in range(components.size()):
        var group_root := _find_root(component_parents, component_index)
        if not grouped.has(group_root):
            grouped[group_root] = []
        grouped[group_root].append_array(components[component_index]["triangles"])
    return grouped.values()


func _partition_fence_triangles(triangles: Array) -> Array:
    var cells: Dictionary = {}
    for triangle in triangles:
        var points: PackedVector3Array = triangle["points"]
        var centroid := (points[0] + points[1] + points[2]) / 3.0
        var cell := Vector3i(
            floori(centroid.x / FENCE_CELL_SIZE),
            floori(centroid.y / FENCE_CELL_SIZE),
            floori(centroid.z / FENCE_CELL_SIZE)
        )
        if not cells.has(cell):
            cells[cell] = []
        cells[cell].append(triangle)
    return cells.values()


func _create_prop(
    track_root: Node3D,
    surfaces: Array,
    triangles: Array,
    kind: StringName,
    index: int
) -> void:
    if triangles.is_empty():
        return

    var minimum := Vector3(INF, INF, INF)
    var maximum := Vector3(-INF, -INF, -INF)
    var surface_ids: Dictionary = {}
    for triangle in triangles:
        surface_ids[triangle["surface_id"]] = true
        for point in triangle["points"]:
            minimum = minimum.min(point)
            maximum = maximum.max(point)
    var center := (minimum + maximum) * 0.5

    var generated_mesh := ArrayMesh.new()
    for surface_id_variant in surface_ids.keys():
        var surface_id := int(surface_id_variant)
        var source: Dictionary = surfaces[surface_id]
        var source_arrays: Array = source["arrays"]
        var source_vertices: PackedVector3Array = source_arrays[Mesh.ARRAY_VERTEX]
        var source_normals := PackedVector3Array()
        var source_uvs := PackedVector2Array()
        var source_tangents := PackedFloat32Array()
        var source_colors := PackedColorArray()
        var normals_variant: Variant = source_arrays[Mesh.ARRAY_NORMAL]
        var uvs_variant: Variant = source_arrays[Mesh.ARRAY_TEX_UV]
        var tangents_variant: Variant = source_arrays[Mesh.ARRAY_TANGENT]
        var colors_variant: Variant = source_arrays[Mesh.ARRAY_COLOR]
        if normals_variant is PackedVector3Array:
            source_normals = normals_variant
        if uvs_variant is PackedVector2Array:
            source_uvs = uvs_variant
        if tangents_variant is PackedFloat32Array:
            source_tangents = tangents_variant
        if colors_variant is PackedColorArray:
            source_colors = colors_variant
        var transform: Transform3D = source["transform"]

        var output_vertices := PackedVector3Array()
        var output_normals := PackedVector3Array()
        var output_uvs := PackedVector2Array()
        var output_tangents := PackedFloat32Array()
        var output_colors := PackedColorArray()

        for triangle in triangles:
            if int(triangle["surface_id"]) != surface_id:
                continue
            var triangle_indices: PackedInt32Array = triangle["indices"]
            for vertex_index in triangle_indices:
                output_vertices.append(transform * source_vertices[vertex_index] - center)
                if source_normals.size() == source_vertices.size():
                    var normal := (transform.basis.inverse().transposed() * source_normals[vertex_index]).normalized()
                    output_normals.append(normal)
                if source_uvs.size() == source_vertices.size():
                    output_uvs.append(source_uvs[vertex_index])
                if source_colors.size() == source_vertices.size():
                    output_colors.append(source_colors[vertex_index])
                if source_tangents.size() == source_vertices.size() * 4:
                    var tangent_index := vertex_index * 4
                    var tangent := Vector3(
                        source_tangents[tangent_index],
                        source_tangents[tangent_index + 1],
                        source_tangents[tangent_index + 2]
                    )
                    tangent = (transform.basis * tangent).normalized()
                    output_tangents.append(tangent.x)
                    output_tangents.append(tangent.y)
                    output_tangents.append(tangent.z)
                    output_tangents.append(source_tangents[tangent_index + 3])

        if output_vertices.is_empty():
            continue
        var output_arrays: Array = []
        output_arrays.resize(Mesh.ARRAY_MAX)
        output_arrays[Mesh.ARRAY_VERTEX] = output_vertices
        if output_normals.size() == output_vertices.size():
            output_arrays[Mesh.ARRAY_NORMAL] = output_normals
        if output_uvs.size() == output_vertices.size():
            output_arrays[Mesh.ARRAY_TEX_UV] = output_uvs
        if output_colors.size() == output_vertices.size():
            output_arrays[Mesh.ARRAY_COLOR] = output_colors
        if output_tangents.size() == output_vertices.size() * 4:
            output_arrays[Mesh.ARRAY_TANGENT] = output_tangents

        generated_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output_arrays)
        var generated_surface_index := generated_mesh.get_surface_count() - 1
        var material: Material = source["material"]
        if material != null:
            generated_mesh.surface_set_material(generated_surface_index, material)

    if generated_mesh.get_surface_count() == 0:
        return

    var prop := RigidBody3D.new()
    prop.name = "%s_%04d" % [String(kind), index]
    prop.set_script(PROP_SCRIPT)
    prop.set("prop_kind", kind)
    prop.set("minimum_impact_speed_mps", 0.7 if kind == &"sign" else 0.9)
    prop.set("impulse_scale", 1.0 if kind == &"sign" else 0.95)
    prop.set("upward_impulse_scale", 0.11 if kind == &"sign" else 0.09)
    prop.mass = 0.6 if kind == &"sign" else 2.0
    prop.linear_damp = 0.04
    prop.angular_damp = 0.08
    prop.can_sleep = true
    prop.continuous_cd = true
    prop.collision_layer = 8
    prop.collision_mask = 5
    prop.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
    prop.freeze = true
    prop.sleeping = true
    track_root.add_child(prop)
    prop.global_position = center

    var visual := MeshInstance3D.new()
    visual.name = "PropVisual"
    visual.mesh = generated_mesh
    prop.add_child(visual)

    _create_collision_patches(prop, triangles, center)


func _create_collision_patches(prop: RigidBody3D, triangles: Array, center: Vector3) -> void:
    var patches: Dictionary = {}
    for triangle in triangles:
        var world_points: PackedVector3Array = triangle["points"]
        var normal := (world_points[1] - world_points[0]).cross(world_points[2] - world_points[0]).normalized()
        if normal.length_squared() < 0.5:
            continue
        var centroid := (world_points[0] + world_points[1] + world_points[2]) / 3.0
        var cell := Vector3i(
            floori(centroid.x / COLLISION_PATCH_CELL_SIZE),
            floori(centroid.y / COLLISION_PATCH_CELL_SIZE),
            floori(centroid.z / COLLISION_PATCH_CELL_SIZE)
        )
        if not patches.has(cell):
            patches[cell] = {"points": PackedVector3Array(), "lookup": {}}
        var patch: Dictionary = patches[cell]
        var patch_points: PackedVector3Array = patch["points"]
        var lookup: Dictionary = patch["lookup"]
        for world_point in world_points:
            var local_point: Vector3 = world_point - center
            for side in [-1.0, 1.0]:
                var expanded_point: Vector3 = local_point + normal * COLLISION_SURFACE_THICKNESS * float(side)
                var key := Vector3i(
                    roundi(expanded_point.x * POSITION_QUANTIZATION),
                    roundi(expanded_point.y * POSITION_QUANTIZATION),
                    roundi(expanded_point.z * POSITION_QUANTIZATION)
                )
                if not lookup.has(key):
                    lookup[key] = true
                    patch_points.append(expanded_point)
        patch["points"] = patch_points
        patch["lookup"] = lookup
        patches[cell] = patch

    var patch_index := 0
    for patch_variant in patches.values():
        var patch: Dictionary = patch_variant
        var points: PackedVector3Array = patch["points"]
        if points.size() < 4:
            continue
        var shape := ConvexPolygonShape3D.new()
        shape.points = points
        shape.margin = 0.01
        var collision := CollisionShape3D.new()
        collision.name = "PropCollision_%03d" % patch_index
        collision.shape = shape
        prop.add_child(collision)
        patch_index += 1
    if patch_index == 0:
        push_warning("Gold Valley destructibles: no valid convex collision patches were generated for " + prop.name)


func _find_root(parents: Array[int], index: int) -> int:
    var current := index
    while parents[current] != current:
        parents[current] = parents[parents[current]]
        current = parents[current]
    return current


func _union(parents: Array[int], first: int, second: int) -> void:
    var first_root := _find_root(parents, first)
    var second_root := _find_root(parents, second)
    if first_root != second_root:
        parents[second_root] = first_root
