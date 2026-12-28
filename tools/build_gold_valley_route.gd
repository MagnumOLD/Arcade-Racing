extends SceneTree

const DATA_PATH := "res://GoldValleyRun/GoldValleyRouteData.json"
const OUTPUT_PATH := "res://GoldValleyRun/GoldValleyRoute.tscn"

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var file := FileAccess.open(DATA_PATH, FileAccess.READ)
    if file == null:
        _fail("Could not open route data JSON.")
        return
    var parsed = JSON.parse_string(file.get_as_text())
    file.close()
    if not (parsed is Dictionary) or not parsed.has("points"):
        _fail("Route data JSON is invalid or has no points.")
        return

    var raw_points: Array = parsed["points"]
    if raw_points.size() < 100:
        _fail("Route has too few centreline points: %d" % raw_points.size())
        return

    var points: Array[Vector3] = []
    for item in raw_points:
        if not (item is Array) or item.size() != 3:
            _fail("Invalid route point entry.")
            return
        points.append(Vector3(float(item[0]), float(item[1]), float(item[2])))

    var route_root := Node3D.new()
    route_root.name = "GoldValleyRoute"
    route_root.set_meta("estimated_centerline_length_m", float(parsed["estimated_centerline_length_m"]))
    route_root.set_meta("official_reference_length_m", float(parsed["official_reference_length_m"]))
    route_root.set_meta("race_start_distance_m", float(parsed["race_start_distance_m"]))
    route_root.set_meta("race_length_m", float(parsed["race_length_m"]))
    route_root.set_meta("uniform_scale_candidate", float(parsed["uniform_scale_candidate_to_match_reference"]))
    route_root.set_meta("scale_candidate_applied", false)
    route_root.set_meta("extraction_method", str(parsed["extraction_method"]))

    var path := Path3D.new()
    path.name = "RoadCenterline"
    var curve := Curve3D.new()
    curve.bake_interval = 1.0
    for i in range(points.size()):
        var in_handle := Vector3.ZERO
        var out_handle := Vector3.ZERO
        if i > 0:
            in_handle = (points[i - 1] - points[i]) / 3.0
        if i < points.size() - 1:
            out_handle = (points[i + 1] - points[i]) / 3.0
        curve.add_point(points[i], in_handle, out_handle)
    path.curve = curve
    route_root.add_child(path)
    path.owner = route_root

    var markers_root := Node3D.new()
    markers_root.name = "Route_Markers"
    route_root.add_child(markers_root)
    markers_root.owner = route_root

    var start := Marker3D.new()
    start.name = "RaceStart"
    var race_start_index := clampi(int(parsed["race_start_index"]), 1, points.size() - 2)
    var start_position: Array = parsed["race_start_position"]
    start.position = Vector3(float(start_position[0]), float(start_position[1]), float(start_position[2]))
    var start_tangent := points[race_start_index + 1] - points[race_start_index - 1]
    start.rotation.y = atan2(-start_tangent.x, -start_tangent.z)
    markers_root.add_child(start)
    start.owner = route_root

    var finish := Marker3D.new()
    finish.name = "RaceFinish"
    finish.position = points[points.size() - 1]
    var finish_tangent := points[points.size() - 1] - points[points.size() - 2]
    finish.rotation.y = atan2(-finish_tangent.x, -finish_tangent.z)
    markers_root.add_child(finish)
    finish.owner = route_root

    var checkpoints_root := Node3D.new()
    checkpoints_root.name = "Checkpoints"
    markers_root.add_child(checkpoints_root)
    checkpoints_root.owner = route_root

    var checkpoint_data: Array = parsed.get("checkpoints", [])
    for checkpoint in checkpoint_data:
        var marker := Marker3D.new()
        marker.name = "Checkpoint_%02d" % int(checkpoint["id"])
        var p: Array = checkpoint["position"]
        marker.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
        marker.set_meta("distance_m", float(checkpoint["distance_m"]))
        var absolute_checkpoint_distance := float(parsed["race_start_distance_m"]) + float(checkpoint["distance_m"])
        var nearest_index := clampi(int(round(absolute_checkpoint_distance / float(parsed["sample_spacing_m"]))), 1, points.size() - 2)
        var checkpoint_tangent := points[nearest_index + 1] - points[nearest_index - 1]
        marker.rotation.y = atan2(-checkpoint_tangent.x, -checkpoint_tangent.z)
        checkpoints_root.add_child(marker)
        marker.owner = route_root

    var packed := PackedScene.new()
    var pack_error := packed.pack(route_root)
    if pack_error != OK:
        route_root.free()
        _fail("Could not pack route scene: %s" % pack_error)
        return
    var save_error := ResourceSaver.save(packed, OUTPUT_PATH)
    if save_error != OK:
        route_root.free()
        _fail("Could not save route scene: %s" % save_error)
        return

    var baked_length := curve.get_baked_length()
    print("GOLD_VALLEY_ROUTE_SCENE_PASS")
    print("GOLD_VALLEY_ROUTE_SCENE_POINTS=%d" % points.size())
    print("GOLD_VALLEY_ROUTE_SCENE_CHECKPOINTS=%d" % checkpoint_data.size())
    print("GOLD_VALLEY_ROUTE_SCENE_START_HEIGHT_OFFSET_M=%.2f" % float(parsed["race_start_height_offset_m"]))
    print("GOLD_VALLEY_ROUTE_SCENE_BAKED_LENGTH_M=%.2f" % baked_length)
    print("GOLD_VALLEY_ROUTE_SCENE_PATH=%s" % OUTPUT_PATH)
    route_root.free()
    quit(0)

func _fail(message: String) -> void:
    push_error(message)
    print("GOLD_VALLEY_ROUTE_SCENE_FAIL")
    quit(1)
