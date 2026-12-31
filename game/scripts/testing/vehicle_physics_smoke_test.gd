extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")
const BodyDynamics = preload("res://game/scripts/vehicle/arcade_body_dynamics.gd")
const PowerSystem = preload("res://game/scripts/vehicle/arcade_power_system.gd")
const DirectionControl = preload("res://game/scripts/vehicle/arcade_direction_control.gd")
const PhysicsTunerScript = preload("res://game/scripts/ui/physics_tuner.gd")
const TireModel = preload("res://game/scripts/vehicle/vehicle_tire_model.gd")
const DifferentialModel = preload("res://game/scripts/vehicle/vehicle_differential_model.gd")
const BrakingModel = preload("res://game/scripts/vehicle/vehicle_braking_model.gd")
const SteeringModel = preload("res://game/scripts/vehicle/vehicle_steering_model.gd")
const DrivetrainModel = preload("res://game/scripts/vehicle/vehicle_drivetrain_model.gd")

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
    var tap_scenario_report := await _run_rx7_short_tap_test()
    var drift_scenario_report := await _run_rx7_drift_scenario_test()
    var large_angle_tap_report := await _run_rx7_large_angle_tap_test()
    var motion_report := _run_arcade_motion_test()
    var power_report := _run_power_system_test()
    var steering_report := _run_direction_control_test()
    var brake_report := _run_braking_test()
    var reset_report := _run_runtime_reset_test()
    var airborne_force_report := _run_airborne_force_test()
    var differential_report := _run_differential_test()
    var yaw_inertia_report := _run_yaw_inertia_test()
    var tire_model_report := _run_new_tire_model_test()
    var new_differential_report := _run_new_differential_test()
    var new_braking_report := _run_new_braking_test()
    var new_steering_report := _run_new_steering_test()
    var new_drivetrain_report := _run_new_drivetrain_test()

    for item in [
        ["RX-7 vehicle integration", vehicle_report],
        ["RX-7 short steering taps", tap_scenario_report],
        ["RX-7 grip and drift scenarios", drift_scenario_report],
        ["RX-7 large-angle countersteer tap", large_angle_tap_report],
        ["Arcade body motion", motion_report],
        ["Arcade power system", power_report],
        ["Direction control", steering_report],
        ["Arcade braking", brake_report],
        ["Runtime tuning reset", reset_report],
        ["Airborne ground-force isolation", airborne_force_report],
        ["Rear differential response", differential_report],
        ["Effective yaw inertia", yaw_inertia_report],
        ["New tire model", tire_model_report],
        ["New differential model", new_differential_report],
        ["New braking model", new_braking_report],
        ["New steering model", new_steering_report],
        ["New drivetrain model", new_drivetrain_report],
    ]:
        if not bool(item[1].get("valid", false)):
            failures.append(String(item[0]) + " failed: " + str(item[1].get("errors", [])))

    _test_root.queue_free()
    await process_frame
    var report := {
        "rx7_vehicle": vehicle_report,
        "rx7_short_taps": tap_scenario_report,
        "rx7_drift_scenarios": drift_scenario_report,
        "rx7_large_angle_tap": large_angle_tap_report,
        "arcade_motion": motion_report,
        "power_system": power_report,
        "direction_control": steering_report,
        "braking": brake_report,
        "runtime_reset": reset_report,
        "airborne_force": airborne_force_report,
        "rear_differential": differential_report,
        "yaw_inertia": yaw_inertia_report,
        "new_tires": tire_model_report,
        "new_differential": new_differential_report,
        "new_braking": new_braking_report,
        "new_steering": new_steering_report,
        "new_drivetrain": new_drivetrain_report,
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

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    vehicle.physics_body.linear_velocity = Vector3(0.0, 8.0, 0.0)
    for _frame in range(20):
        await physics_frame
    var airborne_report := vehicle.get_telemetry()
    var airborne_contact_factor := float(airborne_report.get("contact_factor", 1.0))
    if airborne_contact_factor > 0.25:
        errors.append("Arcade motion did not release ground-dependent forces while airborne.")
    if absf(float(airborne_report.get("drive_acceleration_mps2", 0.0))) > 0.01:
        errors.append("Drive force was still applied while all wheels were airborne.")
    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(20):
        await physics_frame
    var airborne_brake_report := vehicle.get_telemetry()
    if absf(float(airborne_brake_report.get("brake_deceleration_mps2", 0.0))) > 0.01:
        errors.append("Brake force was still applied while all wheels were airborne.")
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
        "airborne_drive_acceleration_mps2": float(airborne_report.get("drive_acceleration_mps2", 0.0)),
        "airborne_brake_deceleration_mps2": float(airborne_brake_report.get("brake_deceleration_mps2", 0.0)),
        "landed_contacts": landed_contacts,
        "landing_height_m": vehicle.physics_body.global_position.y,
        "landing_vertical_speed_mps": vehicle.physics_body.linear_velocity.y,
    }
    tuner.queue_free()
    vehicle.queue_free()
    await process_frame
    return report



