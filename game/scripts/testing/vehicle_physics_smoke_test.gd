extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")
const PhysicsTunerScript = preload("res://game/scripts/ui/physics_tuner.gd")

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "ArcadePhysicsTestRoot"
    root.add_child(_test_root)
    _test_root.add_child(_create_test_ground())

    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        push_error("Could not create RX-7.")
        quit(1)
        return
    _test_root.add_child(vehicle)

    var tuner := PhysicsTunerScript.new()
    _test_root.add_child(tuner)
    tuner.bind_vehicle(vehicle)
    if tuner.get_node_or_null("PhysicsTunerRoot") == null:
        errors.append("Physics Tuner did not initialize.")

    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)
    for _frame in range(300):
        await physics_frame
    var settled := vehicle.get_telemetry()
    var contacts := int(settled.get("wheel_contacts", 0))
    if contacts != 4:
        errors.append("Expected four wheel contacts after settling; got %d." % contacts)

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(1440):
        await physics_frame
    var straight := vehicle.get_telemetry()
    var speed_kmh := float(straight.get("speed_kmh", 0.0))
    if not is_finite(speed_kmh) or speed_kmh < 70.0:
        errors.append("RX-7 did not accelerate to a usable speed.")

    var maximum_tap_slip := 0.0
    for _tap in range(3):
        vehicle.set_controls(1.0, 0.0, 1.0, 0.0)
        for _frame in range(2):
            await physics_frame
        maximum_tap_slip = maxf(maximum_tap_slip, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
        vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
        for _frame in range(18):
            await physics_frame
    if maximum_tap_slip > 18.0:
        errors.append("Short steering inputs caused an excessive loss of stability.")

    vehicle.set_controls(1.0, 0.0, 0.12, 0.0)
    var maximum_grip_slip := 0.0
    for _frame in range(120):
        await physics_frame
        maximum_grip_slip = maxf(maximum_grip_slip, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))

    vehicle.set_controls(1.0, 0.0, 0.12, 1.0)
    for _frame in range(2):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.12, 0.0)
    var maximum_drift_slip := 0.0
    for _frame in range(120):
        await physics_frame
        maximum_drift_slip = maxf(maximum_drift_slip, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
    if not is_finite(maximum_grip_slip) or not is_finite(maximum_drift_slip):
        errors.append("Grip/drift scenario produced a non-finite result.")
    if maximum_drift_slip < 5.0 or maximum_drift_slip < maximum_grip_slip + 1.5:
        errors.append("Handbrake pulse did not increase the vehicle's slip response.")

    vehicle.set_controls(1.0, 0.0, -1.0, 0.0)
    for _frame in range(120):
        await physics_frame
    var countersteer_end_slip := absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0)))
    if countersteer_end_slip > maximum_drift_slip - 2.0:
        errors.append("Countersteering did not reduce the drift angle.")
    if maximum_drift_slip > 45.0:
        errors.append("Handbrake initiation produced an excessive high-speed drift angle.")

    var final_telemetry := vehicle.get_telemetry()
    for key in ["speed_mps", "engine_rpm", "yaw_rate_rad_s", "slip_angle_deg"]:
        if not is_finite(float(final_telemetry.get(key, 0.0))):
            errors.append("Telemetry contains a non-finite value: " + key)

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "wheel_contacts_after_settle": contacts,
        "straight_speed_kmh": speed_kmh,
        "maximum_short_tap_slip_deg": maximum_tap_slip,
        "maximum_grip_slip_deg": maximum_grip_slip,
        "maximum_handbrake_drift_slip_deg": maximum_drift_slip,
        "countersteer_end_slip_deg": countersteer_end_slip,
    }
    vehicle.queue_free()
    tuner.queue_free()
    await process_frame
    print("ARCADE_VEHICLE_PHYSICS_TEST=" + JSON.stringify(report))
    if errors.is_empty():
        print("ARCADE_VEHICLE_PHYSICS_TEST_PASS")
        quit(0)
    else:
        for error in errors:
            push_error(error)
        quit(1)


func _create_test_ground() -> StaticBody3D:
    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(2000.0, 1.0, 2000.0)
    collision.shape = shape
    collision.position.y = -0.5
    ground.add_child(collision)
    return ground
