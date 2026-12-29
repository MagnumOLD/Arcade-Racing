extends SceneTree

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "VehiclePhysicsTestRoot"
    root.add_child(_test_root)

    var ground := _create_test_ground()
    _test_root.add_child(ground)

    var failures: Array[String] = []
    var suspension_response_report := _run_suspension_response_test()
    var rx7_report := await _run_flat_vehicle_test(
        "RX-7",
        "res://game/resources/vehicles/rx7_fd3s.tres",
        "res://assets/vehicles/mazda_rx7/RX7.glb"
    )
    var rx7_anti_roll_disabled_report := await _run_rx7_cornering_variant(true)
    var rx7_airborne_report := await _run_rx7_airborne_test()
    var rx7_arch_clearance_report := await _run_rx7_arch_clearance_test()
    ground.queue_free()
    await process_frame

    var canyon_report := await _run_canyon_spawn_test()
    var combined_report := {
        "rx7_flat_ground": rx7_report,
        "rx7_suspension_response": suspension_response_report,
        "rx7_anti_roll_disabled_cornering": rx7_anti_roll_disabled_report,
        "rx7_airborne": rx7_airborne_report,
        "rx7_arch_clearance": rx7_arch_clearance_report,
        "rx7_canyon_spawn": canyon_report,
    }
    print("VEHICLE_PHYSICS_SMOKE_TEST=" + JSON.stringify(combined_report))

    _validate_vehicle_report("RX-7", rx7_report, failures)
    if not bool(suspension_response_report.get("valid", false)):
        failures.append("RX-7 suspension force/stop response test failed: " + str(suspension_response_report.get("errors", [])))
    if float(rx7_report.get("cornering_start_speed_kmh", 0.0)) < 75.0:
        failures.append("RX-7 baseline cornering diagnostic did not reach high speed.")
    if float(rx7_anti_roll_disabled_report.get("cornering_start_speed_kmh", 0.0)) < 75.0:
        failures.append("RX-7 anti-roll-disabled cornering diagnostic did not reach high speed.")
    if float(rx7_anti_roll_disabled_report.get("cornering_peak_anti_roll_force_n", INF)) > 0.01:
        failures.append("RX-7 anti-roll-disabled diagnostic still applied anti-roll force.")
    if not bool(rx7_report.get("cornering_anti_roll_direction_valid", false)):
        failures.append("RX-7 anti-roll force direction did not oppose the measured suspension compression difference.")
    if not bool(rx7_arch_clearance_report.get("valid", false)):
        failures.append("RX-7 tyre-to-wheel-arch clearance test failed: " + str(rx7_arch_clearance_report.get("errors", [])))
    if int(rx7_airborne_report.get("wheel_contacts", -1)) != 0:
        failures.append("RX-7 airborne test unexpectedly retained wheel contact.")
    if float(rx7_airborne_report.get("max_angular_speed_rad_s", INF)) > 0.02:
        failures.append("RX-7 developed chassis rotation during straight, contact-free flight.")
    if _max_abs_float_array(rx7_airborne_report.get("wheel_suspension_forces_n", [])) > 0.01:
        failures.append("RX-7 suspension applied force while all wheel rays were clear.")
    if _max_abs_float_array(rx7_airborne_report.get("wheel_longitudinal_forces_n", [])) > 0.01 or _max_abs_float_array(rx7_airborne_report.get("wheel_lateral_forces_n", [])) > 0.01:
        failures.append("RX-7 tyres applied force while airborne.")
    if float(rx7_airborne_report.get("position_y", 0.0)) < 10.0:
        failures.append("RX-7 airborne diagnostic reached the ground before sampling completed.")
    if not bool(canyon_report.get("spawn_surface_hit", false)):
        failures.append("RaceStart ray did not hit the actual canyon road collision.")
    if String(canyon_report.get("spawn_surface_collider", "")) != "RoadSurface_StaticBody":
        failures.append("RaceStart ray hit an unexpected collider instead of RoadSurface_StaticBody.")
    var spawn_surface_delta := float(canyon_report.get("spawn_surface_height_delta_m", INF))
    if spawn_surface_delta < 0.2 or spawn_surface_delta > 1.5:
        failures.append("RaceStart is not positioned at the expected height above the road collision.")
    if int(canyon_report.get("wheel_contacts", 0)) < 3:
        failures.append("RX-7 did not establish at least three wheel contacts on the canyon road.")
    if float(canyon_report.get("speed_kmh", 0.0)) < 5.0:
        failures.append("RX-7 failed to accelerate on the canyon road.")
    if not bool(canyon_report.get("position_finite", false)):
        failures.append("Canyon vehicle transform became non-finite.")
    if not bool(canyon_report.get("finish_marker_present", false)):
        failures.append("RaceFinish marker is missing from the canyon scene.")

    _test_root.queue_free()
    await process_frame
    await process_frame
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _run_suspension_response_test() -> Dictionary:
    var errors: Array[String] = []
    var normal := VehicleController.calculate_suspension_response(0.05, 0.0, 42000.0, 5000.0, 4500.0, 0.10, 0.06, 0.85, 5.0, 5.0)
    var bump_zone := VehicleController.calculate_suspension_response(0.095, 0.0, 42000.0, 5000.0, 4500.0, 0.10, 0.06, 0.85, 5.0, 5.0)
    var full_compression := VehicleController.calculate_suspension_response(0.13, 0.0, 42000.0, 5000.0, 4500.0, 0.10, 0.06, 0.85, 5.0, 5.0)
    var full_rebound := VehicleController.calculate_suspension_response(-0.08, 0.0, 42000.0, 5000.0, 4500.0, 0.10, 0.06, 0.85, 5.0, 5.0)
    var damped_compression := VehicleController.calculate_suspension_response(0.05, 1.0, 42000.0, 5000.0, 4500.0, 0.10, 0.06, 0.85, 5.0, 5.0)
    if absf(float(normal["compression"]) - 0.05) > 0.0001 or float(normal["bump_stop_force"]) > 0.01:
        errors.append("Normal spring range did not remain free of bump-stop force.")
    if float(bump_zone["bump_stop_force"]) <= 0.0:
        errors.append("Bump stop did not add resistance inside its activation zone.")
    if absf(float(full_compression["compression"]) - 0.10) > 0.0001 or float(full_compression["bump_stop_force"]) <= 0.0:
        errors.append("Compression travel did not clamp at its independent limit with a working stop force.")
    if absf(float(full_rebound["compression"]) + 0.06) > 0.0001 or float(full_rebound["rebound_stop_force"]) <= 0.0 or float(full_rebound["total_force"]) >= 0.0:
        errors.append("Rebound travel did not clamp at its independent limit with a working opposing force.")
    if float(damped_compression["damper_force"]) <= 0.0 or float(damped_compression["total_force"]) <= float(normal["total_force"]):
        errors.append("Spring damping was not included in the suspension force response.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "normal_spring_force_n": float(normal["total_force"]),
        "bump_stop_force_n": float(bump_zone["bump_stop_force"]),
        "full_compression_m": float(full_compression["compression"]),
        "full_rebound_m": float(full_rebound["compression"]),
        "rebound_stop_force_n": float(full_rebound["rebound_stop_force"]),
        "damper_force_n": float(damped_compression["damper_force"]),
    }


