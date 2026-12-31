extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "ArcadeVehicleTestRoot"
    root.add_child(_test_root)
    _test_root.add_child(_create_test_ground())

    var failures: Array[String] = []
    var rx7_report := await _run_vehicle_test(&"rx7_fd3s")
    var challenger_report := await _run_vehicle_test(&"challenger_concept")
    var airborne_report := await _run_airborne_test()

    _test_root.queue_free()
    await process_frame

    var menu_report := await _run_menu_to_race_test()

    if not bool(rx7_report.get("valid", false)):
        failures.append("RX-7 arcade handling test failed: " + str(rx7_report.get("errors", [])))
    if not bool(challenger_report.get("valid", false)):
        failures.append("Challenger shared-model test failed: " + str(challenger_report.get("errors", [])))
    if not bool(airborne_report.get("valid", false)):
        failures.append("Airborne test failed: " + str(airborne_report.get("errors", [])))
    if not bool(menu_report.get("valid", false)):
        failures.append("Menu-to-race transition test failed: " + str(menu_report.get("errors", [])))

    print("ARCADE_VEHICLE_SMOKE_TEST=" + JSON.stringify({
        "rx7": rx7_report,
        "challenger": challenger_report,
        "airborne": airborne_report,
        "menu_to_race": menu_report,
    }))

    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("ARCADE_VEHICLE_SMOKE_TEST_PASS")
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _create_test_ground() -> StaticBody3D:
    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(2000.0, 1.0, 2000.0)
    shape.shape = box
    shape.position.y = -0.5
    ground.add_child(shape)
    return ground


func _run_vehicle_test(vehicle_id: StringName) -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(vehicle_id, false)
    if vehicle == null:
        return {"valid": false, "errors": ["VehicleFactory could not create " + String(vehicle_id)]}
    vehicle.position = Vector3(0.0, 0.60, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(120):
        await physics_frame

    var grounded := bool(vehicle.get_telemetry().get("grounded", false))
    if not grounded:
        errors.append("Vehicle did not settle on the test surface.")
    if int(vehicle.get_telemetry().get("wheel_visuals_found", 0)) != 4:
        errors.append("Expected four visual wheel assemblies.")

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var acceleration_sample := vehicle.get_telemetry()
    var accelerated_speed := float(acceleration_sample.get("speed_kmh", 0.0))
    if accelerated_speed < 15.0:
        errors.append("Vehicle did not accelerate with the shared arcade engine model.")
    if int(acceleration_sample.get("gear", "1")) <= 1 and accelerated_speed > 80.0:
        errors.append("Transmission did not use gear ratios to shift up.")
    var engine_rpm := float(acceleration_sample.get("engine_rpm", 0.0))
    if not is_finite(engine_rpm) or engine_rpm < 0.0:
        errors.append("Transmission produced invalid engine RPM.")

    vehicle.set_controls(0.45, 0.0, 0.8, 1.0)
    for _frame in range(90):
        await physics_frame
    var drift_sample := vehicle.get_telemetry()
    var drift_amount := float(drift_sample.get("drift_amount", 0.0))
    var yaw_rate := float(drift_sample.get("yaw_rate_rad_s", 0.0))
    if drift_amount < 0.2:
        errors.append("Handbrake did not initiate the arcade drift.")
    if not is_finite(yaw_rate):
        errors.append("Steering produced a non-finite yaw rate.")

    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(180):
        await physics_frame
    var braked_speed := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    if braked_speed >= accelerated_speed:
        errors.append("Brakes did not reduce vehicle speed.")
    if not _is_finite_vector(vehicle.global_position) or not _is_finite_vector(vehicle.linear_velocity):
        errors.append("Vehicle transform or velocity became non-finite.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "grounded": grounded,
        "wheel_visuals_found": int(vehicle.get_telemetry().get("wheel_visuals_found", 0)),
        "acceleration_speed_kmh": accelerated_speed,
        "acceleration_throttle": float(acceleration_sample.get("throttle", -1.0)),
        "acceleration_engine_rpm": float(acceleration_sample.get("engine_rpm", -1.0)),
        "body_linear_velocity": vehicle.linear_velocity,
        "drift_amount": drift_amount,
        "drift_input_speed_kmh": float(drift_sample.get("drift_input_speed_kmh", 0.0)),
        "handbrake_input": float(drift_sample.get("handbrake", 0.0)),
        "yaw_rate_rad_s": yaw_rate,
        "braking_speed_kmh": braked_speed,
        "position_finite": _is_finite_vector(vehicle.global_position),
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_airborne_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for airborne test."]}
    vehicle.position = Vector3(0.0, 35.0, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(45):
        await physics_frame

    var sample := vehicle.get_telemetry()
    var grounded := bool(sample.get("grounded", true))
    if grounded:
        errors.append("Airborne vehicle incorrectly followed the ground probe.")
    if not _is_finite_vector(vehicle.global_position):
        errors.append("Airborne vehicle transform became non-finite.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "grounded": grounded,
        "position_y": vehicle.global_position.y,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_menu_to_race_test() -> Dictionary:
    var errors: Array[String] = []
    var menu_packed := load("res://game/scenes/main_menu.tscn") as PackedScene
    if menu_packed == null:
        return {"valid": false, "errors": ["Main menu scene could not be loaded."]}

    var menu := menu_packed.instantiate()
    root.add_child(menu)
    current_scene = menu
    await process_frame

    var start_button := menu.find_child("StartButton", true, false) as Button
    if start_button == null:
        return {"valid": false, "errors": ["Start Race button was not found."]}
    start_button.pressed.emit()

    for _frame in range(12):
        await physics_frame
        await process_frame

    var race_scene := current_scene
    if race_scene == menu or race_scene == null:
        errors.append("Start Race did not change to the race scene.")
    else:
        var vehicle := race_scene.find_child("rx7_fd3s", true, false) as VehicleController
        var camera := race_scene.find_child("PlayerChaseCamera", true, false)
        var hud := race_scene.find_child("RaceHUD", true, false)
        if vehicle == null:
            errors.append("RX-7 was not spawned after the menu transition.")
        if camera == null:
            errors.append("Chase camera was not created after the menu transition.")
        if hud == null:
            errors.append("Race HUD was not created after the menu transition.")

    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "race_scene_loaded": current_scene != null and current_scene != menu,
    }


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