func _run_rx7_short_tap_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for short-tap test."]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)
    for _frame in range(300):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var straight_speed_kmh := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    var maximum_tap_slip_deg := 0.0
    for _pulse in range(3):
        vehicle.set_controls(1.0, 0.0, 1.0, 0.0)
        for _frame in range(2):
            await physics_frame
            maximum_tap_slip_deg = maxf(maximum_tap_slip_deg, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
        vehicle.set_controls(1.0, 0.0, -1.0, 0.0)
        for _frame in range(2):
            await physics_frame
            maximum_tap_slip_deg = maxf(maximum_tap_slip_deg, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
        vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
        for _frame in range(12):
            await physics_frame
            maximum_tap_slip_deg = maxf(maximum_tap_slip_deg, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
    if straight_speed_kmh < 25.0:
        errors.append("RX-7 did not reach a sufficient speed before short steering taps.")
    if maximum_tap_slip_deg > 5.0:
        errors.append("Short steering taps caused excessive body slip on the straight.")
    var report := {"valid": errors.is_empty(), "errors": errors, "straight_speed_kmh": straight_speed_kmh, "maximum_tap_slip_deg": maximum_tap_slip_deg}
    vehicle.queue_free()
    await process_frame
    return report

func _run_rx7_drift_scenario_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for drift scenario test."]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)
    for _frame in range(300):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var straight_speed_kmh := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    vehicle.set_controls(1.0, 0.0, 0.25, 0.0)
    var maximum_grip_slip_deg := 0.0
    for _frame in range(120):
        await physics_frame
        maximum_grip_slip_deg = maxf(maximum_grip_slip_deg, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
    vehicle.set_controls(1.0, 0.0, 0.25, 1.0)
    for _frame in range(9):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.25, 0.0)
    var maximum_drift_slip_deg := 0.0
    for _frame in range(90):
        await physics_frame
        maximum_drift_slip_deg = maxf(maximum_drift_slip_deg, absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))))
    var drift_slip_signed_deg := float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))
    var drift_slip_deg := absf(drift_slip_signed_deg)
    var countersteer_input := signf(drift_slip_signed_deg)
    if is_zero_approx(countersteer_input):
        countersteer_input = -1.0
    vehicle.set_controls(1.0, 0.0, countersteer_input, 0.0)
    for _frame in range(2):
        await physics_frame
    var countersteer_tap_slip_deg := absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0)))
    vehicle.set_controls(0.0, 0.0, countersteer_input * 0.25, 0.0)
    for _frame in range(120):
        await physics_frame
    var exit_slip_deg := absf(float(vehicle.get_telemetry().get("slip_angle_deg", 0.0)))
    if not is_finite(straight_speed_kmh) or not is_finite(maximum_grip_slip_deg) or not is_finite(maximum_drift_slip_deg) or not is_finite(countersteer_tap_slip_deg) or not is_finite(exit_slip_deg):
        errors.append("A grip/drift scenario produced a non-finite result.")
    if straight_speed_kmh < 25.0:
        errors.append("RX-7 did not reach a sufficient speed before the handling scenarios.")
    if maximum_grip_slip_deg > 8.0:
        errors.append("The full-throttle grip corner produced excessive body slip.")
    if maximum_drift_slip_deg < maximum_grip_slip_deg + 3.0:
        errors.append("Handbrake did not create a clear transition from grip to drift.")
    if exit_slip_deg >= drift_slip_deg:
        errors.append("Throttle release and countersteer did not reduce the drift angle.")
    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "straight_speed_kmh": straight_speed_kmh,
        "maximum_grip_slip_deg": maximum_grip_slip_deg,
        "maximum_drift_slip_deg": maximum_drift_slip_deg,
        "drift_slip_after_release_deg": drift_slip_deg,
        "countersteer_tap_slip_deg": countersteer_tap_slip_deg,
        "exit_slip_after_throttle_release_deg": exit_slip_deg,
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_rx7_large_angle_tap_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for large-angle countersteer test."]}
    _test_root.add_child(vehicle)
    vehicle.physics_body.global_position = Vector3(0.0, 2.0, 0.0)
    for _frame in range(300):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.25, 0.0)
    for _frame in range(120):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.25, 1.0)
    for _frame in range(15):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.25, 0.0)
    for _frame in range(90):
        await physics_frame
    var before_signed_deg := float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))
    var before_angle_deg := absf(before_signed_deg)
    var countersteer_input := signf(before_signed_deg)
    if is_zero_approx(countersteer_input):
        countersteer_input = 1.0
    vehicle.set_controls(1.0, 0.0, countersteer_input, 0.0)
    for _frame in range(2):
        await physics_frame
    var after_signed_deg := float(vehicle.get_telemetry().get("slip_angle_deg", 0.0))
    var after_angle_deg := absf(after_signed_deg)
    if before_angle_deg < 12.0:
        errors.append("The large-angle drift scenario did not reach a meaningful drift angle.")
    if signf(before_signed_deg) != signf(after_signed_deg):
        errors.append("A short countersteer tap reversed the drift direction at a large angle.")
    if absf(after_angle_deg - before_angle_deg) > 8.0:
        errors.append("A short countersteer tap changed the large drift angle too abruptly.")
    var report := {
        "valid": errors.is_empty(),
        "errors": errors,
        "drift_angle_before_tap_deg": before_angle_deg,
        "drift_angle_after_tap_deg": after_angle_deg,
    }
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


