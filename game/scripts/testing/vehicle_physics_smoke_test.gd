extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")
const ArcadeTireModel = preload("res://game/scripts/vehicle/arcade_tire_model.gd")
const VehicleWheelDynamics = preload("res://game/scripts/vehicle/vehicle_wheel_dynamics.gd")
const VehicleBrakeSystem = preload("res://game/scripts/vehicle/vehicle_brake_system.gd")
const VehicleDifferential = preload("res://game/scripts/vehicle/vehicle_differential.gd")
const VehicleTransmission = preload("res://game/scripts/vehicle/vehicle_transmission.gd")

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "VehiclePhysicsTestRoot"
    root.add_child(_test_root)
    _test_root.add_child(_create_test_ground())

    var failures: Array[String] = []
    var rx7_report := await _run_vehicle_smoke(&"rx7_fd3s")
    var uneven_report := await _run_independent_wheel_height_test()
    var airborne_report := await _run_airborne_test()
    var tire_report := _run_tire_model_test()
    var brake_rotation_report := _run_brake_rotation_test()
    var differential_report := _run_differential_test()
    var transmission_report := _run_transmission_shift_test()
    var reset_report := _run_runtime_reset_test()

    _test_root.queue_free()
    await process_frame

    if not bool(rx7_report.get("valid", false)):
        failures.append("RX-7 arcade ride-height test failed: " + str(rx7_report.get("errors", [])))
    if not bool(uneven_report.get("valid", false)):
        failures.append("Independent wheel road-height test failed: " + str(uneven_report.get("errors", [])))
    if not bool(airborne_report.get("valid", false)):
        failures.append("Airborne wheel-contact test failed: " + str(airborne_report.get("errors", [])))
    if not bool(tire_report.get("valid", false)):
        failures.append("Arcade tyre combined-grip test failed: " + str(tire_report.get("errors", [])))
    if not bool(differential_report.get("valid", false)):
        failures.append("RX-7 differential torque distribution test failed: " + str(differential_report.get("errors", [])))
    if not bool(transmission_report.get("valid", false)):
        failures.append("RX-7 transmission shift test failed: " + str(transmission_report.get("errors", [])))
    if not bool(reset_report.get("valid", false)):
        failures.append("RX-7 runtime tuning reset test failed: " + str(reset_report.get("errors", [])))

    var report := {
        "rx7": rx7_report,
        "independent_wheel_heights": uneven_report,
        "airborne": airborne_report,
        "tire_model": tire_report,
        "brake_rotation": brake_rotation_report,
        "differential": differential_report,
        "transmission": transmission_report,
        "runtime_reset": reset_report,
    }
    print("VEHICLE_PHYSICS_SMOKE_TEST=" + JSON.stringify(report))

    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _run_tire_model_test() -> Dictionary:
    var errors: Array[String] = []
    var target_angle := deg_to_rad(30.0)
    var longitudinal_speed := 20.0
    var tyre := ArcadeTireModel.evaluate(
        longitudinal_speed,
        tan(target_angle) * longitudinal_speed,
        (longitudinal_speed + 3.0) / 0.31,
        0.31,
        3000.0,
        1260.0,
        1.0,
        1.28,
        1.05,
        deg_to_rad(8.0),
        deg_to_rad(31.5),
        1.0,
        1.0,
        0.90
    )
    var measured_angle := float(tyre.get("slip_angle", 0.0))
    var longitudinal_force := float(tyre.get("longitudinal_force", 0.0))
    var lateral_force := float(tyre.get("lateral_force", 0.0))
    var grip_usage := float(tyre.get("grip_usage", -1.0))
    if absf(measured_angle - target_angle) > 0.001:
        errors.append("Tyre model did not preserve the requested 30-degree slip angle.")
    if not is_finite(longitudinal_force) or not is_finite(lateral_force):
        errors.append("Tyre forces became non-finite.")
    if longitudinal_force <= 0.0 or absf(lateral_force) <= 0.0:
        errors.append("Combined tyre model did not retain both drive and lateral force.")
    if grip_usage < 0.0 or grip_usage > 1.001:
        errors.append("Combined tyre grip usage is outside the friction limit.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "slip_angle_deg": rad_to_deg(measured_angle),
        "longitudinal_force_n": longitudinal_force,
        "lateral_force_n": lateral_force,
        "grip_usage": grip_usage,
    }


