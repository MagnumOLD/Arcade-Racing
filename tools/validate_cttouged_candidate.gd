extends SceneTree

const SCENE_PATH := "res://CTTOUGED_candidate.tscn"
const REPORT_PATH := "res://candidate-report.json"


func _initialize() -> void:
    call_deferred("_validate")


func _validate() -> void:
    if not FileAccess.file_exists(SCENE_PATH) or not FileAccess.file_exists(REPORT_PATH):
        push_error("Candidate scene or report is missing")
        quit(1)
        return

    var report = JSON.parse_string(FileAccess.get_file_as_string(REPORT_PATH))
    if not report is Dictionary:
        push_error("Candidate report is invalid")
        quit(1)
        return

    var packed := load(SCENE_PATH) as PackedScene
    if packed == null:
        push_error("Could not load CTTOUGED candidate PackedScene")
        quit(1)
        return

    var scene := packed.instantiate() as Node3D
    if scene == null:
        push_error("Candidate root is not Node3D")
        quit(1)
        return
    root.add_child(scene)
    await process_frame
    await physics_frame

    var props := scene.get_node_or_null("JSON_Placed_Props")
    var road := scene.get_node_or_null("CTTOUGED_Road")
    var structures := scene.get_node_or_null("Inferred_Bridge_And_Tunnels")
    var shared_environment := scene.get_node_or_null("Shared_Route_Environment")
    var lights := scene.get_node_or_null("Original_Point_Lights")
    var route_markers := scene.get_node_or_null("Route_Markers")
    var camera := scene.get_node_or_null("Preview_Camera")
    var counts := {"meshes": 0, "collisions": 0, "bodies": 0}
    _count_nodes(scene, counts)

    var expected := int(report.get("placements_expected", 0))
    var instantiated := int(report.get("placements_instantiated", 0))
    var structures_expected := int(report.get("inferred_structures_expected", 0))
    var structures_instantiated := int(report.get("inferred_structures_instantiated", 0))
    var structures_count := structures.get_child_count() if structures != null else 0
    var shared_environment_expected := int(report.get("shared_environment_expected", 0))
    var shared_environment_instantiated := int(report.get("shared_environment_instantiated", 0))
    var shared_environment_excluded := int(report.get("shared_environment_excluded", 0))
    var shared_environment_count := shared_environment.get_child_count() if shared_environment != null else 0
    var lights_expected := int(report.get("route_lights_expected", 0))
    var lights_instantiated := int(report.get("route_lights_instantiated", 0))
    var lights_count := lights.get_child_count() if lights != null else 0
    var route_markers_expected := int(report.get("route_markers_expected", 0))
    var route_markers_instantiated := int(report.get("route_markers_instantiated", 0))
    var route_markers_count := route_markers.get_child_count() if route_markers != null else 0
    var prop_count := props.get_child_count() if props != null else 0
    var failures: Array[String] = []

    if props == null or prop_count != expected:
        failures.append("Expected " + str(expected) + " JSON props, found " + str(prop_count))
    if road == null:
        failures.append("Road node missing")
    if structures == null or structures_count != structures_expected:
        failures.append("Expected " + str(structures_expected) + " inferred structures, found " + str(structures_count))
    if structures_instantiated != structures_expected:
        failures.append("Builder instantiated " + str(structures_instantiated) + " of " + str(structures_expected) + " inferred structures")
    if shared_environment == null or shared_environment_count != 0:
        failures.append("Unverified shared environment meshes must not be instantiated")
    if shared_environment_instantiated != 0 or shared_environment_excluded != shared_environment_expected:
        failures.append("Expected all " + str(shared_environment_expected) + " unverified shared environment meshes to be excluded")
    if lights == null or lights_count != lights_expected:
        failures.append("Expected " + str(lights_expected) + " original point lights, found " + str(lights_count))
    if lights_instantiated != lights_expected:
        failures.append("Builder instantiated " + str(lights_instantiated) + " of " + str(lights_expected) + " original point lights")
    if route_markers == null or route_markers_count != route_markers_expected:
        failures.append("Expected " + str(route_markers_expected) + " route markers, found " + str(route_markers_count))
    if route_markers_instantiated != route_markers_expected:
        failures.append("Builder instantiated " + str(route_markers_instantiated) + " of " + str(route_markers_expected) + " route markers")
    if scene.get_node_or_null("Route_Markers/RaceStart") == null or scene.get_node_or_null("Route_Markers/RaceFinish") == null:
        failures.append("RaceStart or RaceFinish marker missing")
    if camera == null:
        failures.append("Preview camera missing")
    if instantiated != expected:
        failures.append("Builder instantiated " + str(instantiated) + " of " + str(expected) + " placements")
    var missing_meshes: Array = report.get("missing_meshes", [])
    if not missing_meshes.is_empty():
        failures.append("Builder reported missing DAE meshes")
    if counts["meshes"] < expected:
        failures.append("Too few visual MeshInstance3D nodes: " + str(counts["meshes"]))
    var road_collision_count := int(report.get("road_surface_collision_shapes", 0))
    if road_collision_count != 1:
        failures.append("Expected exactly one drivable road collision shape, found " + str(road_collision_count))
    if road == null or _find_drivable_road_body(road) == null:
        failures.append("Original road Colmesh StaticBody3D is not marked as the drivable surface")
    if counts["collisions"] < 1 or counts["bodies"] < 1:
        failures.append("Road/prop collision shapes were not generated")

    var route_surface_report := _validate_route_surface_coverage(scene)
    if float(route_surface_report.get("coverage_ratio", 0.0)) < 0.95:
        failures.append("Route markers are not covered by the generated drivable road surface")

    var result := {
        "scene_loaded": true,
        "json_props_expected": expected,
        "json_props_in_scene": prop_count,
        "visual_mesh_instances": counts["meshes"],
        "collision_shapes": counts["collisions"],
        "static_bodies": counts["bodies"],
        "road_surface_collision_shapes": road_collision_count,
        "route_surface_coverage": route_surface_report,
        "road_node_present": road != null,
        "inferred_structures_expected": structures_expected,
        "inferred_structures_in_scene": structures_count,
        "shared_environment_expected": shared_environment_expected,
        "shared_environment_excluded": shared_environment_excluded,
        "shared_environment_in_scene": shared_environment_count,
        "original_point_lights_expected": lights_expected,
        "original_point_lights_in_scene": lights_count,
        "route_markers_expected": route_markers_expected,
        "route_markers_in_scene": route_markers_count,
        "preview_camera_present": camera != null,
        "failures": failures,
    }
    print("CTTOUGED_CANDIDATE_VALIDATION=" + JSON.stringify(result))
    var exit_code: int = 1 if not failures.is_empty() else 0
    scene.queue_free()
    await process_frame
    quit(exit_code)


