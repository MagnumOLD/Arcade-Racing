extends SceneTree

const TRACK_SCENE := "res://GoldValleyRun/GoldValleyRaceTrack.tscn"
const ROUTE_DATA := "res://GoldValleyRun/GoldValleyRouteData.json"

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var data_file := FileAccess.open(ROUTE_DATA, FileAccess.READ)
    if data_file == null:
        _fail("Could not read route data.")
        return
    var data = JSON.parse_string(data_file.get_as_text())
    data_file.close()
    if not (data is Dictionary):
        _fail("Route data JSON is invalid.")
        return

    var track_packed := load(TRACK_SCENE) as PackedScene
    if track_packed == null:
        _fail("Could not load generated Gold Valley race track.")
        return
    var track := track_packed.instantiate() as Node3D
    if track == null or track.name != "GoldValleyRun":
        _fail("Composite track root is not the expected GoldValleyRun Node3D.")
        return

    var path := track.get_node_or_null("RoadCenterline") as Path3D
    var markers_root := track.get_node_or_null("Route_Markers") as Node3D
    var start := markers_root.get_node_or_null("RaceStart") as Marker3D if markers_root != null else null
    var finish := markers_root.get_node_or_null("RaceFinish") as Marker3D if markers_root != null else null
    var checkpoints := markers_root.get_node_or_null("Checkpoints") as Node3D if markers_root != null else null
    var collision_body := track.get_node_or_null("RoadSurface_StaticBody") as StaticBody3D

    if path == null or path.curve == null:
        _fail("Composite track has no Path3D/Curve3D.")
        return
    if markers_root == null or start == null or finish == null or checkpoints == null:
        _fail("Composite track is missing Route_Markers, start, finish or checkpoints.")
        return
    if collision_body == null or collision_body.get_child_count() != 22:
        _fail("Composite track is missing its 22-shape RoadSurface_StaticBody.")
        return
    if collision_body.collision_layer != 1:
        _fail("Road collision body is not on collision layer 1.")
        return
    var first_shape := collision_body.get_node_or_null("CollisionShape") as CollisionShape3D
    if first_shape == null or not (first_shape.shape is ConcavePolygonShape3D):
        _fail("Composite track first collision child does not match the game loader contract.")
        return
    if not (first_shape.shape as ConcavePolygonShape3D).backface_collision:
        _fail("Road collision back-face collision is disabled.")
        return

    var expected_length := float(data["estimated_centerline_length_m"])
    var baked_length := path.curve.get_baked_length()
    if absf(baked_length - expected_length) > expected_length * 0.02:
        _fail("Baked route length %.2f differs from source estimate %.2f." % [baked_length, expected_length])
        return
    if path.curve.get_point_count() != data["points"].size():
        _fail("Curve point count does not match route data.")
        return
    var expected_start: Array = data["race_start_position"]
    var expected_finish: Array = data["finish_position"]
    var expected_start_position := Vector3(float(expected_start[0]), float(expected_start[1]), float(expected_start[2]))
    var expected_finish_position := Vector3(float(expected_finish[0]), float(expected_finish[1]), float(expected_finish[2]))
    if start.position.distance_to(expected_start_position) > 0.01:
        _fail("RaceStart marker does not match the collision-backed start position.")
        return
    if finish.position.distance_to(expected_finish_position) > 0.01:
        _fail("RaceFinish marker does not match the route finish position.")
        return
    if checkpoints.get_child_count() != int(data["checkpoint_count"]):
        _fail("Checkpoint count does not match route data.")
        return

    root.add_child(track)
    await physics_frame
    var world := track.get_world_3d()
    if world == null:
        _fail("Could not create a 3D physics world for collision validation.")
        track.queue_free()
        return
    var space := world.direct_space_state
    var start_query := PhysicsRayQueryParameters3D.create(start.global_position + Vector3.UP * 15.0, start.global_position - Vector3.UP * 15.0, 1)
    var start_hit := space.intersect_ray(start_query)
    if start_hit.is_empty():
        _fail("RaceStart marker is not over road collision.")
        track.queue_free()
        return
    var start_height_error := absf(float(start_hit["position"].y) - start.global_position.y)
    if start_height_error > 1.5:
        _fail("RaceStart collision height mismatch %.2fm." % start_height_error)
        track.queue_free()
        return
    print("GOLD_VALLEY_RACE_START_COLLISION_ERROR_M=%.3f" % start_height_error)

    var finish_query := PhysicsRayQueryParameters3D.create(finish.global_position + Vector3.UP * 15.0, finish.global_position - Vector3.UP * 15.0, 1)
    var finish_hit := space.intersect_ray(finish_query)
    if finish_hit.is_empty():
        _fail("RaceFinish marker is not over road collision.")
        track.queue_free()
        return
    var finish_height_error := absf(float(finish_hit["position"].y) - finish.global_position.y)
    if finish_height_error > 1.5:
        _fail("RaceFinish collision height mismatch %.2fm." % finish_height_error)
        track.queue_free()
        return
    print("GOLD_VALLEY_RACE_FINISH_COLLISION_ERROR_M=%.3f" % finish_height_error)

    var route_points: Array = data["points"]
    var early_start_indices := [0, 1, 2, 5, 10, 20, 30, 50, 75, 100]
    var first_valid_start_index := -1
    for sample_index in early_start_indices:
        if sample_index >= route_points.size():
            continue
        var early_point: Array = route_points[sample_index]
        var early_position := Vector3(float(early_point[0]), float(early_point[1]), float(early_point[2]))
        var early_query := PhysicsRayQueryParameters3D.create(early_position + Vector3.UP * 15.0, early_position - Vector3.UP * 15.0, 1)
        var early_hit := space.intersect_ray(early_query)
        if early_hit.is_empty():
            print("GOLD_VALLEY_START_SCAN=%d MISS" % sample_index)
        else:
            var early_error := absf(float(early_hit["position"].y) - early_position.y)
            print("GOLD_VALLEY_START_SCAN=%d HEIGHT_ERROR_M=%.3f" % [sample_index, early_error])
            if early_error <= 1.5 and first_valid_start_index < 0:
                first_valid_start_index = sample_index
    print("GOLD_VALLEY_FIRST_VALID_START_INDEX=%d" % first_valid_start_index)
    var late_finish_indices := [
        route_points.size() - 1, route_points.size() - 2, route_points.size() - 5,
        route_points.size() - 10, route_points.size() - 20, route_points.size() - 30
    ]
    var last_valid_finish_index := -1
    for sample_index in late_finish_indices:
        if sample_index < 0:
            continue
        var late_point: Array = route_points[sample_index]
        var late_position := Vector3(float(late_point[0]), float(late_point[1]), float(late_point[2]))
        var late_query := PhysicsRayQueryParameters3D.create(late_position + Vector3.UP * 15.0, late_position - Vector3.UP * 15.0, 1)
        var late_hit := space.intersect_ray(late_query)
        if late_hit.is_empty():
            print("GOLD_VALLEY_FINISH_SCAN=%d MISS" % sample_index)
        else:
            var late_error := absf(float(late_hit["position"].y) - late_position.y)
            print("GOLD_VALLEY_FINISH_SCAN=%d HEIGHT_ERROR_M=%.3f" % [sample_index, late_error])
            if late_error <= 1.5 and last_valid_finish_index < 0:
                last_valid_finish_index = sample_index
    print("GOLD_VALLEY_LAST_VALID_FINISH_INDEX=%d" % last_valid_finish_index)

    var sample_indices := [
        int(route_points.size() * 0.1),
        int(route_points.size() * 0.5),
        int(route_points.size() * 0.9)
    ]
    for sample_index in sample_indices:
        var p: Array = route_points[sample_index]
        var expected_position := Vector3(float(p[0]), float(p[1]), float(p[2]))
        var query := PhysicsRayQueryParameters3D.create(
            expected_position + Vector3.UP * 15.0,
            expected_position - Vector3.UP * 15.0,
            1
        )
        var hit := space.intersect_ray(query)
        if hit.is_empty():
            _fail("Road collision ray missed route sample %d at %s." % [sample_index, expected_position])
            track.queue_free()
            return
        var height_error := absf(float(hit["position"].y) - expected_position.y)
        if height_error > 1.5:
            _fail("Road collision height mismatch %.2fm at route sample %d." % [height_error, sample_index])
            track.queue_free()
            return
        print("GOLD_VALLEY_ROUTE_RAY_SAMPLE=%d HEIGHT_ERROR_M=%.3f" % [sample_index, height_error])

    var full_scan_hits := 0
    var full_scan_misses := 0
    var full_scan_max_error := 0.0
    var full_scan_max_error_offset := 0.0
    var scan_offset := float(data["race_start_distance_m"])
    while scan_offset <= baked_length:
        var scan_position := path.to_global(path.curve.sample_baked(scan_offset))
        var scan_query := PhysicsRayQueryParameters3D.create(
            scan_position + Vector3.UP * 15.0,
            scan_position - Vector3.UP * 15.0,
            1
        )
        var scan_hit := space.intersect_ray(scan_query)
        if scan_hit.is_empty():
            full_scan_misses += 1
            if full_scan_misses <= 10:
                print("GOLD_VALLEY_FULL_SCAN_MISS_OFFSET=%.1f" % scan_offset)
        else:
            full_scan_hits += 1
            var scan_error := absf(float(scan_hit["position"].y) - scan_position.y)
            if scan_error > full_scan_max_error:
                full_scan_max_error = scan_error
                full_scan_max_error_offset = scan_offset
        scan_offset += 5.0

    print("GOLD_VALLEY_FULL_SCAN_HITS=%d" % full_scan_hits)
    print("GOLD_VALLEY_FULL_SCAN_MISSES=%d" % full_scan_misses)
    print("GOLD_VALLEY_FULL_SCAN_MAX_HEIGHT_ERROR_M=%.3f" % full_scan_max_error)
    print("GOLD_VALLEY_FULL_SCAN_MAX_ERROR_OFFSET_M=%.1f" % full_scan_max_error_offset)
    if full_scan_misses > 0 or full_scan_max_error > 1.5:
        _fail("Full route collision scan failed: %d misses, %.3fm max height error." % [full_scan_misses, full_scan_max_error])
        track.queue_free()
        return

    print("GOLD_VALLEY_ROUTE_VALIDATION_PASS")
    print("GOLD_VALLEY_ROUTE_BAKED_LENGTH_M=%.2f" % baked_length)
    print("GOLD_VALLEY_ROUTE_RACE_START_OFFSET_M=%.2f" % float(data["race_start_distance_m"]))
    print("GOLD_VALLEY_ROUTE_RACE_LENGTH_M=%.2f" % float(data["race_length_m"]))
    print("GOLD_VALLEY_ROUTE_CHECKPOINTS=%d" % checkpoints.get_child_count())
    print("GOLD_VALLEY_COLLISION_SHAPES=%d" % collision_body.get_child_count())
    print("GOLD_VALLEY_COLLISION_RAYCASTS=3/3")
    track.queue_free()
    await process_frame
    quit(0)

func _fail(message: String) -> void:
    push_error(message)
    print("GOLD_VALLEY_ROUTE_VALIDATION_FAIL")
    quit(1)
