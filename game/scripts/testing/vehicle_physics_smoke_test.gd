extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")
const BodyDynamics = preload("res://game/scripts/vehicle/arcade_body_dynamics.gd")
const PowerSystem = preload("res://game/scripts/vehicle/arcade_power_system.gd")
const DirectionControl = preload("res://game/scripts/vehicle/arcade_direction_control.gd")
const PhysicsTunerScript = preload("res://game/scripts/ui/physics_tuner.gd")

var _test_root: Node3D

func _initialize() -> void:
    call_deferred("_run_test")

func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "ArcadePhysicsTestRoot"
    root.add_child(_test_root)
    _test_root.add_child(_create_test_ground())

    var failures: Array[String] = []
    var vehicle_report := await _run_rx7_vehicle_test()
    var motion_report := _run_arcade_motion_test()
    var power_report := _run_power_system_test()
    var steering_report := _run_direction_control_test()
    var brake_report := _run_braking_test()
    var reset_report := _run_runtime_reset_test()

    for item in [
        ["RX-7 vehicle integration", vehicle_report],
        ["Arcade body motion", motion_report],
        ["Arcade power system", power_report],
        ["Direction control", steering_report],
        ["Arcade braking", brake_report],
        ["Runtime tuning reset", reset_report],
    ]:
        if not bool(item[1].get("valid", false)):
            failures.append(String(item[0]) + " failed: " + str(item[1].get("errors", [])))

    _test_root.queue_free()
    await process_frame
    var report := {
        "rx7_vehicle": vehicle_report,
        "arcade_motion": motion_report,
        "power_system": power_report,
        "direction_control": steering_report,
        "braking": brake_report,
        "runtime_reset": reset_report,
    }
    print("ARCADE_VEHICLE_PHYSICS_TEST=" + JSON.stringify(report))
    if failures.is_empty():
        print("ARCADE_VEHICLE_PHYSICS_TEST_PASS")
        quit(0)
    else:
        for failure in failures:
            push_error(failure)
        quit(1)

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

func _run_rx7_vehicle_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["VehicleFactory could not create RX-7."]}
    _test_root.add_child(vehicle)
    var tuner = PhysicsTunerScript.new()
    _test_root.add_child(tuner)
    tuner.bind_vehicle(vehicle)
    var tuner_created := tuner.get_node_or_null("PhysicsTunerRoot") != null
    if not tuner_created:
        errors.append("Physics Tuner interface did not initialize.")
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)
    for _frame in range(300):
        await physics_frame

    var settled := vehicle.get_telemetry()
    var contacts := int(settled.get("wheel_contacts", 0))
    var visuals := int(settled.get("wheel_visuals_found", 0))
    var loads: Array = settled.get("wheel_loads", [])
    if contacts != 4:
        errors.append("Expected four road contacts after settling, got %d." % contacts)
    if visuals != 4:
        errors.append("Expected four wheel visuals, got %d." % visuals)
    if loads.size() != 4:
        errors.append("Expected four normal-load samples.")
    else:
        for load in loads:
            if not is_finite(float(load)) or float(load) <= 0.0:
                errors.append("A grounded wheel has an invalid normal load.")
                break

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var accelerated_speed := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(180):
        await physics_frame
    var braked_speed := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    if accelerated_speed < 10.0:
        errors.append("RX-7 did not accelerate under throttle.")
    if braked_speed >= accelerated_speed:
        errors.append("Service braking did not reduce speed.")
    if not _is_finite_vector(vehicle.physics_body.global_position) or not _is_finite_vector(vehicle.physics_body.linear_velocity):
        errors.append("RX-7 transform or velocity became non-finite.")

    vehicle.physics_body.linear_velocity = Vector3(0.0, 8.0, 0.0)
    for _frame in range(20):
        await physics_frame
    var airborne_contact_factor := float(vehicle.get_telemetry().get("contact_factor", 1.0))
    if airborne_contact_factor > 0.25:
        errors.append("Arcade motion did not release ground-dependent steering and lateral forces while airborne.")
    for _frame in range(180):
        await physics_frame
    var landed := vehicle.get_telemetry()
    var landed_contacts := int(landed.get("wheel_contacts", 0))
    if landed_contacts < 3:
        errors.append("RX-7 did not restore road contact after the hop; got %d contacts." % landed_contacts)
    if not _is_finite_vector(vehicle.physics_body.global_position) or not _is_finite_vector(vehicle.physics_body.linear_velocity):
        errors.append("RX-7 transform or velocity became non-finite after landing.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "settled_contacts": contacts,
        "wheel_visuals": visuals,
        "wheel_loads_n": loads,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "position_finite": _is_finite_vector(vehicle.physics_body.global_position),
        "airborne_contact_factor": airborne_contact_factor,
        "landed_contacts": landed_contacts,
        "landing_height_m": vehicle.physics_body.global_position.y,
        "landing_vertical_speed_mps": vehicle.physics_body.linear_velocity.y,
    }
    tuner.queue_free()
    vehicle.queue_free()
    await process_frame
    return report

