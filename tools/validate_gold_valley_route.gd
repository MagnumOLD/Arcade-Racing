extends SceneTree

const ROUTE_SCENE := "res://GoldValleyRun/GoldValleyRoute.tscn"
const ROUTE_DATA := "res://GoldValleyRun/GoldValleyRouteData.json"
const COLLISION_SCENE := "res://GoldValleyRun/GoldValleyCollisionBody.tscn"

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

    var route_packed := load(ROUTE_SCENE) as PackedScene
    if route_packed == null:
        _fail("Could not load generated route PackedScene.")
        return
    var route_root := route_packed.instantiate()
    var path := route_root.get_node_or_null("RoadCenterline") as Path3D
    var markers_root := route_root.get_node_or_null("Route_Markers") as Node3D
    var start := markers_root.get_node_or_null("RaceStart") as Marker3D if markers_root != null else null
    var finish := markers_root.get_node_or_null("RaceFinish") as Marker3D if markers_root != null else null
    var checkpoints := markers_root.get_node_or_null("Checkpoints") as Node3D if markers_root != null else null
    if path == null or path.curve == null:
        _fail("Route scene has no Path3D/Curve3D.")
        return
    if markers_root == null or start == null or finish == null or checkpoints == null:
        _fail("Route scene is missing start, finish or checkpoint nodes.")
        return

    var expected_length := float(data["estimated_centerline_length_m"])
    var baked_length := path.curve.get_baked_length()
    if absf(baked_length - expected_length) > expected_length * 0.02:
        _fail("Baked route length %.2f differs from source estimate %.2f." % [baked_length, expected_length])
        return
    if path.curve.get_point_count() != data["points"].size():
        _fail("Curve point count does not match route data.")
        return
    if checkpoints.get_child_count() != int(data["checkpoint_count"]):
        _fail("Checkpoint count does not match route data.")
        return

    var collision_packed := load(COLLISION_SCENE) as PackedScene
    if collision_packed == null:
        _fail("Could not load generated collision PackedScene.")
        return
    var physics_root := Node3D.new()
    root.add_child(physics_root)
    var collision_body := collision_packed.instantiate() as StaticBody3D
    if collision_body == null:
        _fail("Generated collision scene root is not StaticBody3D.")
        physics_root.queue_free()
        return
    physics_root.add_child(collision_body)
    await physics_frame

    var world := physics_root.get_world_3d()
    if world == null:
        _fail("Could not create a 3D physics world for collision validation.")
        physics_root.queue_free()
        return
    var space := world.direct_space_state
    var route_points: Array = data["points"]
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
            physics_root.queue_free()
            return
        var height_error := absf(float(hit["position"].y) - expected_position.y)
        if height_error > 1.5:
            _fail("Road collision height mismatch %.2fm at route sample %d." % [height_error, sample_index])
            physics_root.queue_free()
            return
        print("GOLD_VALLEY_ROUTE_RAY_SAMPLE=%d HEIGHT_ERROR_M=%.3f" % [sample_index, height_error])

    print("GOLD_VALLEY_ROUTE_VALIDATION_PASS")
    print("GOLD_VALLEY_ROUTE_BAKED_LENGTH_M=%.2f" % baked_length)
    print("GOLD_VALLEY_ROUTE_CHECKPOINTS=%d" % checkpoints.get_child_count())
    print("GOLD_VALLEY_COLLISION_RAYCASTS=3/3")
    physics_root.queue_free()
    route_root.free()
    quit(0)

func _fail(message: String) -> void:
    push_error(message)
    print("GOLD_VALLEY_ROUTE_VALIDATION_FAIL")
    quit(1)
