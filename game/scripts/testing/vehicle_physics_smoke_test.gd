extends SceneTree

const VehicleFactoryScript = preload("res://game/scripts/vehicle/vehicle_factory.gd")

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "VehiclePhysicsTestRoot"
    root.add_child(_test_root)
    _test_root.add_child(_create_test_ground())

    var failures: Array[String] = []
    var vehicle := VehicleFactoryScript.create_vehicle(&"rx7_fd3s", false)
    if vehicle == null:
        push_error("VehicleFactory could not create RX-7.")
        quit(1)
        return

    vehicle.position = Vector3(0.0, 2.0, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(480):
        await physics_frame

    var settled := vehicle.get_telemetry()
    var static_linear_velocity: Vector3 = settled.get("linear_velocity", Vector3.ZERO)
    var static_angular_velocity: Vector3 = settled.get("angular_velocity", Vector3.ZERO)
    if static_linear_velocity.length() > 0.05:
        failures.append("Vehicle did not settle to rest; linear speed %.3f m/s." % static_linear_velocity.length())
    if static_angular_velocity.length() > 0.06:
        failures.append("Suspension/body continued oscillating after settling; angular speed %.3f rad/s." % static_angular_velocity.length())
    var contacts := int(settled.get("wheel_contacts", 0))
    var wheel_loads: Array = settled.get("wheel_loads", [])
    var total_load := float(settled.get("total_normal_load_n", 0.0))
    var actual_clearance := vehicle.global_position.y - vehicle.config.collision_size.y * 0.5
    var front_load := float(wheel_loads[0]) + float(wheel_loads[1]) if wheel_loads.size() == 4 else 0.0
    var front_load_fraction := front_load / maxf(total_load, 1.0)
    if contacts != 4:
        failures.append("Expected four independent wheel contacts, got %d." % contacts)
    if wheel_loads.size() != 4:
        failures.append("Expected four wheel load samples, got %d." % wheel_loads.size())
    if total_load < vehicle.config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * 0.90 or total_load > vehicle.config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * 1.10:
        failures.append("Static suspension load does not balance vehicle weight: %.1f N." % total_load)
    if absf(front_load_fraction - vehicle.config.front_mass_fraction) > 0.04:
        failures.append("Static axle load distribution does not match the chassis configuration.")
    if int(settled.get("wheel_visuals_found", 0)) != 4:
        failures.append("Expected all four RX-7 wheel pivots to be available for suspension animation.")
    if absf(actual_clearance - vehicle.config.ground_clearance_m) > 0.08:
        failures.append("Static ground clearance differs from the vehicle configuration.")
    var contact_details: Array = settled.get("wheel_contact_details", [])
    for detail in contact_details:
        if detail is Dictionary and bool(detail.get("contact", false)):
            if absf(float(detail.get("surface_grip", 1.0)) - 0.65) > 0.05:
                failures.append("Wheel did not read the test surface friction.")
                break

    var straight_start_position := vehicle.global_position
    var straight_start_basis := vehicle.global_transform.basis.orthonormalized()
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(420):
        await physics_frame
    var accelerated := vehicle.get_telemetry()
    var acceleration_speed := float(accelerated.get("speed_kmh", 0.0))
    var straight_displacement := vehicle.global_position - straight_start_position
    var straight_lateral_displacement := straight_displacement.dot(straight_start_basis.x)
    var accelerated_velocity: Vector3 = accelerated.get("linear_velocity", Vector3.ZERO)
    var straight_lateral_speed := accelerated_velocity.dot(straight_start_basis.x)
    var straight_yaw_rate := absf(float(accelerated.get("yaw_rate_rad_s", 0.0)))
    if absf(straight_lateral_displacement) > 1.0:
        failures.append("Uncommanded lateral drift during straight acceleration: %.2f m." % straight_lateral_displacement)
    if absf(straight_lateral_speed) > 0.50:
        failures.append("Uncommanded lateral velocity during straight acceleration: %.2f m/s." % straight_lateral_speed)
    if straight_yaw_rate > 0.12:
        failures.append("Vehicle yawed without steering during straight acceleration: %.3f rad/s." % straight_yaw_rate)
    if acceleration_speed < 10.0:
        failures.append("Vehicle did not accelerate; speed %.1f km/h." % acceleration_speed)
    if float(accelerated.get("engine_power_kw", 0.0)) <= 0.0:
        failures.append("Engine power telemetry was not generated.")
    if int(accelerated.get("gear_index", 1)) < 2:
        failures.append("Automatic transmission did not upshift during acceleration.")

    vehicle.set_controls(1.0, 0.0, 1.0, 0.0)
    for _frame in range(120):
        await physics_frame
    var turn_up_alignment := vehicle.global_transform.basis.y.normalized().dot(Vector3.UP)
    if turn_up_alignment < 0.5:
        failures.append("Vehicle lost upright stability during a hard steering input; up alignment %.3f." % turn_up_alignment)
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    for _frame in range(30):
        await physics_frame

    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(120):
        await physics_frame
    var braking_speed := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    if braking_speed >= acceleration_speed:
        failures.append("Service brakes did not reduce speed.")

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var pre_handbrake_speed := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
    vehicle.set_controls(0.0, 0.0, 0.0, 1.0)
    for _frame in range(120):
        await physics_frame
    var handbrake_report := vehicle.get_telemetry()
    var handbrake_speed := float(handbrake_report.get("speed_kmh", 0.0))
    var handbrake_wheels: Array = handbrake_report.get("wheel_contact_details", [])
    if handbrake_speed >= pre_handbrake_speed:
        failures.append("Handbrake did not reduce speed.")
    if handbrake_wheels.size() == 4:
        if not bool(handbrake_wheels[2].get("locked", false)) or not bool(handbrake_wheels[3].get("locked", false)):
            failures.append("Handbrake did not lock the rear wheels.")

    vehicle.set_controls(0.0, 0.0, 0.0, 0.0, 1.0)
    for _frame in range(240):
        await physics_frame
    var reverse_report := vehicle.get_telemetry()
    var reverse_speed := float(reverse_report.get("speed_mps", 0.0))
    if reverse_speed > -1.0:
        failures.append("Reverse input did not move the vehicle backwards; signed speed %.2f m/s." % reverse_speed)

    vehicle.freeze = true
    var airborne_transform := vehicle.global_transform
    airborne_transform.origin = Vector3(0.0, 40.0, 0.0)
    vehicle.global_transform = airborne_transform
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.sleeping = false
    vehicle.freeze = false
    for _frame in range(30):
        await physics_frame
    var airborne := vehicle.get_telemetry()
    var airborne_contacts := int(airborne.get("wheel_contacts", -1))
    var default_fall_speed := vehicle.linear_velocity.y
    if default_fall_speed > -1.8 or default_fall_speed < -3.1:
        failures.append("Default gravity produced an unexpected free-fall speed: %.3f m/s." % default_fall_speed)
    var airborne_loads: Array = airborne.get("wheel_loads", [])
    if airborne_contacts != 0:
        failures.append("Airborne vehicle retained wheel contact.")
    for load in airborne_loads:
        if absf(float(load)) > 0.01:
            failures.append("Airborne wheel retained normal load.")
            break

    vehicle.freeze = true
    airborne_transform = vehicle.global_transform
    airborne_transform.origin = Vector3(0.0, 80.0, 0.0)
    vehicle.global_transform = airborne_transform
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    PhysicsRuntimeConfig.set_world_parameter("gravity_mps2", 4.9)
    vehicle.sleeping = false
    vehicle.freeze = false
    for _frame in range(30):
        await physics_frame
    var half_gravity_fall_speed := vehicle.linear_velocity.y
    if half_gravity_fall_speed > -0.75 or half_gravity_fall_speed < -1.70:
        failures.append("Runtime gravity setting did not produce the expected free-fall speed: %.3f m/s." % half_gravity_fall_speed)
    PhysicsRuntimeConfig.reset_defaults()

    if not _is_finite_vector(vehicle.global_position) or not _is_finite_vector(vehicle.linear_velocity):
        failures.append("Vehicle transform or velocity became non-finite.")

    var report := {
        "valid": failures.is_empty(),
        "errors": failures,
        "static_contacts": contacts,
        "static_wheel_loads_n": wheel_loads,
        "static_total_load_n": total_load,
        "static_ground_clearance_m": actual_clearance,
        "static_linear_velocity_mps": static_linear_velocity,
        "static_angular_velocity_rad_s": static_angular_velocity,
        "straight_lateral_displacement_m": straight_lateral_displacement,
        "straight_lateral_speed_mps": straight_lateral_speed,
        "straight_yaw_rate_rad_s": straight_yaw_rate,
        "hard_turn_up_alignment": turn_up_alignment,
        "acceleration_speed_kmh": acceleration_speed,
        "acceleration_telemetry": accelerated,
        "handbrake_speed_kmh": handbrake_speed,
        "handbrake_wheel_states": handbrake_wheels,
        "braking_speed_kmh": braking_speed,
        "reverse_speed_mps": reverse_speed,
        "airborne_contacts": airborne_contacts,
        "airborne_loads_n": airborne_loads,
        "default_gravity_fall_speed_mps": default_fall_speed,
        "half_gravity_fall_speed_mps": half_gravity_fall_speed,
        "surface_friction": 0.65,
        "final_position": vehicle.global_position,
        "final_velocity": vehicle.linear_velocity,
    }
    print("VEHICLE_PHYSICS_SMOKE_TEST=" + JSON.stringify(report))

    vehicle.queue_free()
    _test_root.queue_free()
    await process_frame

    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _create_test_ground() -> StaticBody3D:
    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var material := PhysicsMaterial.new()
    material.friction = 0.65
    ground.physics_material_override = material
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(2000.0, 1.0, 2000.0)
    shape.shape = box
    shape.position.y = -0.5
    ground.add_child(shape)
    return ground


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