func _create_test_ground() -> StaticBody3D:
    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var ground_shape := CollisionShape3D.new()
    var plane_shape := BoxShape3D.new()
    plane_shape.size = Vector3(2000.0, 1.0, 2000.0)
    ground_shape.shape = plane_shape
    ground_shape.position.y = -0.5
    ground.add_child(ground_shape)
    return ground


func _run_flat_vehicle_test(
    label: String,
    config_path: String,
    model_path: String
) -> Dictionary:
    var config := load(config_path) as VehicleConfig
    var model := load(model_path) as PackedScene
    if config == null or model == null:
        return {"error": label + " config or model missing"}

    var vehicle := VehicleController.new()
    vehicle.name = "PhysicsTest_" + label.replace(" ", "")
    vehicle.config = config
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.position = Vector3(0.0, 2.0, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(240):
        await physics_frame
    var settled := vehicle.get_telemetry()
    var settled_y := vehicle.global_position.y
    var settled_vertical_speed_mps := absf(vehicle.linear_velocity.y)
    var settled_angular_speed_rad_s := vehicle.angular_velocity.length()
    var settled_max_suspension_velocity_mps := _max_abs_float_array(settled.get("wheel_suspension_compression_velocities_mps", []))
    var max_static_compression_m := 0.0
    for wheel_detail in settled.get("wheel_contact_details", []):
        max_static_compression_m = maxf(max_static_compression_m, float(wheel_detail.get("raw_compression_m", 0.0)))
    var static_peak_vertical_speed_mps := settled_vertical_speed_mps
    var static_peak_angular_speed_rad_s := settled_angular_speed_rad_s
    var static_peak_suspension_velocity_mps := settled_max_suspension_velocity_mps
    for _frame in range(120):
        await physics_frame
        var static_sample := vehicle.get_telemetry()
        static_peak_vertical_speed_mps = maxf(static_peak_vertical_speed_mps, absf(vehicle.linear_velocity.y))
        static_peak_angular_speed_rad_s = maxf(static_peak_angular_speed_rad_s, vehicle.angular_velocity.length())
        static_peak_suspension_velocity_mps = maxf(
            static_peak_suspension_velocity_mps,
            _max_abs_float_array(static_sample.get("wheel_suspension_compression_velocities_mps", []))
        )

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    var acceleration_samples: Array[Dictionary] = []
    var time_to_100_seconds: float = -1.0
    for frame_index in range(1200):
        await physics_frame
        if (frame_index + 1) % 120 == 0:
            var sample := vehicle.get_telemetry()
            acceleration_samples.append({
                "seconds": float(frame_index + 1) / 120.0,
                "speed_kmh": float(sample.get("speed_kmh", 0.0)),
                "engine_rpm": float(sample.get("engine_rpm", 0.0)),
                "gear": sample.get("gear", "1"),
                "driven_slip_ratio": float(sample.get("average_driven_slip_ratio", 0.0)),
                "traction_control_scale": float(sample.get("traction_control_scale", 1.0)),
                "longitudinal_force_sum_n": _sum_float_array(sample.get("wheel_longitudinal_forces_n", [])),
                "linear_speed_mps": float(sample.get("linear_speed_mps", 0.0)),
                "forward_speed_mps": float(sample.get("forward_speed_mps", 0.0)),
                "yaw_rate_rad_s": float(sample.get("yaw_rate_rad_s", 0.0)),
            })
            if time_to_100_seconds < 0.0 and float(sample.get("speed_kmh", 0.0)) >= 100.0:
                time_to_100_seconds = float(frame_index + 1) / 120.0
    var acceleration := vehicle.get_telemetry()
    var accelerated_speed := float(acceleration.get("speed_kmh", 0.0))
    var wheel_spin_report := await _check_rx7_wheel_spin(vehicle, config.wheel_names)

    # Reproduce the reported high-speed cornering condition before braking.
    var cornering_start_speed_kmh := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    var cornering_peak_speed_kmh := cornering_start_speed_kmh
    var cornering_peak_vertical_speed_mps := absf(vehicle.linear_velocity.y)
    var cornering_peak_angular_speed_rad_s := vehicle.angular_velocity.length()
    var cornering_peak_roll_pitch_rate_rad_s := _get_roll_pitch_angular_speed(vehicle)
    var cornering_peak_yaw_rate_rad_s := absf(vehicle.angular_velocity.dot(vehicle.global_basis.y))
    var cornering_peak_suspension_velocity_mps := 0.0
    var cornering_peak_anti_roll_force_n := 0.0
    var cornering_anti_roll_direction_valid := true
    var cornering_min_contacts := 4
    vehicle.set_controls(0.35, 0.0, 0.65, 0.0)
    for _frame in range(240):
        await physics_frame
        var corner_sample := vehicle.get_telemetry()
        cornering_peak_speed_kmh = maxf(cornering_peak_speed_kmh, float(corner_sample.get("speed_kmh", 0.0)))
        cornering_peak_vertical_speed_mps = maxf(cornering_peak_vertical_speed_mps, absf(vehicle.linear_velocity.y))
        cornering_peak_angular_speed_rad_s = maxf(cornering_peak_angular_speed_rad_s, vehicle.angular_velocity.length())
        cornering_peak_roll_pitch_rate_rad_s = maxf(cornering_peak_roll_pitch_rate_rad_s, _get_roll_pitch_angular_speed(vehicle))
        cornering_peak_yaw_rate_rad_s = maxf(cornering_peak_yaw_rate_rad_s, absf(vehicle.angular_velocity.dot(vehicle.global_basis.y)))
        cornering_anti_roll_direction_valid = cornering_anti_roll_direction_valid and _has_correct_anti_roll_force_direction(corner_sample.get("wheel_contact_details", []))
        cornering_peak_suspension_velocity_mps = maxf(
            cornering_peak_suspension_velocity_mps,
            _max_abs_float_array(corner_sample.get("wheel_suspension_compression_velocities_mps", []))
        )
        cornering_peak_anti_roll_force_n = maxf(
            cornering_peak_anti_roll_force_n,
            _max_abs_float_array(corner_sample.get("wheel_anti_roll_forces_n", []))
        )
        cornering_min_contacts = mini(cornering_min_contacts, int(corner_sample.get("wheel_contacts", 0)))
    var cornering_end := vehicle.get_telemetry()

    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var braking := vehicle.get_telemetry()
    var braked_speed := float(braking.get("speed_kmh", 0.0))

    vehicle.set_controls(0.55, 0.0, 0.65, 0.0)
    for _frame in range(240):
        await physics_frame
    var steering_right := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    for _frame in range(120):
        await physics_frame
    vehicle.set_controls(0.55, 0.0, -0.65, 0.0)
    for _frame in range(240):
        await physics_frame
    var steering_left := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(0.0, 0.65, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var reverse := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    var ground := _test_root.get_node("TestGround") as StaticBody3D
    ground.set_meta("surface_friction", 0.35)
    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var low_grip := vehicle.get_telemetry()
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    ground.set_meta("surface_friction", 1.0)

    var wheelbase_geometry := _get_wheelbase_geometry(acceleration.get("wheel_contact_details", []))
    var low_grip_surface_friction := _average_contact_surface_friction(low_grip.get("wheel_contact_details", []))
    var asphalt_speed_at_3s := float(acceleration_samples[2].get("speed_kmh", 0.0)) if acceleration_samples.size() > 2 else 0.0
    var low_grip_speed_kmh := float(low_grip.get("speed_kmh", 0.0))
    var surface_friction_test_passed := (
        absf(low_grip_surface_friction - 0.35) < 0.08
        and low_grip_speed_kmh < asphalt_speed_at_3s * 0.95
    )

    var report := {
        "settled_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "wheel_assembly": _inspect_rx7_wheel_assembly(vehicle),
        "wheel_spin": wheel_spin_report,
        "settled_y": settled_y,
        "settled_vertical_speed_mps": settled_vertical_speed_mps,
        "settled_angular_speed_rad_s": settled_angular_speed_rad_s,
        "settled_max_suspension_velocity_mps": settled_max_suspension_velocity_mps,
        "max_static_compression_m": max_static_compression_m,
        "bump_stop_start_m": config.suspension_compression_travel_m * config.bump_stop_start_ratio,
        "static_peak_vertical_speed_mps": static_peak_vertical_speed_mps,
        "static_peak_angular_speed_rad_s": static_peak_angular_speed_rad_s,
        "static_peak_suspension_velocity_mps": static_peak_suspension_velocity_mps,
        "cornering_start_speed_kmh": cornering_start_speed_kmh,
        "cornering_end_speed_kmh": float(cornering_end.get("speed_kmh", 0.0)),
        "cornering_peak_speed_kmh": cornering_peak_speed_kmh,
        "cornering_peak_vertical_speed_mps": cornering_peak_vertical_speed_mps,
        "cornering_peak_angular_speed_rad_s": cornering_peak_angular_speed_rad_s,
        "cornering_peak_roll_pitch_rate_rad_s": cornering_peak_roll_pitch_rate_rad_s,
        "cornering_peak_yaw_rate_rad_s": cornering_peak_yaw_rate_rad_s,
        "cornering_anti_roll_direction_valid": cornering_anti_roll_direction_valid,
        "cornering_peak_suspension_velocity_mps": cornering_peak_suspension_velocity_mps,
        "cornering_peak_anti_roll_force_n": cornering_peak_anti_roll_force_n,
        "cornering_min_contacts": cornering_min_contacts,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "steering_right_yaw_rate": float(steering_right.get("yaw_rate", 0.0)),
        "steering_left_yaw_rate": float(steering_left.get("yaw_rate", 0.0)),
        "steering_slip_angle_deg": float(steering_right.get("slip_angle_deg", 0.0)),
        "front_axle_anchor_z": wheelbase_geometry.get("front_axle_z", 0.0),
        "rear_axle_anchor_z": wheelbase_geometry.get("rear_axle_z", 0.0),
        "wheelbase_center_offset_m": wheelbase_geometry.get("center_offset_m", 999.0),
        "measured_wheelbase_m": wheelbase_geometry.get("wheelbase_m", 0.0),
        "expected_wheelbase_m": config.wheelbase_m,
        "surface_friction_test_passed": surface_friction_test_passed,
        "asphalt_speed_at_3s_kmh": asphalt_speed_at_3s,
        "low_grip_speed_kmh": low_grip_speed_kmh,
        "low_grip_surface_friction": low_grip_surface_friction,
        "reverse_speed_mps": float(reverse.get("speed_mps", 0.0)),
        "reverse_gear": reverse.get("gear", ""),
        "engine_rpm": float(acceleration.get("engine_rpm", 0.0)),
        "gear": acceleration.get("gear", "1"),
        "wheel_loads": acceleration.get("wheel_loads", []),
        "wheel_long_slip_ratios": acceleration.get("wheel_long_slip_ratios", []),
        "drive_torque_nm": float(acceleration.get("drive_torque_nm", 0.0)),
        "driven_slip_ratio": float(acceleration.get("average_driven_slip_ratio", 0.0)),
        "traction_control_scale": float(acceleration.get("traction_control_scale", 1.0)),
        "wheel_longitudinal_forces_n": acceleration.get("wheel_longitudinal_forces_n", []),
        "wheel_forward_alignments": acceleration.get("wheel_forward_alignments", []),
        "linear_velocity": acceleration.get("linear_velocity", Vector3.ZERO),
        "body_forward": acceleration.get("body_forward", Vector3.FORWARD),
        "acceleration_samples": acceleration_samples,
        "time_to_100_seconds": time_to_100_seconds,
        "position_finite": _is_finite_vector(vehicle.global_position),
        "velocity_finite": _is_finite_vector(vehicle.linear_velocity),
    }
    vehicle.queue_free()
    await process_frame
    return report



func _run_rx7_cornering_variant(disable_anti_roll: bool) -> Dictionary:
    var base_config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    if base_config == null or model == null:
        return {"error": "RX-7 cornering diagnostic config or model missing"}
    var variant_config := base_config.duplicate(true) as VehicleConfig
    if disable_anti_roll:
        variant_config.front_anti_roll_stiffness_n_m = 0.0
        variant_config.rear_anti_roll_stiffness_n_m = 0.0

    var vehicle := VehicleController.new()
    vehicle.name = "RX7_AntiRollDisabledDiagnostic" if disable_anti_roll else "RX7_CorneringDiagnostic"
    vehicle.config = variant_config
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.position = Vector3(0.0, 2.0, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(1200):
        await physics_frame

    var start := vehicle.get_telemetry()
    var start_speed_kmh := float(start.get("speed_kmh", 0.0))
    var peak_vertical_speed_mps := absf(vehicle.linear_velocity.y)
    var peak_angular_speed_rad_s := vehicle.angular_velocity.length()
    var peak_roll_pitch_rate_rad_s := _get_roll_pitch_angular_speed(vehicle)
    var peak_yaw_rate_rad_s := absf(vehicle.angular_velocity.dot(vehicle.global_basis.y))
    var peak_suspension_velocity_mps := 0.0
    var peak_anti_roll_force_n := 0.0
    var anti_roll_direction_valid := true
    var min_contacts := 4
    vehicle.set_controls(0.35, 0.0, 0.65, 0.0)
    for _frame in range(240):
        await physics_frame
        var sample := vehicle.get_telemetry()
        peak_vertical_speed_mps = maxf(peak_vertical_speed_mps, absf(vehicle.linear_velocity.y))
        peak_angular_speed_rad_s = maxf(peak_angular_speed_rad_s, vehicle.angular_velocity.length())
        peak_roll_pitch_rate_rad_s = maxf(peak_roll_pitch_rate_rad_s, _get_roll_pitch_angular_speed(vehicle))
        peak_yaw_rate_rad_s = maxf(peak_yaw_rate_rad_s, absf(vehicle.angular_velocity.dot(vehicle.global_basis.y)))
        anti_roll_direction_valid = anti_roll_direction_valid and _has_correct_anti_roll_force_direction(sample.get("wheel_contact_details", []))
        peak_suspension_velocity_mps = maxf(
            peak_suspension_velocity_mps,
            _max_abs_float_array(sample.get("wheel_suspension_compression_velocities_mps", []))
        )
        peak_anti_roll_force_n = maxf(
            peak_anti_roll_force_n,
            _max_abs_float_array(sample.get("wheel_anti_roll_forces_n", []))
        )
        min_contacts = mini(min_contacts, int(sample.get("wheel_contacts", 0)))

    var finish := vehicle.get_telemetry()
    var report := {
        "anti_roll_disabled": disable_anti_roll,
        "cornering_start_speed_kmh": start_speed_kmh,
        "cornering_end_speed_kmh": float(finish.get("speed_kmh", 0.0)),
        "cornering_peak_vertical_speed_mps": peak_vertical_speed_mps,
        "cornering_peak_angular_speed_rad_s": peak_angular_speed_rad_s,
        "cornering_peak_roll_pitch_rate_rad_s": peak_roll_pitch_rate_rad_s,
        "cornering_peak_yaw_rate_rad_s": peak_yaw_rate_rad_s,
        "cornering_anti_roll_direction_valid": anti_roll_direction_valid,
        "cornering_peak_suspension_velocity_mps": peak_suspension_velocity_mps,
        "cornering_peak_anti_roll_force_n": peak_anti_roll_force_n,
        "cornering_min_contacts": min_contacts,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _inspect_rx7_wheel_assembly(vehicle: VehicleController) -> Dictionary:
    var expected := {
        "t01": ["Entity94", "Entity93", "Entity92", "Entity95"],
        "t02": ["Entity100", "Entity99", "Entity98", "Entity101"],
        "t03": ["Entity106", "Entity105", "Entity104", "Entity107"],
        "t04": ["Entity112", "Entity111", "Entity110", "Entity113"],
    }
    var calipers := {
        "t01": "Entity96",
        "t02": "Entity102",
        "t03": "Entity108",
        "t04": "Entity114",
    }
    var errors: Array[String] = []
    var mesh_counts := {}
    for wheel_name in expected:
        var spin_pivot := vehicle.find_child(wheel_name + "_SpinPivot", true, false) as Node3D
        if spin_pivot == null:
            errors.append(wheel_name + " spin pivot is missing")
            continue
        var wheel_root := spin_pivot.get_node_or_null(wheel_name) as MeshInstance3D
        if wheel_root == null:
            errors.append(wheel_name + " wheel root mesh is missing")
            continue
        var expected_parts: Array = expected[wheel_name]
        mesh_counts[wheel_name] = 1 + wheel_root.get_child_count()
        if wheel_root.get_child_count() != expected_parts.size():
            errors.append(wheel_name + " expected %d attached parts, got %d" % [expected_parts.size(), wheel_root.get_child_count()])
        for part_name in expected_parts:
            var part := wheel_root.get_node_or_null(part_name) as MeshInstance3D
            if part == null or part.mesh == null:
                errors.append(wheel_name + " missing rotating mesh " + part_name)
        var steer_pivot := vehicle.find_child(wheel_name + "_SteerPivot", true, false) as Node3D
        var caliper := vehicle.find_child(String(calipers[wheel_name]), true, false) as MeshInstance3D
        if steer_pivot == null or caliper == null:
            errors.append(wheel_name + " steering pivot or brake caliper is missing")
        elif caliper.get_parent() != steer_pivot:
            errors.append(String(calipers[wheel_name]) + " is not attached to the steering pivot")
        elif spin_pivot.is_ancestor_of(caliper):
            errors.append(String(calipers[wheel_name]) + " is incorrectly attached to the rotating wheel")
    var chassis_mesh_names := ["Entity87", "Entity88", "Entity89", "Entity90"]
    for mesh_name in chassis_mesh_names:
        var chassis_mesh := vehicle.find_child(mesh_name, true, false) as MeshInstance3D
        if chassis_mesh == null:
            errors.append("missing chassis-mounted mesh " + mesh_name)
            continue
        for wheel_name in expected:
            var wheel_root := vehicle.find_child(wheel_name + "_SpinPivot", true, false)
            if wheel_root != null and wheel_root.is_ancestor_of(chassis_mesh):
                errors.append(mesh_name + " was incorrectly attached to rotating wheel " + wheel_name)

    return {"valid": errors.is_empty(), "errors": errors, "mesh_counts": mesh_counts}


func _check_rx7_wheel_spin(vehicle: VehicleController, wheel_names: PackedStringArray) -> Dictionary:
    var before := {}
    var caliper_local_basis_before := {}
    var rotor_basis_before := {}
    var rotor_names := {
        "t01": "Entity95",
        "t02": "Entity101",
        "t03": "Entity107",
        "t04": "Entity113",
    }
    var caliper_names := {
        "t01": "Entity96",
        "t02": "Entity102",
        "t03": "Entity108",
        "t04": "Entity114",
    }
    for wheel_name in wheel_names:
        var pivot := vehicle.find_child(wheel_name + "_SpinPivot", true, false) as Node3D
        var steer_pivot := vehicle.find_child(wheel_name + "_SteerPivot", true, false) as Node3D
        var rotor := vehicle.find_child(String(rotor_names.get(wheel_name, "")), true, false) as Node3D
        var caliper := vehicle.find_child(String(caliper_names.get(wheel_name, "")), true, false) as Node3D
        if pivot != null:
            before[wheel_name] = pivot.global_basis
        if rotor != null:
            rotor_basis_before[wheel_name] = rotor.global_basis
        if caliper != null and steer_pivot != null and caliper.get_parent() == steer_pivot:
            caliper_local_basis_before[wheel_name] = caliper.transform.basis
    for _frame in range(12):
        await physics_frame
    var rotated := {}
    var rotors_rotated := {}
    var calipers_stationary := {}
    var all_rotated := before.size() == 4
    var all_rotors_rotated := rotor_basis_before.size() == 4
    var all_calipers_stationary := caliper_local_basis_before.size() == 4
    for wheel_name in before:
        var pivot := vehicle.find_child(wheel_name + "_SpinPivot", true, false) as Node3D
        var rotor := vehicle.find_child(String(rotor_names[wheel_name]), true, false) as Node3D
        var caliper := vehicle.find_child(String(caliper_names[wheel_name]), true, false) as Node3D
        var steer_pivot := vehicle.find_child(wheel_name + "_SteerPivot", true, false) as Node3D
        var start_basis: Basis = before[wheel_name]
        var changed := pivot != null and (
            (pivot.global_basis.x - start_basis.x).length() > 0.001
            or (pivot.global_basis.y - start_basis.y).length() > 0.001
            or (pivot.global_basis.z - start_basis.z).length() > 0.001
        )
        var rotor_start: Basis = rotor_basis_before.get(wheel_name, Basis.IDENTITY)
        var rotor_changed := rotor != null and (
            (rotor.global_basis.x - rotor_start.x).length() > 0.001
            or (rotor.global_basis.y - rotor_start.y).length() > 0.001
            or (rotor.global_basis.z - rotor_start.z).length() > 0.001
        )
        var caliper_start: Basis = caliper_local_basis_before.get(wheel_name, Basis.IDENTITY)
        var caliper_unchanged := caliper != null and steer_pivot != null and caliper.get_parent() == steer_pivot and (
            (caliper.transform.basis.x - caliper_start.x).length() <= 0.001
            and (caliper.transform.basis.y - caliper_start.y).length() <= 0.001
            and (caliper.transform.basis.z - caliper_start.z).length() <= 0.001
        )
        rotated[wheel_name] = changed
        rotors_rotated[wheel_name] = rotor_changed
        calipers_stationary[wheel_name] = caliper_unchanged
        all_rotated = all_rotated and changed
        all_rotors_rotated = all_rotors_rotated and rotor_changed
        all_calipers_stationary = all_calipers_stationary and caliper_unchanged
    return {
        "all_wheels_rotated": all_rotated,
        "rotated": rotated,
        "all_brake_rotors_rotated": all_rotors_rotated,
        "brake_rotors_rotated": rotors_rotated,
        "all_brake_calipers_stationary": all_calipers_stationary,
        "brake_calipers_stationary": calipers_stationary,
    }


func _run_rx7_arch_clearance_test() -> Dictionary:
    var config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    if config == null or model == null:
        return {"valid": false, "errors": ["RX-7 arch clearance test could not load its config or model"]}

    var vehicle := VehicleController.new()
    vehicle.name = "RX7ArchClearanceDiagnostic"
    vehicle.config = config.duplicate(true) as VehicleConfig
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.position = Vector3(0.0, 5.0, 0.0)
    _test_root.add_child(vehicle)
    await physics_frame
    vehicle.freeze = true

    var arch_names := {
        "t01": "Entity87",
        "t03": "Entity89",
        "t02": "Entity88",
        "t04": "Entity90",
    }
    var arch_bodies: Array[StaticBody3D] = []
    var arch_bodies_by_wheel := {}
    var arch_local_transforms := {}
    var arch_errors: Array[String] = []
    for wheel_name in arch_names:
        var arch_mesh := vehicle.find_child(String(arch_names[wheel_name]), true, false) as MeshInstance3D
        if arch_mesh == null or arch_mesh.mesh == null:
            arch_errors.append("Missing RX-7 wheel-arch mesh " + String(arch_names[wheel_name]))
            continue
        var arch_shape := arch_mesh.mesh.create_trimesh_shape()
        if arch_shape == null:
            arch_errors.append("Could not build triangle collision for " + String(arch_names[wheel_name]))
            continue
        var arch_body := StaticBody3D.new()
        arch_body.name = "ArchProbe_" + String(wheel_name)
        arch_body.collision_layer = 16
        arch_body.collision_mask = 0
        var arch_collision := CollisionShape3D.new()
        arch_collision.shape = arch_shape
        arch_body.add_child(arch_collision)
        _test_root.add_child(arch_body)
        arch_body.global_transform = arch_mesh.global_transform
        arch_bodies.append(arch_body)
        arch_bodies_by_wheel[String(wheel_name)] = arch_body
        arch_local_transforms[String(wheel_name)] = vehicle.global_transform.affine_inverse() * arch_mesh.global_transform

    var outer_fender_names := {
        "t01": "Entity16",
        "t03": "Entity17",
        "t02": "roof_rear-",
        "t04": "roof_rear-",
    }
    var outer_bodies: Array[StaticBody3D] = []
    var outer_bodies_by_wheel := {}
    var outer_local_transforms := {}
    for wheel_name in outer_fender_names:
        var outer_mesh := vehicle.find_child(String(outer_fender_names[wheel_name]), true, false) as MeshInstance3D
        if outer_mesh == null or outer_mesh.mesh == null:
            arch_errors.append("Missing RX-7 outer fender mesh " + String(outer_fender_names[wheel_name]))
            continue
        var outer_shape := outer_mesh.mesh.create_trimesh_shape()
        if outer_shape == null:
            arch_errors.append("Could not build outer fender collision for " + String(outer_fender_names[wheel_name]))
            continue
        var outer_body := StaticBody3D.new()
        outer_body.name = "OuterFenderProbe_" + String(wheel_name)
        outer_body.collision_layer = 32
        outer_body.collision_mask = 0
        var outer_collision := CollisionShape3D.new()
        outer_collision.shape = outer_shape
        outer_body.add_child(outer_collision)
        _test_root.add_child(outer_body)
        outer_body.global_transform = outer_mesh.global_transform
        outer_bodies.append(outer_body)
        outer_bodies_by_wheel[String(wheel_name)] = outer_body
        outer_local_transforms[String(wheel_name)] = vehicle.global_transform.affine_inverse() * outer_mesh.global_transform

    await physics_frame
    var errors := arch_errors.duplicate()
    var results := {}
    var probe := SphereShape3D.new()
    probe.radius = 0.005
    var outer_probe := SphereShape3D.new()
    outer_probe.radius = 0.0001
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = probe
    query.collision_mask = 16
    query.margin = 0.0
    query.collide_with_bodies = true
    query.collide_with_areas = false
    var space := vehicle.get_world_3d().direct_space_state
    var maximum_samples := 0
    var total_hits := 0
    var contact_details := {}

    for wheel in vehicle._wheel_states:
        var wheel_name := String(wheel["name"])
        var tire := vehicle.find_child(wheel_name, true, false) as MeshInstance3D
        var steer_pivot := wheel["steer_pivot"] as Node3D
        var spin_pivot := wheel["spin_pivot"] as Node3D
        if tire == null or tire.mesh == null or steer_pivot == null or spin_pivot == null:
            errors.append(wheel_name + " tyre or wheel pivots are missing")
            continue
        var anchor_local: Vector3 = wheel["anchor_local"]
        var base_vehicle_transform := vehicle.global_transform
        var original_transform := steer_pivot.global_transform
        var original_spin_basis := spin_pivot.basis
        var scenarios: Array[Dictionary] = [
            {"name": "rest", "offset": Vector3.ZERO, "steer": 0.0, "roll_deg": 0.0},
            {"name": "full_compression", "offset": Vector3.UP * config.suspension_compression_travel_m, "steer": 0.0, "roll_deg": 0.0},
            {"name": "full_droop", "offset": Vector3.DOWN * config.suspension_rebound_travel_m, "steer": 0.0, "roll_deg": 0.0},
        ]
        for compression_m in [0.025, 0.05, 0.075, 0.09, config.suspension_compression_travel_m]:
            scenarios.append({
                "name": "compression_%.2f" % compression_m,
                "offset": Vector3.UP * compression_m,
                "steer": 0.0,
                "roll_deg": 0.0,
            })
            if bool(wheel["is_front"]):
                scenarios.append({
                    "name": "compression_%.2f_steered_left" % compression_m,
                    "offset": Vector3.UP * compression_m,
                    "steer": config.max_steer_angle_rad,
                    "roll_deg": 0.0,
                })
                scenarios.append({
                    "name": "compression_%.2f_steered_right" % compression_m,
                    "offset": Vector3.UP * compression_m,
                    "steer": -config.max_steer_angle_rad,
                    "roll_deg": 0.0,
                })
        if bool(wheel["is_front"]):
            scenarios.append({"name": "steer_left", "offset": Vector3.ZERO, "steer": config.max_steer_angle_rad, "roll_deg": 0.0})
            scenarios.append({"name": "steer_right", "offset": Vector3.ZERO, "steer": -config.max_steer_angle_rad, "roll_deg": 0.0})
            scenarios.append({"name": "full_compression_steer_left", "offset": Vector3.UP * config.suspension_compression_travel_m, "steer": config.max_steer_angle_rad, "roll_deg": 0.0})
            scenarios.append({"name": "full_compression_steer_right", "offset": Vector3.UP * config.suspension_compression_travel_m, "steer": -config.max_steer_angle_rad, "roll_deg": 0.0})
        for slope_degrees in [15.0, 30.0, 45.0]:
            for slope_sign in [-1.0, 1.0]:
                # The corrected visual wheel center stays on the suspension axis;
                # slope normal must not introduce a lateral wheel-center offset.
                var slope_offset := Vector3.ZERO
                scenarios.append({
                    "name": "slope_%d_%s" % [int(slope_degrees), "left" if slope_sign < 0.0 else "right"],
                    "offset": slope_offset,
                    "steer": 0.0,
                    "roll_deg": slope_degrees * slope_sign,
                })
                scenarios.append({
                    "name": "slope_%d_compressed_%s" % [int(slope_degrees), "left" if slope_sign < 0.0 else "right"],
                    "offset": slope_offset + Vector3.UP * config.suspension_compression_travel_m,
                    "steer": config.max_steer_angle_rad if bool(wheel["is_front"]) else 0.0,
                    "roll_deg": slope_degrees * slope_sign,
                })
                scenarios.append({
                    "name": "slope_%d_drooped_%s" % [int(slope_degrees), "left" if slope_sign < 0.0 else "right"],
                    "offset": slope_offset + Vector3.DOWN * config.suspension_rebound_travel_m,
                    "steer": 0.0,
                    "roll_deg": slope_degrees * slope_sign,
                })

        for scenario in scenarios:
            var roll_transform := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(scenario["roll_deg"]))), Vector3.ZERO)
            vehicle.global_transform = base_vehicle_transform * roll_transform
            for arch_key in arch_bodies_by_wheel:
                var proxy: StaticBody3D = arch_bodies_by_wheel[arch_key]
                var arch_local: Transform3D = arch_local_transforms[arch_key]
                proxy.global_transform = vehicle.global_transform * arch_local
            for outer_key in outer_bodies_by_wheel:
                var outer_proxy: StaticBody3D = outer_bodies_by_wheel[outer_key]
                var outer_local: Transform3D = outer_local_transforms[outer_key]
                outer_proxy.global_transform = vehicle.global_transform * outer_local
            await physics_frame
            var scenario_offset: Vector3 = scenario["offset"]
            var anchor_world: Vector3 = vehicle.global_transform * anchor_local
            var world_offset: Vector3 = vehicle.global_basis * scenario_offset
            steer_pivot.global_position = anchor_world + world_offset
            steer_pivot.rotation.y = float(scenario["steer"])
            spin_pivot.basis = Basis.IDENTITY
            var liner_hit_samples := 0
            var outer_hit_samples := 0
            var scenario_contacts: Array[Dictionary] = []
            for angle_index in range(32):
                var angle := TAU * float(angle_index) / 32.0
                for lateral_offset in [-0.12, -0.06, 0.0, 0.06, 0.12]:
                    var tire_local_point := Vector3(
                        lateral_offset,
                        cos(angle) * config.wheel_radius,
                        sin(angle) * config.wheel_radius
                    )
                    query.transform = Transform3D(Basis.IDENTITY, tire.global_transform * tire_local_point)
                    query.collision_mask = 16
                    query.shape = probe
                    if not space.intersect_shape(query, 1).is_empty():
                        liner_hit_samples += 1
                    query.collision_mask = 32
                    query.shape = outer_probe
                    if not space.intersect_shape(query, 1).is_empty():
                        outer_hit_samples += 1
                        if scenario_contacts.size() < 3:
                            var rest_info := space.get_rest_info(query)
                            if not rest_info.is_empty():
                                scenario_contacts.append({
                                    "point": str(rest_info.get("point", Vector3.ZERO)),
                                    "normal": str(rest_info.get("normal", Vector3.ZERO)),
                                    "tire_sample": str(tire_local_point),
                                })
            var scenario_key := wheel_name + "/" + String(scenario["name"])
            results[scenario_key] = {"inner_liner": liner_hit_samples, "outer_fender": outer_hit_samples}
            if not scenario_contacts.is_empty():
                contact_details[scenario_key] = scenario_contacts
            maximum_samples = maxi(maximum_samples, outer_hit_samples)
            total_hits += outer_hit_samples

        vehicle.global_transform = base_vehicle_transform
        for arch_key in arch_bodies_by_wheel:
            var proxy: StaticBody3D = arch_bodies_by_wheel[arch_key]
            var arch_local: Transform3D = arch_local_transforms[arch_key]
            proxy.global_transform = base_vehicle_transform * arch_local
        await physics_frame
        steer_pivot.global_transform = original_transform
        spin_pivot.basis = original_spin_basis

    if total_hits > 0:
        errors.append("Tyre surface probes intersected outer fender geometry in %d samples (maximum per scenario: %d)" % [total_hits, maximum_samples])

    for arch_body in arch_bodies:
        arch_body.queue_free()
    for outer_body in outer_bodies:
        outer_body.queue_free()
    vehicle.queue_free()
    await process_frame
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "total_intersection_samples": total_hits,
        "maximum_intersection_samples_per_scenario": maximum_samples,
        "scenario_samples": results,
        "contact_details": contact_details,
        "arch_meshes_checked": arch_names,
        "outer_fender_meshes_checked": outer_fender_names,
        "tire_probe": {"circumference_samples": 32, "width_offsets_m": [-0.12, -0.06, 0.0, 0.06, 0.12], "inner_liner_probe_radius_m": probe.radius, "outer_fender_probe_radius_m": outer_probe.radius},
    }