func _run_airborne_force_test() -> Dictionary:
    var errors: Array[String] = []
    var dynamics := BodyDynamics.new()
    var no_contact_scale := dynamics.calculate_ground_force_scale(0.0, 1.0)
    var partial_contact_scale := dynamics.calculate_ground_force_scale(0.5, 0.6)
    if not is_zero_approx(no_contact_scale):
        errors.append("Ground force scale must be zero without wheel contact.")
    if not is_equal_approx(partial_contact_scale, 0.3):
        errors.append("Ground force scale did not combine contact and surface grip.")
    return {"valid": errors.is_empty(), "errors": errors, "no_contact_scale": no_contact_scale, "partial_contact_scale": partial_contact_scale}

func _run_differential_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    config.rear_differential_locking_strength = 0.8
    var wheels: Array[Dictionary] = [
        {"is_driven": true, "is_front": false, "anchor_local": Vector3(-0.7, 0.0, 1.0), "omega": 24.0},
        {"is_driven": true, "is_front": false, "anchor_local": Vector3(0.7, 0.0, 1.0), "omega": 12.0},
    ]
    var dynamics := BodyDynamics.new()
    var locked_torque := dynamics.calculate_differential_yaw_torque(config, wheels, 1800.0)
    config.rear_differential_locking_strength = 0.0
    var open_torque := dynamics.calculate_differential_yaw_torque(config, wheels, 1800.0)
    if locked_torque <= 0.0:
        errors.append("Rear differential did not transfer drive torque toward the slower right wheel.")
    if not is_zero_approx(open_torque):
        errors.append("Open differential produced a locking yaw moment.")
    return {"valid": errors.is_empty(), "errors": errors, "locked_differential_yaw_torque_nm": locked_torque, "open_differential_yaw_torque_nm": open_torque}