func _run_brake_rotation_test() -> Dictionary:
    var errors: Array[String] = []
    var brake_config := VehicleConfig.new()
    var stationary_handbrake_torque := VehicleBrakeSystem.calculate_wheel_brake_torque(
        brake_config, false, 0.0, 1.0, 0.0, 0.0
    )
    var moving_stop := VehicleWheelDynamics.integrate_angular_velocity(
        1.0, 0.0, 3000.0, 0.0, 0.31, 1.2, 20.0, 1.0, 1.0 / 60.0
    )
    var stationary_hold := VehicleWheelDynamics.integrate_angular_velocity(
        0.0, 1500.0, 2200.0, 0.0, 0.31, 1.2, 0.0, 1.0, 1.0 / 60.0
    )
    var stationary_no_drive := VehicleWheelDynamics.integrate_angular_velocity(
        0.0, 0.0, 1100.0, 0.0, 0.31, 1.2, 0.0, 1.0, 1.0 / 60.0
    )
    if moving_stop < 0.0:
        errors.append("Braking reversed the wheel rotation instead of stopping it.")
    if stationary_handbrake_torque <= 0.0:
        errors.append("Handbrake produced no holding torque at zero wheel and vehicle speed.")
    if not is_zero_approx(stationary_hold):
        errors.append("Applied brakes did not hold a stationary driven wheel.")
    if not is_zero_approx(stationary_no_drive):
        errors.append("Applied brakes spun a stationary wheel in reverse.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "stationary_handbrake_torque_nm": stationary_handbrake_torque,
        "moving_stop_omega_rad_s": moving_stop,
        "stationary_hold_omega_rad_s": stationary_hold,
        "stationary_no_drive_omega_rad_s": stationary_no_drive,
    }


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