func _run_rx7_airborne_test() -> Dictionary:
    var config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    if config == null or model == null:
        return {"error": "RX-7 airborne diagnostic could not load its config or model"}

    var vehicle := VehicleController.new()
    vehicle.name = "AirborneDiagnosticRX7"
    vehicle.config = config.duplicate(true) as VehicleConfig
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.position = Vector3(0.0, 35.0, 0.0)
    _test_root.add_child(vehicle)
    vehicle.linear_velocity = Vector3(0.0, 0.0, -25.0)
    vehicle.angular_velocity = Vector3.ZERO

    var maximum_angular_speed := 0.0
    for _frame in range(120):
        await physics_frame
        maximum_angular_speed = maxf(maximum_angular_speed, vehicle.angular_velocity.length())

    var sample := vehicle.get_telemetry()
    var report := {
        "wheel_contacts": int(sample.get("wheel_contacts", -1)),
        "max_angular_speed_rad_s": maximum_angular_speed,
        "final_angular_velocity": vehicle.angular_velocity,
        "wheel_suspension_forces_n": sample.get("wheel_suspension_forces_n", []),
        "wheel_longitudinal_forces_n": sample.get("wheel_longitudinal_forces_n", []),
        "wheel_lateral_forces_n": sample.get("wheel_lateral_forces_n", []),
        "position_y": vehicle.global_position.y,
        "linear_velocity": vehicle.linear_velocity,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_canyon_spawn_test() -> Dictionary:
    var track_scene := load("res://CTTOUGED_candidate.tscn") as PackedScene
    if track_scene == null:
        return {"error": "CTTOUGED candidate scene missing"}

    var track := track_scene.instantiate() as Node3D
    for preview_name in ["Preview_Camera", "Preview_Sun", "Preview_Environment"]:
        var preview_node := track.get_node_or_null(preview_name)
        if preview_node != null:
            track.remove_child(preview_node)
            preview_node.free()
    _test_root.add_child(track)
    # The road's StaticBody3D must be registered before the spawn ray or vehicle is created.
    await physics_frame

    var start_marker := track.get_node_or_null("Route_Markers/RaceStart") as Marker3D
    if start_marker == null:
        return {"error": "RaceStart marker missing"}

    var spawn_position := start_marker.global_position
    var space := track.get_world_3d().direct_space_state
    var spawn_ray := PhysicsRayQueryParameters3D.create(
        spawn_position + Vector3.UP * 30.0,
        spawn_position - Vector3.UP * 30.0,
        1
    )
    spawn_ray.hit_back_faces = true
    var spawn_surface_hit := space.intersect_ray(spawn_ray)
    var spawn_surface_position: Vector3 = spawn_surface_hit.get("position", Vector3.ZERO)

    var config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    var vehicle := VehicleController.new()
    vehicle.name = "CanyonSpawnRX7"
    vehicle.config = config
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.global_transform = start_marker.global_transform
    _test_root.add_child(vehicle)

    for _frame in range(240):
        await physics_frame
    var settled := vehicle.get_telemetry()
    var settled_y := vehicle.global_position.y
    var settled_surface_normal := _get_average_contact_normal(settled.get("wheel_contact_details", []))
    var settled_vertical_speed_mps := absf(vehicle.linear_velocity.dot(settled_surface_normal))
    var settled_linear_speed_mps := vehicle.linear_velocity.length()
    var settled_angular_speed_rad_s := _get_roll_pitch_angular_speed(vehicle)
    var settled_max_suspension_velocity_mps := _max_abs_float_array(settled.get("wheel_suspension_compression_velocities_mps", []))
    var static_peak_vertical_speed_mps := settled_vertical_speed_mps
    var static_peak_linear_speed_mps := settled_linear_speed_mps
    var static_peak_angular_speed_rad_s := settled_angular_speed_rad_s
    var static_peak_suspension_velocity_mps := settled_max_suspension_velocity_mps
    for _frame in range(120):
        await physics_frame
        var static_sample := vehicle.get_telemetry()
        var sample_surface_normal := _get_average_contact_normal(static_sample.get("wheel_contact_details", []))
        static_peak_vertical_speed_mps = maxf(static_peak_vertical_speed_mps, absf(vehicle.linear_velocity.dot(sample_surface_normal)))
        static_peak_linear_speed_mps = maxf(static_peak_linear_speed_mps, vehicle.linear_velocity.length())
        static_peak_angular_speed_rad_s = maxf(static_peak_angular_speed_rad_s, _get_roll_pitch_angular_speed(vehicle))
        static_peak_suspension_velocity_mps = maxf(
            static_peak_suspension_velocity_mps,
            _max_abs_float_array(static_sample.get("wheel_suspension_compression_velocities_mps", []))
        )
    vehicle.set_controls(0.4, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var driving := vehicle.get_telemetry()

    var report := {
        "wheel_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "settled_y": settled_y,
        "settled_vertical_speed_mps": settled_vertical_speed_mps,
        "settled_linear_speed_mps": settled_linear_speed_mps,
        "settled_surface_normal": settled_surface_normal,
        "settled_angular_speed_rad_s": settled_angular_speed_rad_s,
        "settled_max_suspension_velocity_mps": settled_max_suspension_velocity_mps,
        "static_peak_vertical_speed_mps": static_peak_vertical_speed_mps,
        "static_peak_linear_speed_mps": static_peak_linear_speed_mps,
        "static_peak_angular_speed_rad_s": static_peak_angular_speed_rad_s,
        "static_peak_suspension_velocity_mps": static_peak_suspension_velocity_mps,
        "race_start_position": spawn_position,
        "spawn_surface_hit": not spawn_surface_hit.is_empty(),
        "spawn_surface_position": spawn_surface_position,
        "spawn_surface_height_delta_m": spawn_position.y - spawn_surface_position.y if not spawn_surface_hit.is_empty() else INF,
        "spawn_surface_collider": String((spawn_surface_hit.get("collider") as Node).name) if not spawn_surface_hit.is_empty() and spawn_surface_hit.get("collider") is Node else "",
        "speed_kmh": float(driving.get("speed_kmh", 0.0)),
        "position": vehicle.global_position,
        "position_finite": _is_finite_vector(vehicle.global_position),
        "finish_marker_present": track.get_node_or_null("Route_Markers/RaceFinish") != null,
    }
    vehicle.queue_free()
    track.queue_free()
    await process_frame
    return report


func _validate_vehicle_report(label: String, report: Dictionary, failures: Array[String]) -> void:
    if report.has("error"):
        failures.append(String(report["error"]))
        return
    if int(report.get("settled_contacts", 0)) < 3:
        failures.append(label + " did not settle on at least three wheels.")
    if int(report.get("wheel_visuals_found", 0)) != 4:
        failures.append(label + " did not bind all four original wheel pivots.")
    var assembly: Dictionary = report.get("wheel_assembly", {})
    if not bool(assembly.get("valid", false)):
        failures.append(label + " wheel sub-mesh hierarchy is incomplete: " + str(assembly.get("errors", [])))
    var spin: Dictionary = report.get("wheel_spin", {})
    if not bool(spin.get("all_wheels_rotated", false)):
        failures.append(label + " did not rotate all four wheel visual assemblies: " + str(spin.get("rotated", {})))
    if not bool(spin.get("all_brake_rotors_rotated", false)):
        failures.append(label + " brake rotors did not rotate with the wheels: " + str(spin.get("brake_rotors_rotated", {})))
    if not bool(spin.get("all_brake_calipers_stationary", false)):
        failures.append(label + " brake calipers did not remain fixed to the steering pivots: " + str(spin.get("brake_calipers_stationary", {})))
    if float(report.get("settled_y", 0.0)) < 0.35 or float(report.get("settled_y", 0.0)) > 1.0:
        failures.append(label + " static ride height is outside the expected range.")
    if float(report.get("settled_vertical_speed_mps", INF)) > 0.25:
        failures.append(label + " suspension did not settle vertically within the stability threshold.")
    if float(report.get("settled_angular_speed_rad_s", INF)) > 0.45:
        failures.append(label + " chassis continued oscillating after the settling period.")
    if float(report.get("settled_max_suspension_velocity_mps", INF)) > 0.20:
        failures.append(label + " suspension compression velocity remained unstable after settling.")
    if label == "RX-7" and float(report.get("max_static_compression_m", INF)) >= float(report.get("bump_stop_start_m", 0.0)):
        failures.append(label + " static spring compression already reaches the bump-stop activation zone.")
    var accelerated_speed: float = float(report.get("acceleration_speed_kmh", 0.0))
    var braked_speed: float = float(report.get("braking_speed_kmh", 0.0))
    if accelerated_speed < 10.0:
        failures.append(label + " acceleration was too weak.")
    if braked_speed >= accelerated_speed:
        failures.append(label + " service brakes did not reduce speed.")
    if float(report.get("steering_right_yaw_rate", 0.0)) > -0.03:
        failures.append(label + " right steering input produced the wrong yaw direction.")
    if float(report.get("steering_left_yaw_rate", 0.0)) < 0.03:
        failures.append(label + " left steering input produced the wrong yaw direction.")
    if absf(float(report.get("wheelbase_center_offset_m", 999.0))) > 0.25:
        failures.append(label + " wheelbase is not centered on the vehicle physics origin.")
    if absf(float(report.get("measured_wheelbase_m", 0.0)) - float(report.get("expected_wheelbase_m", 0.0))) > 0.35:
        failures.append(label + " measured wheelbase does not match the vehicle configuration.")
    if not bool(report.get("surface_friction_test_passed", false)):
        failures.append(label + " surface_friction metadata did not reduce available grip.")
    if float(report.get("reverse_speed_mps", 0.0)) > -1.2 or String(report.get("reverse_gear", "")) != "R":
        failures.append(label + " reverse drive did not remain engaged above walking speed.")
    if not bool(report.get("position_finite", false)) or not bool(report.get("velocity_finite", false)):
        failures.append(label + " physics produced a non-finite transform or velocity.")


func _sum_float_array(values: Array) -> float:
    var total := 0.0
    for value in values:
        total += float(value)
    return total


func _max_abs_float_array(values: Array) -> float:
    var maximum := 0.0
    for value in values:
        maximum = maxf(maximum, absf(float(value)))
    return maximum


func _get_average_contact_normal(details: Array) -> Vector3:
    var normal_sum := Vector3.ZERO
    var contact_count := 0
    for detail in details:
        if not detail is Dictionary or not bool(detail.get("contact", false)):
            continue
        var contact_normal: Vector3 = detail.get("contact_normal", Vector3.UP)
        normal_sum += contact_normal.normalized()
        contact_count += 1
    return normal_sum.normalized() if contact_count > 0 and normal_sum.length_squared() > 0.001 else Vector3.UP


func _get_roll_pitch_angular_speed(vehicle: VehicleController) -> float:
    var local_angular_velocity: Vector3 = vehicle.global_basis.inverse() * vehicle.angular_velocity
    return Vector2(local_angular_velocity.x, local_angular_velocity.z).length()


func _has_correct_anti_roll_force_direction(details: Array) -> bool:
    for front_axle in [true, false]:
        var left: Dictionary = {}
        var right: Dictionary = {}
        for detail in details:
            if not detail is Dictionary or not bool(detail.get("contact", false)):
                continue
            if bool(detail.get("is_front", false)) != front_axle:
                continue
            var anchor: Vector3 = detail.get("anchor_local", Vector3.ZERO)
            if anchor.x < 0.0:
                left = detail
            elif anchor.x > 0.0:
                right = detail
        if left.is_empty() or right.is_empty():
            continue
        var compression_difference := float(right.get("compression_m", 0.0)) - float(left.get("compression_m", 0.0))
        if absf(compression_difference) < 0.0001:
            continue
        var expected_sign := signf(compression_difference)
        var right_force := float(right.get("anti_roll_force_n", 0.0))
        var left_force := float(left.get("anti_roll_force_n", 0.0))
        if right_force * expected_sign < -0.01 or left_force * expected_sign > 0.01:
            return false
    return true


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


func _reset_vehicle_for_smoke_test(vehicle: VehicleController) -> void:
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    vehicle.freeze = true
    vehicle.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, 0.0))
    vehicle.reset_physics_interpolation()
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.sleeping = false
    vehicle.freeze = false