func _run_yaw_inertia_test() -> Dictionary:
    var errors: Array[String] = []
    var dynamics := BodyDynamics.new()
    var inverse_tensor := Basis.from_scale(Vector3(1.0 / 1000.0, 1.0 / 2000.0, 1.0 / 3000.0))
    var yaw_inertia := dynamics.calculate_effective_yaw_inertia(inverse_tensor, Vector3.UP)
    if not is_equal_approx(yaw_inertia, 2000.0):
        errors.append("Effective yaw inertia did not use the body's inverse inertia tensor.")
    return {"valid": errors.is_empty(), "errors": errors, "effective_yaw_inertia_kg_m2": yaw_inertia}


func _run_new_tire_model_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var tires := TireModel.new()
    var wheel := {
        "contact": true,
        "normal_load": 3200.0,
        "omega": 72.0,
        "longitudinal_speed": 20.0,
        "lateral_speed": 7.0,
        "is_front": false,
        "surface_friction": 1.0,
    }
    var normal := tires.calculate_forces(config, wheel, 0.0)
    var handbrake := tires.calculate_forces(config, wheel, 1.0)
    var no_contact := wheel.duplicate()
    no_contact["contact"] = false
    var airborne := tires.calculate_forces(config, no_contact, 0.0)
    if float(normal.get("grip_usage", 0.0)) > 1.001:
        errors.append("Combined tire forces exceeded the available grip ellipse.")
    if absf(float(handbrake.get("lateral_n", 0.0))) >= absf(float(normal.get("lateral_n", 0.0))):
        errors.append("Handbrake did not reduce rear tire lateral capacity.")
    if not is_zero_approx(float(airborne.get("longitudinal_n", 0.0))) or not is_zero_approx(float(airborne.get("lateral_n", 0.0))):
        errors.append("An airborne tire produced road forces.")
    return {
        "valid": errors.is_empty(),
        "errors": errors,
        "normal_grip_usage": float(normal.get("grip_usage", 0.0)),
        "handbrake_lateral_force_n": float(handbrake.get("lateral_n", 0.0)),
        "normal_lateral_force_n": float(normal.get("lateral_n", 0.0)),
    }

func _run_new_differential_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    config.rear_differential_locking_strength = 0.8
    var wheels: Array[Dictionary] = [
        {"is_driven": true, "is_front": false, "anchor_local": Vector3(-0.7, 0.0, 1.0), "omega": 20.0},
        {"is_driven": true, "is_front": false, "anchor_local": Vector3(0.7, 0.0, 1.0), "omega": 32.0},
    ]
    var split: Dictionary = DifferentialModel.new().distribute_rear_torque(config, wheels, 1800.0)
    var left := float(split.get("left_torque_nm", 0.0))
    var right := float(split.get("right_torque_nm", 0.0))
    if not is_equal_approx(left + right, 1800.0):
        errors.append("Differential did not conserve total axle torque.")
    if left <= right:
        errors.append("Limited-slip differential did not bias torque toward the slower wheel.")
    return {"valid": errors.is_empty(), "errors": errors, "left_torque_nm": left, "right_torque_nm": right}

