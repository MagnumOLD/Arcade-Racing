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
    if shared_environment == null or shared_environment_count != shared_environment_expected:
        failures.append("Expected " + str(shared_environment_expected) + " shared environment assets, found " + str(shared_environment_count))
    if shared_environment_instantiated != shared_environment_expected:
        failures.append("Builder instantiated " + str(shared_environment_instantiated) + " of " + str(shared_environment_expected) + " shared environment assets")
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
    if road_collision_count < 1:
        failures.append("A collision mesh generated from the actual road surface is missing")
    if road == null or road.find_child("*RoadSurfaceCollision", true, false) == null:
        failures.append("Road surface StaticBody3D is not present in the candidate scene")
    if counts["collisions"] < 1 or counts["bodies"] < 1:
        failures.append("Road/prop collision shapes were not generated")

    var result := {
        "scene_loaded": true,
        "json_props_expected": expected,
        "json_props_in_scene": prop_count,
        "visual_mesh_instances": counts["meshes"],
        "collision_shapes": counts["collisions"],
        "static_bodies": counts["bodies"],
        "road_surface_collision_shapes": road_collision_count,
        "road_node_present": road != null,
        "inferred_structures_expected": structures_expected,
        "inferred_structures_in_scene": structures_count,
        "shared_environment_expected": shared_environment_expected,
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


func _count_nodes(node: Node, counts: Dictionary) -> void:
    if node is MeshInstance3D:
        counts["meshes"] += 1
    elif node is CollisionShape3D:
        counts["collisions"] += 1
    elif node is StaticBody3D:
        counts["bodies"] += 1
    for child in node.get_children():
        _count_nodes(child, counts)