func _get_wheelbase_geometry(details: Array) -> Dictionary:
    var front_z: Array[float] = []
    var rear_z: Array[float] = []
    for detail in details:
        if not detail is Dictionary:
            continue
        var anchor: Vector3 = detail.get("anchor_local", Vector3.ZERO)
        if bool(detail.get("is_front", false)):
            front_z.append(anchor.z)
        else:
            rear_z.append(anchor.z)
    if front_z.is_empty() or rear_z.is_empty():
        return {"front_axle_z": 0.0, "rear_axle_z": 0.0, "center_offset_m": 999.0, "wheelbase_m": 0.0}
    var front_mean := _mean_float_array(front_z)
    var rear_mean := _mean_float_array(rear_z)
    return {
        "front_axle_z": front_mean,
        "rear_axle_z": rear_mean,
        "center_offset_m": (front_mean + rear_mean) * 0.5,
        "wheelbase_m": absf(front_mean - rear_mean),
    }


func _average_contact_surface_friction(details: Array) -> float:
    var total := 0.0
    var count := 0
    for detail in details:
        if detail is Dictionary and bool(detail.get("contact", false)):
            total += float(detail.get("surface_friction", 1.0))
            count += 1
    return total / float(count) if count > 0 else 1.0


func _mean_float_array(values: Array[float]) -> float:
    var total := 0.0
    for value in values:
        total += value
    return total / float(values.size()) if not values.is_empty() else 0.0
