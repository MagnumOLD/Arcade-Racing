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
    var environment := scene.get_node_or_null("Original_Canyon_Environment")
    var terrain_group := environment.get_node_or_null("TN") if environment != null else null
    var lights := scene.get_node_or_null("Original_Point_Lights")
    var route_markers := scene.get_node_or_null("Route_Markers")
    var camera := scene.get_node_or_null("Preview_Camera")
    var procedural_ground := scene.get_node_or_null("Canyon03_Procedural_Ground_Patches") as MeshInstance3D
    var procedural_ground_body := scene.get_node_or_null("Canyon03_ProceduralGround_StaticBody") as StaticBody3D
    var counts := {"meshes": 0, "collisions": 0, "bodies": 0}
    _count_nodes(scene, counts)

    var expected := int(report.get("placements_expected", 0))
    var instantiated := int(report.get("placements_instantiated", 0))
    var legacy_sign_placements_replaced := int(report.get("legacy_sign_placements_replaced", 0))
    var original_structures_expected := int(report.get("original_structures_expected", 0))
    var original_structures_instantiated := int(report.get("original_structures_instantiated", 0))
    var shared_environment_expected := int(report.get("shared_environment_expected", 0))
    var shared_environment_instantiated := int(report.get("shared_environment_instantiated", 0))
    var shared_environment_excluded := int(report.get("shared_environment_excluded", 0))
    var original_environment_groups_expected := int(report.get("original_environment_groups_expected", 0))
    var original_environment_groups_instantiated := int(report.get("original_environment_groups_instantiated", 0))
    var original_environment_mesh_instances := int(report.get("original_environment_mesh_instances", 0))
    var original_environment_collision_bodies := int(report.get("original_environment_collision_bodies", 0))
    var original_environment_collision_triangles := int(report.get("original_environment_collision_triangles", 0))
    var procedural_ground_triangles := int(report.get("procedural_ground_triangles", 0))
    var procedural_ground_collision_shapes := int(report.get("procedural_ground_collision_shapes", 0))
    var original_environment_collision_bodies_found := environment.find_children("*_StaticBody", "StaticBody3D", true, false).size() if environment != null else 0
    var expected_environment_group_mesh_counts: Dictionary = {
        "TN": 1552,
        "XTu": 1839,
        "XSs": 154,
        "XSu": 3,
        "XWs": 179,
        "XWu": 1435,
        "RoadMarkings": 19
    }
    var actual_environment_group_mesh_counts: Dictionary = {}
    var environment_offset := Vector3(0.0, 148.0, 0.0)
    var environment_offset_valid := environment != null
    if environment != null:
        for group_name in expected_environment_group_mesh_counts.keys():
            var group_instance := environment.get_node_or_null(String(group_name)) as Node3D
            if group_instance == null:
                actual_environment_group_mesh_counts[group_name] = 0
                environment_offset_valid = false
                continue
            var group_mesh_nodes := group_instance.find_children("*", "MeshInstance3D", true, false)
            actual_environment_group_mesh_counts[group_name] = group_mesh_nodes.size()
            if absf(group_instance.position.x - environment_offset.x) > 0.001 or absf(group_instance.position.y - environment_offset.y) > 0.001 or absf(group_instance.position.z - environment_offset.z) > 0.001:
                environment_offset_valid = false
    var lights_expected := int(report.get("route_lights_expected", 0))
    var lights_instantiated := int(report.get("route_lights_instantiated", 0))
    var lights_count := lights.get_child_count() if lights != null else 0
    var route_markers_expected := int(report.get("route_markers_expected", 0))
    var route_markers_instantiated := int(report.get("route_markers_instantiated", 0))
    var route_markers_count := route_markers.get_child_count() if route_markers != null else 0
    var prop_count := props.get_child_count() if props != null else 0
    var failures: Array[String] = []

    if props == null or prop_count + legacy_sign_placements_replaced != expected:
        failures.append("Expected " + str(expected) + " total props including legacy sign replacements, found " + str(prop_count) + " JSON props + " + str(legacy_sign_placements_replaced) + " legacy signs")
    if legacy_sign_placements_replaced != 157:
        failures.append("Expected 157 JSON sign placements to be replaced by original XSs/XSu COLLADA groups, found " + str(legacy_sign_placements_replaced))
    if road == null:
        failures.append("Road node missing")
    if environment == null or environment.get_child_count() != original_environment_groups_expected:
        failures.append("Original Canyon_03 environment root/groups are missing")
    if original_environment_groups_instantiated != original_environment_groups_expected or original_environment_groups_expected != 7:
        failures.append("Expected seven original Canyon_03 environment groups, found " + str(original_environment_groups_instantiated))
    if shared_environment_expected != 11 or shared_environment_instantiated != shared_environment_expected or shared_environment_excluded != 0:
        failures.append("Expected all 11 original shared environment asset families to be recovered from TN COLLADA scene")
    if original_structures_expected != 4 or original_structures_instantiated != original_structures_expected:
        failures.append("Expected the original bridge, two tunnels and waterfall to replace four inferred structures")
    if not environment_offset_valid:
        failures.append("Original Canyon_03 groups do not use the registered Godot offset (0, 148, 0)")
    var report_group_mesh_counts: Dictionary = report.get("original_environment_group_mesh_counts", {})
    for group_name in expected_environment_group_mesh_counts.keys():
        var expected_count := int(expected_environment_group_mesh_counts[group_name])
        var actual_count := int(actual_environment_group_mesh_counts.get(group_name, 0))
        var reported_count := int(report_group_mesh_counts.get(group_name, -1))
        if actual_count != expected_count or reported_count != expected_count:
            failures.append("Original environment group " + String(group_name) + " mesh count mismatch: " + str(actual_count))
    if original_environment_mesh_instances != 5181:
        failures.append("Expected 5,181 original environment mesh instances including 157 legacy signs, found " + str(original_environment_mesh_instances))
    if original_environment_collision_bodies != 3 or original_environment_collision_bodies_found != 3:
        failures.append("Expected three combined static collision bodies for TN, XWs and XWu")
    if original_environment_collision_triangles <= 0:
        failures.append("Original environment collision geometry is empty")
    if procedural_ground == null or procedural_ground.mesh == null or procedural_ground.mesh.get_surface_count() == 0:
        failures.append("Procedural Canyon_03 ground mesh is missing")
    if procedural_ground_body == null or procedural_ground_body.collision_layer != 2 or procedural_ground_body.get_node_or_null("CollisionShape") == null:
        failures.append("Procedural ground collision is missing or not on scenery layer 2")
    if procedural_ground_triangles <= 0 or procedural_ground_collision_shapes != 1:
        failures.append("Procedural ground report has no valid mesh/collision triangle data")
    if scene.get_node_or_null("Shared_Route_Environment") != null or scene.get_node_or_null("Inferred_Bridge_And_Tunnels") != null:
        failures.append("Obsolete guessed environment nodes remain in the candidate scene")

    var required_asset_names: Array[String] = [
        "lookout_01", "ramp_01", "rock_01", "rock_02", "rock_03",
        "stump_01", "stump_02", "stump_03", "stump_06", "terrain_06", "terrain_07"
    ]
    for asset_name in required_asset_names:
        if terrain_group == null or not _contains_node_name(terrain_group, asset_name):
            failures.append("Recovered TN scene is missing " + asset_name)
    for structure_name in ["bridgea", "tunnela", "tunnelb", "waterfall"]:
        if terrain_group == null or not _contains_node_name(terrain_group, structure_name):
            failures.append("Recovered TN scene is missing structure " + structure_name)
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
    if instantiated + legacy_sign_placements_replaced != expected:
        failures.append("Builder accounted for " + str(instantiated + legacy_sign_placements_replaced) + " of " + str(expected) + " placements")
    var missing_meshes: Array = report.get("missing_meshes", [])
    if not missing_meshes.is_empty():
        failures.append("Builder reported missing DAE meshes")
    if counts["meshes"] != int(report.get("visual_mesh_instances", 0)):
        failures.append("Visual MeshInstance3D count differs from candidate report: " + str(counts["meshes"]))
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
    if not bool(route_surface_report.get("road_vertical_registration_valid", false)):
        failures.append("Road vertical registration to original Canyon_03 catseye markers is missing or outside tolerance")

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
        "original_structures_expected": original_structures_expected,
        "original_structures_recovered": original_structures_instantiated,
        "shared_environment_expected": shared_environment_expected,
        "shared_environment_recovered": shared_environment_instantiated,
        "shared_environment_excluded": shared_environment_excluded,
        "original_environment_groups_expected": original_environment_groups_expected,
        "original_environment_groups_in_scene": original_environment_groups_instantiated,
        "original_environment_mesh_instances": original_environment_mesh_instances,
        "original_environment_group_mesh_counts": actual_environment_group_mesh_counts,
        "original_environment_collision_bodies_expected": original_environment_collision_bodies,
        "original_environment_collision_bodies_in_scene": original_environment_collision_bodies_found,
        "original_environment_collision_triangles": original_environment_collision_triangles,
        "procedural_ground_mesh_present": procedural_ground != null and procedural_ground.mesh != null,
        "procedural_ground_triangles": procedural_ground_triangles,
        "procedural_ground_collision_present": procedural_ground_body != null and procedural_ground_body.get_node_or_null("CollisionShape") != null,
        "original_environment_offset_valid": environment_offset_valid,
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

func _contains_node_name(node: Node, needle: String) -> bool:
    if node.name.to_lower().contains(needle.to_lower()):
        return true
    for child in node.get_children():
        if _contains_node_name(child, needle):
            return true
    return false


func _count_nodes(node: Node, counts: Dictionary) -> void:
    if node is MeshInstance3D and node.visible:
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

    var road_vertical_registration: Dictionary = audit.get("road_vertical_registration", {})
    var registration_p95 := float(road_vertical_registration.get("residual_p95_abs_m", 999.0))
    var registration_max := float(road_vertical_registration.get("residual_max_abs_m", 999.0))
    var registration_valid := (
        String(road_vertical_registration.get("status", "")) == "registered"
        and int(road_vertical_registration.get("markers_matched", 0)) >= 142
        and registration_p95 <= 1.0
        and registration_max <= 1.5
    )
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
                # Current JSON catseye origins are about 2 m above the
                # original scene markers. The independent road registration
                # below validates actual surface height against the legacy markers.
                if absf(vertical_offset) <= 3.0:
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
        "road_vertical_registration": road_vertical_registration,
        "road_vertical_registration_valid": registration_valid,
        "miss_indices": miss_indices.slice(0, 20),
    }