func _run_new_braking_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var brakes := BrakingModel.new()
    var front := {"is_front": true}
    var rear := {"is_front": false}
    var front_service := brakes.calculate_wheel_brake_torque(config, front, 1.0, 0.0)
    var rear_service := brakes.calculate_wheel_brake_torque(config, rear, 1.0, 0.0)
    var front_handbrake := brakes.calculate_wheel_brake_torque(config, front, 0.0, 1.0)
    var rear_handbrake := brakes.calculate_wheel_brake_torque(config, rear, 0.0, 1.0)
    if front_service <= rear_service:
        errors.append("Service brake bias did not favour the front axle.")
    if not is_zero_approx(front_handbrake) or rear_handbrake <= 0.0:
        errors.append("Handbrake must act only on the rear axle.")
    var drivetrain := DrivetrainModel.new()
    drivetrain.initialize(config)
    var full_throttle_axle_torque := drivetrain.calculate_axle_torque(config, 1.0 / 60.0, 0.0, 0.0, 1.0, false)
    if rear_handbrake <= full_throttle_axle_torque * 0.5:
        errors.append("Handbrake torque is not sufficient to oppose full-throttle torque at each rear wheel.")
    return {"valid": errors.is_empty(), "errors": errors, "front_service_nm": front_service, "rear_service_nm": rear_service, "rear_handbrake_nm": rear_handbrake, "full_throttle_axle_torque_nm": full_throttle_axle_torque}

func _run_new_steering_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var steering := SteeringModel.new()
    var first_angle := steering.update(1.0, 0.0, config, 1.0 / 60.0)
    if absf(first_angle) >= config.max_steer_angle_rad:
        errors.append("Steering input did not ramp smoothly toward its target.")
    var angle := first_angle
    for _frame in range(120):
        angle = steering.update(1.0, 0.0, config, 1.0 / 60.0)
    if absf(angle) > config.max_steer_angle_rad + 0.001:
        errors.append("Steering angle exceeded the configured limit.")
    return {"valid": errors.is_empty(), "errors": errors, "steering_angle_rad": angle}

func _run_new_drivetrain_test() -> Dictionary:
    var errors: Array[String] = []
    var config := VehicleConfig.new()
    var drivetrain := DrivetrainModel.new()
    drivetrain.initialize(config)
    var torque := drivetrain.calculate_axle_torque(config, 1.0 / 60.0, 15.0, 12.0, 0.8, false)
    if torque <= 0.0:
        errors.append("New drivetrain did not produce positive axle torque.")
    return {"valid": errors.is_empty(), "errors": errors, "axle_torque_nm": torque, "engine_rpm": drivetrain.engine_rpm}

func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)

func _run_runtime_reset_test() -> Dictionary:
    var errors: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        return {"valid": false, "errors": ["Could not create RX-7 for runtime reset test."]}
    var defaults := vehicle.get_default_runtime_tuning()
    vehicle.apply_runtime_tuning({"tire_static_friction": 1.45, "tire_peak_slip_angle_rad": 0.16})
    var changed := vehicle.get_runtime_tuning()
    if is_equal_approx(float(changed["tire_static_friction"]), float(defaults["tire_static_friction"])):
        errors.append("Runtime tuning did not apply the new tire friction parameter.")
    vehicle.reset_runtime_tuning()
    var reset := vehicle.get_runtime_tuning()
    if not is_equal_approx(float(reset["tire_static_friction"]), float(defaults["tire_static_friction"])):
        errors.append("Runtime reset did not restore the default tire friction.")
    if not is_equal_approx(float(reset["tire_peak_slip_angle_rad"]), float(defaults["tire_peak_slip_angle_rad"])):
        errors.append("Runtime reset did not restore the default tire slip angle.")
    vehicle.free()
    return {"valid": errors.is_empty(), "errors": errors, "tire_friction_after_reset": float(reset["tire_static_friction"]), "default_tire_friction": float(defaults["tire_static_friction"])}
