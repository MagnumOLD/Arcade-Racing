extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        _failures.append("Race scene could not be loaded.")
        _finish()
        return

    var race := race_scene.instantiate() as Node3D
    race.set("track_scene_path", "res://GoldValleyRun/GoldValleyRaceTrack.tscn")
    root.add_child(race)
    await process_frame
    await physics_frame
    await process_frame

    var props: Array[Node] = []
    for node in race.find_children("*", "RigidBody3D", true, false):
        if node.has_method("receive_vehicle_impact"):
            props.append(node)

    var signs: Array[Node] = []
    var fences: Array[Node] = []
    for prop in props:
        if StringName(prop.get("prop_kind")) == &"sign":
            signs.append(prop)
        elif StringName(prop.get("prop_kind")) == &"fence":
            fences.append(prop)
        if not bool(prop.get("freeze")):
            _failures.append("A destructible prop was not initially frozen: " + prop.name)
        if prop.find_child("PropCollision", true, false) == null:
            _failures.append("A destructible prop has no collision shape: " + prop.name)
        if prop.find_child("PropVisual", true, false) == null:
            _failures.append("A destructible prop has no visual mesh: " + prop.name)
        if (int(prop.get("collision_layer")) & 8) == 0:
            _failures.append("A destructible prop is not on collision layer 8: " + prop.name)
        if (int(prop.get("collision_mask")) & 5) != 5:
            _failures.append("A destructible prop does not collide with road and vehicles: " + prop.name)

    if signs.size() != 157:
        _failures.append("Expected 157 individual signs, found " + str(signs.size()) + ".")
    if fences.size() != 282:
        _failures.append("Expected 282 fence sections, found " + str(fences.size()) + ".")

    var manager := race.find_child("DestructibleEnvironment", true, false)
    var report: Dictionary = manager.get_meta("build_report", {}) if manager != null else {}
    var expected_removed := int(report.get("source_sign_triangles", 0)) + int(report.get("source_fence_triangles", 0))
    if expected_removed <= 0 or int(report.get("collision_triangles_removed", 0)) != expected_removed:
        _failures.append("Static collision filtering did not remove every target prop triangle: " + JSON.stringify(report))

    var vehicle := race.get_node_or_null("rx7_fd3s") as VehicleController
    if vehicle == null:
        _failures.append("RX-7 vehicle was not spawned in the Gold Valley race.")
    else:
        if not vehicle.body_entered.is_connected(Callable(vehicle, "_on_body_entered")):
            _failures.append("RX-7 is not connected to the destructible-object collision handler.")
        if (vehicle.collision_mask & 8) == 0:
            _failures.append("RX-7 does not detect destructible props on collision layer 8.")

        if signs.size() > 1 and fences.size() > 0:
            var weak_sign := signs[1] as RigidBody3D
            vehicle.linear_velocity = Vector3(0.0, 0.0, 0.8)
            vehicle.call("_on_body_entered", weak_sign)
            if not weak_sign.freeze:
                _failures.append("A very light touch incorrectly broke a road sign.")

            await _test_impact(vehicle, signs[0] as RigidBody3D, 3.0)
            await _test_impact(vehicle, fences[0] as RigidBody3D, 3.0)
            await _test_impact(vehicle, signs[2] as RigidBody3D, 8.0)
            await _test_impact(vehicle, fences[1] as RigidBody3D, 8.0)

    race.queue_free()
    await process_frame
    await physics_frame

    if _failures.is_empty():
        print("GOLD_VALLEY_DESTRUCTIBLE_SMOKE_TEST_PASS signs=" + str(signs.size()) + " fence_sections=" + str(fences.size()))
        quit(0)
    else:
        _finish()


func _test_impact(vehicle: VehicleController, prop: RigidBody3D, impact_speed: float) -> void:
    if prop == null:
        _failures.append("Impact test received a missing prop.")
        return
    vehicle.global_position = prop.global_position + Vector3(0.0, 0.0, -4.0)
    vehicle.linear_velocity = Vector3(0.0, 0.0, impact_speed)
    vehicle.call("_on_body_entered", prop)
    if bool(prop.get("freeze")):
        _failures.append("Prop did not become dynamic after a vehicle impact: " + prop.name)
        return
    if prop.linear_velocity.length() < 0.1:
        _failures.append("Prop did not receive an immediate launch velocity: " + prop.name)
        return
    await physics_frame
    if prop.linear_velocity.length() < 0.1:
        _failures.append("Prop did not receive an impulse after a vehicle impact: " + prop.name)


func _finish() -> void:
    for failure in _failures:
        push_error(failure)
    quit(1)