func _run_vehicle_smoke(vehicle_id: StringName) -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(vehicle_id, false)
    if vehicle == null:
        return {"valid": false, "errors": ["VehicleFactory could not create " + String(vehicle_id)]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)

    for _frame in range(240):
        await physics_frame

    var settled := vehicle.get_telemetry()
    var settled_y := vehicle.physics_body.global_position.y
    var contacts := int(settled.get("wheel_contacts", 0))
    var visuals := int(settled.get("wheel_visuals_found", 0))
    var height_error := absf(settled_y - vehicle.config.ride_height_m)
    var wheel_loads: Array = settled.get("wheel_loads", [])
    var wheel_details: Array = settled.get("wheel_contact_details", [])
    var max_static_compression := 0.0
    var max_static_spring_force := 0.0
    for detail in wheel_details:
        if detail is Dictionary and bool(detail.get("contact", false)):
            max_static_compression = maxf(max_static_compression, float(detail.get("raw_compression_m", 0.0)))
            max_static_spring_force = maxf(max_static_spring_force, float(detail.get("suspension_force_n", 0.0)))

    if contacts != 4:
        errors.append("Expected four independent wheel contacts, got %d." % contacts)
    if visuals != 4:
        errors.append("Expected four wheel visuals, got %d." % visuals)
    if vehicle_id == &"rx7_fd3s":
        if max_static_spring_force < 100.0:
            errors.append("RX-7 suspension springs did not support the chassis.")
        if max_static_compression <= 0.0 or max_static_compression >= vehicle.config.suspension_compression_travel_m:
            errors.append("RX-7 static spring compression is outside the normal travel range.")
    elif height_error > 0.08:
        errors.append("Challenger did not settle at configured ride height; error %.3f m." % height_error)
    if wheel_loads.size() != 4:
        errors.append("Four wheel load samples were not reported.")
    else:
        for load in wheel_loads:
            if float(load) < 1.0:
                errors.append("A grounded wheel received no tyre normal load.")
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
        errors.append("Vehicle did not accelerate.")
    if braked_speed >= accelerated_speed:
        errors.append("Service brakes did not reduce speed.")
    if not _is_finite_vector(vehicle.physics_body.global_position) or not _is_finite_vector(vehicle.physics_body.linear_velocity):
        errors.append("Vehicle transform or velocity became non-finite.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "settled_contacts": contacts,
        "wheel_visuals_found": visuals,
        "settled_y": settled_y,
        "configured_ride_height_m": vehicle.config.ride_height_m,
        "ride_height_error_m": height_error,
        "max_static_compression_m": max_static_compression,
        "max_static_spring_force_n": max_static_spring_force,
        "wheel_loads_n": wheel_loads,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "position_finite": _is_finite_vector(vehicle.physics_body.global_position),
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_independent_wheel_height_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for uneven-road test."]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)

    for _frame in range(240):
        await physics_frame

    var held_transform := vehicle.physics_body.global_transform
    var front_left_anchor := Vector3.ZERO
    var found_front_left := false
    for wheel in vehicle._wheel_states:
        var anchor: Vector3 = wheel["anchor_local"]
        if bool(wheel["is_front"]) and anchor.x < 0.0:
            front_left_anchor = held_transform * anchor
            found_front_left = true
            break
    if not found_front_left:
        errors.append("Could not locate the front-left wheel sample point.")
    else:
        var platform := StaticBody3D.new()
        platform.name = "RaisedWheelTestPlatform"
        platform.collision_layer = 1
        platform.collision_mask = 0
        var platform_shape := CollisionShape3D.new()
        var platform_box := BoxShape3D.new()
        platform_box.size = Vector3(0.9, 0.16, 0.9)
        platform_shape.shape = platform_box
        platform_shape.position.y = 0.08
        platform.add_child(platform_shape)
        platform.position = Vector3(front_left_anchor.x, 0.0, front_left_anchor.z)
        _test_root.add_child(platform)

    for _frame in range(240):
        await physics_frame
        var locked_transform := vehicle.physics_body.global_transform
        locked_transform.origin.x = held_transform.origin.x
        locked_transform.origin.z = held_transform.origin.z
        locked_transform.basis = held_transform.basis
        vehicle.physics_body.global_transform = locked_transform
        vehicle.physics_body.linear_velocity.x = 0.0
        vehicle.physics_body.linear_velocity.z = 0.0
        vehicle.physics_body.angular_velocity = Vector3.ZERO

    var details: Array = vehicle.get_telemetry().get("wheel_contact_details", [])
    var raised_samples := 0
    var flat_samples := 0
    for wheel in details:
        if not wheel is Dictionary or not bool(wheel.get("contact", false)):
            continue
        var road_height := float(wheel.get("road_height_m", 0.0))
        if road_height > 0.10:
            raised_samples += 1
        else:
            flat_samples += 1
    if raised_samples != 1:
        errors.append("Expected exactly one wheel to sample the raised surface; got %d." % raised_samples)
    if flat_samples < 2:
        errors.append("Other wheel samples did not remain independently on the lower road.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "raised_wheel_samples": raised_samples,
        "flat_wheel_samples": flat_samples,
        "wheel_contact_details": details,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_airborne_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for airborne test."]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 35.0, 0.0)

    for _frame in range(90):
        await physics_frame

    var sample := vehicle.get_telemetry()
    var contacts := int(sample.get("wheel_contacts", -1))
    var loads: Array = sample.get("wheel_loads", [])
    if contacts != 0:
        errors.append("Airborne vehicle unexpectedly retained wheel contact.")
    for load in loads:
        if absf(float(load)) > 0.01:
            errors.append("Airborne wheel retained tyre normal load.")
            break
    if not _is_finite_vector(vehicle.physics_body.global_position):
        errors.append("Airborne vehicle transform became non-finite.")

    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "wheel_contacts": contacts,
        "wheel_loads_n": loads,
        "position_y": vehicle.physics_body.global_position.y,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)



func _run_differential_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var wheels: Array[Dictionary] = [
        {"is_driven": false, "is_front": true, "omega": 0.0},
        {"is_driven": false, "is_front": true, "omega": 0.0},
        {"is_driven": true, "is_front": false, "omega": 0.0},
        {"is_driven": true, "is_front": false, "omega": 100.0},
    ]
    config.rear_differential_locking_strength = 0.8
    wheels[2]["omega"] = 49.0
    wheels[3]["omega"] = 51.0
    var progressive_slower_torque := VehicleDifferential.distribute_torque(1000.0, 2, wheels, config)
    var progressive_faster_torque := VehicleDifferential.distribute_torque(1000.0, 3, wheels, config)
    if not is_equal_approx(progressive_slower_torque, 540.0):
        errors.append("Rear differential lock did not engage progressively at a small wheel-speed difference.")
    if not is_equal_approx(progressive_faster_torque, 460.0):
        errors.append("Progressive rear differential torque split was not balanced.")

    wheels[2]["omega"] = 0.0
    wheels[3]["omega"] = 100.0
    var slower_wheel_torque := VehicleDifferential.distribute_torque(1000.0, 2, wheels, config)
    var faster_wheel_torque := VehicleDifferential.distribute_torque(1000.0, 3, wheels, config)
    if not is_equal_approx(slower_wheel_torque, 700.0):
        errors.append("80% rear differential lock did not bias 70% torque to the slower wheel.")
    if not is_equal_approx(faster_wheel_torque, 300.0):
        errors.append("80% rear differential lock did not retain 30% torque on the faster wheel.")
    if not is_equal_approx(slower_wheel_torque + faster_wheel_torque, 1000.0):
        errors.append("Rear differential did not conserve total drive torque.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "slower_wheel_torque_nm": slower_wheel_torque,
        "faster_wheel_torque_nm": faster_wheel_torque,
    }


func _run_transmission_shift_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    config.shift_time_s = 0.22
    config.shift_torque_retention = 0.78
    config.shift_up_rpm = 8500.0
    var transmission := VehicleTransmission.new()
    transmission.initialize()
    var initial_factor := transmission.update_shift_state(config, 0.0, 8500.0, false)
    var middle_factor := transmission.update_shift_state(config, 0.11, 0.0, false)
    var final_factor := transmission.update_shift_state(config, 0.11, 0.0, false)
    if not is_equal_approx(initial_factor, 0.78):
        errors.append("Shift torque retention did not begin at the configured value.")
    if middle_factor <= initial_factor or middle_factor >= 1.0:
        errors.append("Shift torque did not recover progressively during the shift.")
    if not is_equal_approx(final_factor, 1.0):
        errors.append("Full engine torque was not restored after the shift.")
    if transmission.current_gear != 2:
        errors.append("Transmission did not advance to second gear.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "initial_torque_factor": initial_factor,
        "mid_shift_torque_factor": middle_factor,
        "final_torque_factor": final_factor,
        "gear": transmission.current_gear,
    }


func _run_runtime_reset_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for runtime reset test."]}
    var defaults := vehicle.get_default_runtime_tuning()
    vehicle.apply_runtime_tuning({
        "rear_differential_locking_percent": 80.0,
        "shift_torque_retention": 0.55,
        "angular_damp": 0.9,
    })
    vehicle.reset_runtime_tuning()
    var restored := vehicle.get_runtime_tuning()
    for key in ["rear_differential_locking_percent", "shift_torque_retention", "angular_damp"]:
        if not is_equal_approx(float(restored.get(key, -999.0)), float(defaults.get(key, -1000.0))):
            errors.append("Runtime reset did not restore " + key + ".")
    vehicle.free()
    return {"valid": errors.is_empty(), "errors": errors}