func _run_arcade_motion_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var dynamics := BodyDynamics.new()
    var body_state := {
        "speed_mps": 24.0,
        "lateral_speed_mps": 8.0,
        "slip_angle_rad": deg_to_rad(18.0),
        "yaw_rate_rad_s": 0.0,
    }
    var throttle_targets: Dictionary = dynamics.calculate_targets(config, body_state, -0.22, 0.85, 0.0)
    var handbrake_targets: Dictionary = dynamics.calculate_targets(config, body_state, -0.22, 0.85, 1.0)
    if float(throttle_targets["lateral_resistance"]) >= config.arcade_lateral_resistance:
        errors.append("Throttle did not transition the body into the lower-resistance drift response.")
    if float(throttle_targets["target_yaw_rate_rad_s"]) >= 0.0:
        errors.append("Steering did not produce the expected yaw direction.")
    if absf(float(handbrake_targets["target_yaw_rate_rad_s"])) <= absf(float(throttle_targets["target_yaw_rate_rad_s"])):
        errors.append("Handbrake did not increase the commanded yaw response.")
    if float(throttle_targets["drift_progress"]) <= 0.0:
        errors.append("Drift transition did not respond to body slip angle.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "lateral_resistance_on_throttle": float(throttle_targets["lateral_resistance"]),
        "lateral_resistance_base": config.arcade_lateral_resistance,
        "target_yaw_rate_rad_s": float(throttle_targets["target_yaw_rate_rad_s"]),
        "handbrake_yaw_rate_rad_s": float(handbrake_targets["target_yaw_rate_rad_s"]),
        "drift_progress": float(throttle_targets["drift_progress"]),
    }

func _run_power_system_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var power := PowerSystem.new()
    power.initialize(config)
    var drive_torque := power.update(config, 1.0 / 60.0, 20.0, 15.0, 0.8, false)
    var reverse_selected := power.update_reverse_state(0.0, 1.0, 0.0)
    var reverse_torque := power.update(config, 1.0 / 60.0, 0.0, 0.0, 1.0, reverse_selected)
    if drive_torque <= 0.0:
        errors.append("Throttle did not produce positive drive torque.")
    if not reverse_selected or reverse_torque >= 0.0:
        errors.append("Reverse selection did not produce reverse torque.")
    return {"valid": errors.is_empty(), "errors": errors, "drive_torque_nm": drive_torque, "reverse_torque_nm": reverse_torque}

func _run_direction_control_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var steering := DirectionControl.new()
    var angle := 0.0
    for _frame in range(120):
        angle = steering.update(1.0, 0.0, config, 1.0 / 60.0)
    if absf(rad_to_deg(angle)) > config.max_steer_angle_deg + 0.1:
        errors.append("Steering angle exceeded its configured low-speed limit.")
    if angle >= 0.0:
        errors.append("Steering input did not produce the expected wheel direction.")
    return {"valid": errors.is_empty(), "errors": errors, "steering_angle_deg": rad_to_deg(angle)}

func _run_braking_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var dynamics := BodyDynamics.new()
    var service := dynamics.calculate_brake_deceleration(config, 1.0, 0.0)
    var handbrake := dynamics.calculate_brake_deceleration(config, 0.0, 1.0)
    if service <= 0.0:
        errors.append("Service brake did not produce positive deceleration.")
    if handbrake <= 0.0:
        errors.append("Handbrake did not produce positive deceleration.")
    if service <= handbrake:
        errors.append("Service brake should provide greater straight-line deceleration than handbrake.")
    return {"valid": errors.is_empty(), "errors": errors, "service_deceleration_mps2": service, "handbrake_deceleration_mps2": handbrake}

func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

func _run_runtime_reset_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for runtime reset test."]}
    var defaults := vehicle.get_default_runtime_tuning()
    vehicle.apply_runtime_tuning({"arcade_lateral_resistance": 4.2, "arcade_drift_onset_deg": 12.0})
    var changed := vehicle.get_runtime_tuning()
    if is_equal_approx(float(changed["arcade_lateral_resistance"]), float(defaults["arcade_lateral_resistance"])):
        errors.append("Runtime tuning did not apply the new body-motion parameter.")
    vehicle.reset_runtime_tuning()
    var reset := vehicle.get_runtime_tuning()
    if not is_equal_approx(float(reset["arcade_lateral_resistance"]), float(defaults["arcade_lateral_resistance"])):
        errors.append("Runtime reset did not restore the default lateral resistance.")
    if not is_equal_approx(float(reset["arcade_drift_onset_deg"]), float(defaults["arcade_drift_onset_deg"])):
        errors.append("Runtime reset did not restore the drift onset angle.")
    vehicle.free()
    return {"valid": errors.is_empty(), "errors": errors, "lateral_resistance_after_reset": float(reset["arcade_lateral_resistance"]), "default_lateral_resistance": float(defaults["arcade_lateral_resistance"])}