func _find_drivable_road_body(road: Node) -> StaticBody3D:
    var bodies := road.find_children("*_StaticBody", "StaticBody3D", true, false)
    for value in bodies:
        var body := value as StaticBody3D
        if body != null and body.has_meta("is_drivable_surface") and bool(body.get_meta("is_drivable_surface")):
            return body
    return null

func _count_nodes(node: Node, counts: Dictionary) -> void:
    if node is MeshInstance3D:
        counts["meshes"] += 1
    elif node is CollisionShape3D:
        counts["collisions"] += 1
    elif node is StaticBody3D:
        counts["bodies"] += 1
    for child in node.get_children():
        _count_nodes(child, counts)


func _validate_route_surface_coverage(scene: Node3D) -> Dictionary:
    var audit_path := "res://reports/canyon-route-json-audit.json"
    if not FileAccess.file_exists(audit_path):
        return {"coverage_ratio": 0.0, "error": "Canyon route audit JSON is missing."}
    var audit = JSON.parse_string(FileAccess.get_file_as_string(audit_path))
    if not audit is Dictionary:
        return {"coverage_ratio": 0.0, "error": "Canyon route audit JSON is invalid."}

    var markers: Array[Dictionary] = []
    for placement in audit.get("route_placements", []):
        if placement is Dictionary and String(placement.get("shapeName", "")).to_upper().contains("CATSEYEORANGE"):
            markers.append(placement)
    var path_order: Array = audit.get("route_spawn_points", {}).get("catseye_path_order", [])
    if path_order.is_empty():
        return {"coverage_ratio": 0.0, "error": "Catseye route order is missing."}

    var space := scene.get_world_3d().direct_space_state
    var road_hits := 0
    var miss_indices: Array[int] = []
    var max_abs_vertical_offset_m := 0.0
    var offsets: Array[float] = []
    for marker_index_value in path_order:
        var marker_index := int(marker_index_value)
        if marker_index < 0 or marker_index >= markers.size():
            miss_indices.append(marker_index)
            continue
        var source_position: Array = markers[marker_index].get("position", [])
        if source_position.size() != 3:
            miss_indices.append(marker_index)
            continue
        var point := Vector3(
            float(source_position[0]),
            float(source_position[2]),
            -float(source_position[1])
        )
        var query := PhysicsRayQueryParameters3D.create(
            point + Vector3.UP * 30.0,
            point - Vector3.UP * 60.0
        )
        query.collision_mask = 1
        query.collide_with_bodies = true
        query.collide_with_areas = false
        var exclusions: Array[RID] = []
        var found_drivable_surface := false
        for _attempt in range(8):
            query.exclude = exclusions
            var hit := space.intersect_ray(query)
            if hit.is_empty():
                break
            var collider := hit.get("collider") as CollisionObject3D
            if collider == null:
                break
            if collider.has_meta("is_drivable_surface") and bool(collider.get_meta("is_drivable_surface")):
                var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
                var vertical_offset := point.y - hit_position.y
                offsets.append(vertical_offset)
                max_abs_vertical_offset_m = maxf(max_abs_vertical_offset_m, absf(vertical_offset))
                if absf(vertical_offset) <= 8.0:
                    found_drivable_surface = true
                break
            exclusions.append(collider.get_rid())
        if found_drivable_surface:
            road_hits += 1
        else:
            miss_indices.append(marker_index)

    var coverage_ratio := float(road_hits) / float(path_order.size())
    return {
        "route_marker_count": path_order.size(),
        "road_surface_hits": road_hits,
        "coverage_ratio": coverage_ratio,
        "max_abs_vertical_offset_m": max_abs_vertical_offset_m,
        "miss_indices": miss_indices.slice(0, 20),
    }
