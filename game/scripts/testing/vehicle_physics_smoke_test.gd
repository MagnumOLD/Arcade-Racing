extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")
const GripModel = preload("res://game/scripts/vehicle/arcade_grip_model.gd")
const PowerSystem = preload("res://game/scripts/vehicle/arcade_power_system.gd")
const DirectionControl = preload("res://game/scripts/vehicle/arcade_direction_control.gd")
const Braking = preload("res://game/scripts/vehicle/arcade_braking.gd")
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
    var grip_report := _run_grip_model_test()
    var power_report := _run_power_system_test()
    var steering_report := _run_direction_control_test()
    var brake_report := _run_braking_test()
    var reset_report := _run_runtime_reset_test()

    for item in [
        ["RX-7 vehicle integration", vehicle_report],
        ["Arcade grip model", grip_report],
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
        "grip_model": grip_report,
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

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "settled_contacts": contacts,
        "wheel_visuals": visuals,
        "wheel_loads_n": loads,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "position_finite": _is_finite_vector(vehicle.physics_body.global_position),
    }
    tuner.queue_free()
    vehicle.queue_free()
    await process_frame
    return report

func _run_grip_model_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var wheel := {
        "contact": true,
        "normal_load": 3000.0,
        "longitudinal_speed": 20.0,
        "lateral_speed": tan(deg_to_rad(30.0)) * 20.0,
        "omega": 20.0 / config.wheel_radius,
        "is_front": false,
        "collider": null,
    }
    var result: Dictionary = GripModel.evaluate(wheel, config, 0.0)
    var rear_force_at_30 := absf(float(result["lateral_force"]))
    var rear_at_start := wheel.duplicate(true)
    rear_at_start["lateral_speed"] = tan(deg_to_rad(config.drift_start_angle_deg)) * 20.0
    var rear_start_force := absf(float(GripModel.evaluate(rear_at_start, config, 0.0)["lateral_force"]))
    var front_at_30 := wheel.duplicate(true)
    front_at_30["is_front"] = true
    var front_force_at_30 := absf(float(GripModel.evaluate(front_at_30, config, 0.0)["lateral_force"]))
    var angle := float(result["slip_angle"])
    var lateral_force := float(result["lateral_force"])
    var usage := float(result["grip_usage"])
    if absf(rad_to_deg(angle) - 30.0) > 0.1:
        errors.append("Slip-angle calculation did not preserve the requested 30 degrees.")
    if not is_finite(lateral_force) or absf(lateral_force) <= 1.0:
        errors.append("The grip model produced no finite lateral force.")
    if usage < 0.0 or usage > 1.001:
        errors.append("Combined grip usage exceeded the available grip.")
    if rear_force_at_30 >= rear_start_force * 0.9:
        errors.append("Rear lateral force did not fall progressively into the drift range.")
    if front_force_at_30 <= rear_force_at_30:
        errors.append("Front axle did not retain more lateral authority than the rear in a high-angle slide.")
    return {"valid": errors.is_empty(), "errors": errors, "slip_angle_deg": rad_to_deg(angle), "lateral_force_n": lateral_force, "grip_usage": usage, "rear_force_at_start_n": rear_start_force, "rear_force_at_30_deg_n": rear_force_at_30, "front_force_at_30_deg_n": front_force_at_30}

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
    var rear_wheel := {"is_front": false, "omega": 10.0, "longitudinal_speed": 10.0}
    var front_wheel := {"is_front": true, "omega": 10.0, "longitudinal_speed": 10.0}
    var rear_service := Braking.wheel_brake_torque(config, rear_wheel, 1.0, 0.0)
    var rear_handbrake := Braking.wheel_brake_torque(config, rear_wheel, 0.0, 1.0)
    var front_handbrake := Braking.wheel_brake_torque(config, front_wheel, 0.0, 1.0)
    if rear_service <= 0.0:
        errors.append("Service brake torque has the wrong direction.")
    if rear_handbrake <= 0.0 or front_handbrake != 0.0:
        errors.append("Handbrake must act on the rear axle only.")
    return {"valid": errors.is_empty(), "errors": errors, "rear_service_torque_nm": rear_service, "rear_handbrake_torque_nm": rear_handbrake}

func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

func _run_runtime_reset_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for runtime reset test."]}
    var defaults := vehicle.get_default_runtime_tuning()
    vehicle.apply_runtime_tuning({"rear_grip": 1.55, "drift_start_angle_deg": 15.0})
    var changed := vehicle.get_runtime_tuning()
    if is_equal_approx(float(changed["rear_grip"]), float(defaults["rear_grip"])):
        errors.append("Runtime tuning did not apply the requested rear grip value.")
    vehicle.reset_runtime_tuning()
    var reset := vehicle.get_runtime_tuning()
    if not is_equal_approx(float(reset["rear_grip"]), float(defaults["rear_grip"])):
        errors.append("Runtime reset did not restore the default rear grip.")
    if not is_equal_approx(float(reset["drift_start_angle_deg"]), float(defaults["drift_start_angle_deg"])):
        errors.append("Runtime reset did not restore the drift onset angle.")
    vehicle.free()
    return {"valid": errors.is_empty(), "errors": errors, "rear_grip_after_reset": float(reset["rear_grip"]), "default_rear_grip": float(defaults["rear_grip"])}
