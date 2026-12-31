class_name ArcadeVehiclePhysics
extends RefCounted

const RoadContact = preload("res://game/scripts/vehicle/arcade_road_contact.gd")
const PowerSystem = preload("res://game/scripts/vehicle/arcade_power_system.gd")
const BodyDynamics = preload("res://game/scripts/vehicle/arcade_body_dynamics.gd")
const SpeedEffects = preload("res://game/scripts/vehicle/arcade_speed_effects.gd")

var road_contact = RoadContact.new()
var power_system = PowerSystem.new()
var body_dynamics = BodyDynamics.new()

func initialize(config: VehicleConfig, body: RigidBody3D, wheel_states: Array[Dictionary]) -> void:
    road_contact.reset()
    for _wheel in wheel_states:
        road_contact.add_wheel_query(body, config)
    power_system.initialize(config)

func step(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, controls: Dictionary, wheel_states: Array[Dictionary], steering_angle_rad: float) -> Dictionary:
    var dt := state.step
    var body_state := body_dynamics.read_state(state)
    var speed_mps := float(body_state["speed_mps"])
    var throttle_command := float(controls.get("throttle", 0.0))
    var brake_command := float(controls.get("brake", 0.0))
    var handbrake_input := float(controls.get("handbrake", 0.0))
    var steering_input := float(controls.get("steering", 0.0))

    road_contact.update(state, body, config, wheel_states, steering_angle_rad)

    var driven_omega_sum := 0.0
    var driven_count := 0
    var grounded_wheels := 0
    var loaded_surface_sum := 0.0
    var total_contact_load := 0.0
    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        var omega := float(wheel.get("omega", 0.0))
        if bool(wheel.get("is_driven", false)):
            if absf(omega) < 0.5 and bool(wheel.get("contact", false)):
                omega = speed_mps / maxf(config.wheel_radius, 0.05)
                wheel["omega"] = omega
            driven_omega_sum += omega
            driven_count += 1
        if bool(wheel.get("contact", false)):
            grounded_wheels += 1
            var collider := wheel.get("collider") as Node
            var surface_friction := 1.0
            if collider != null and collider.has_meta("surface_friction"):
                surface_friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)
            wheel["surface_friction"] = surface_friction
            var load := maxf(float(wheel.get("normal_load", 0.0)), 0.0)
            loaded_surface_sum += surface_friction * load
            total_contact_load += load
        else:
            wheel["surface_friction"] = 1.0
        wheel_states[index] = wheel

    var average_driven_omega := driven_omega_sum / maxf(float(driven_count), 1.0)
    var average_surface_friction := loaded_surface_sum / maxf(total_contact_load, 0.001) if total_contact_load > 0.001 else 1.0
    var surface_grip_factor := clampf(average_surface_friction * PhysicsRuntimeConfig.surface_grip_multiplier, 0.05, 2.0)

    var reversing := power_system.update_reverse_state(throttle_command, brake_command, speed_mps)
    var throttle_input := brake_command if reversing else throttle_command
    var service_brake_input := 0.0 if reversing else brake_command
    var total_drive_torque := power_system.update(config, dt, average_driven_omega, speed_mps, throttle_input, reversing)

    var contact_factor := float(grounded_wheels) / maxf(float(wheel_states.size()), 1.0)
    var differential_yaw_torque := body_dynamics.calculate_differential_yaw_torque(config, wheel_states, total_drive_torque)
    var motion_report := body_dynamics.apply_arcade_motion(
        state,
        config,
        body_state,
        steering_angle_rad,
        total_drive_torque,
        service_brake_input,
        handbrake_input,
        throttle_input,
        contact_factor,
        surface_grip_factor,
        differential_yaw_torque
    )

    var contact_count := 0
    var wheel_loads: Array[float] = []
    var wheel_slip_angles: Array[float] = []
    var wheel_long_slips: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lateral_forces: Array[float] = []
    var wheel_grip_usages: Array[float] = []
    var wheel_contact_details: Array[Dictionary] = []
    var driven_slip_sum := 0.0
    var driven_slip_count := 0
    var total_loaded_force := 0.0
    var longitudinal_force_total := (
        float(motion_report.get("drive_acceleration_mps2", 0.0))
        - signf(speed_mps) * float(motion_report.get("brake_deceleration_mps2", 0.0))
    ) * config.mass_kg
    var lateral_force_total := float(motion_report.get("lateral_acceleration_mps2", 0.0)) * config.mass_kg

    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        var is_driven := bool(wheel.get("is_driven", false))
        var is_front := bool(wheel.get("is_front", false))
        var wheel_speed := float(wheel.get("longitudinal_speed", speed_mps))
        var target_omega := wheel_speed / maxf(config.wheel_radius, 0.05)
        if is_driven:
            target_omega += signf(throttle_input) * throttle_input * 18.0
        if not is_front:
            target_omega *= 1.0 - handbrake_input * 0.78
        var next_omega := lerpf(float(wheel.get("omega", target_omega)), target_omega, clampf(dt * config.arcade_wheel_spin_response, 0.0, 1.0))
        var slip_ratio := (next_omega * config.wheel_radius - wheel_speed) / maxf(absf(wheel_speed), 2.0)
        var slip_angle := atan2(
            float(wheel.get("lateral_speed", 0.0)),
            maxf(absf(wheel_speed), 2.0)
        )
        var surface_friction := float(wheel.get("surface_friction", 1.0))
        var normal_load := maxf(float(wheel.get("normal_load", 0.0)), 0.0)
        var load_share := normal_load / total_contact_load if total_contact_load > 0.001 and bool(wheel.get("contact", false)) else 0.0
        var longitudinal_force := longitudinal_force_total * load_share
        var lateral_force := lateral_force_total * load_share
        var axle_grip := config.front_grip if is_front else config.rear_grip
        if not is_front:
            axle_grip = lerpf(axle_grip, axle_grip * config.handbrake_grip_multiplier, handbrake_input)
        var grip_capacity := maxf(normal_load * axle_grip * surface_friction * PhysicsRuntimeConfig.surface_grip_multiplier, 0.0)
        var grip_usage := 0.0
        if grip_capacity > 1.0:
            grip_usage = sqrt(pow(longitudinal_force / grip_capacity, 2.0) + pow(lateral_force / grip_capacity, 2.0))
        if bool(wheel.get("contact", false)):
            contact_count += 1
        wheel["omega"] = next_omega
        wheel["slip_angle"] = slip_angle
        wheel["long_slip"] = slip_ratio
        wheel["longitudinal_force"] = longitudinal_force
        wheel["lateral_force"] = lateral_force
        wheel["grip_usage"] = grip_usage
        wheel_states[index] = wheel

        wheel_loads.append(normal_load)
        wheel_slip_angles.append(absf(slip_angle))
        wheel_long_slips.append(absf(slip_ratio))
        wheel_long_forces.append(longitudinal_force)
        wheel_lateral_forces.append(lateral_force)
        wheel_grip_usages.append(grip_usage)
        total_loaded_force += normal_load
        if is_driven and bool(wheel.get("contact", false)):
            driven_slip_sum += absf(slip_ratio)
            driven_slip_count += 1

        var collider := wheel.get("collider") as Node
        wheel_contact_details.append({
            "name": String(wheel.get("name", "wheel_%d" % index)),
            "is_front": is_front,
            "contact": bool(wheel.get("contact", false)),
            "road_height_m": float(wheel.get("road_height_m", 0.0)),
            "compression_m": float(wheel.get("compression", 0.0)),
            "raw_compression_m": float(wheel.get("raw_compression", 0.0)),
            "suspension_compression_velocity_mps": float(wheel.get("suspension_compression_velocity", 0.0)),
            "suspension_force_n": float(wheel.get("suspension_force", 0.0)),
            "normal_load_n": normal_load,
            "longitudinal_force_n": longitudinal_force,
            "lateral_force_n": lateral_force,
            "grip_usage": grip_usage,
            "slip_angle_deg": rad_to_deg(slip_angle),
            "long_slip_ratio": slip_ratio,
            "omega_rad_s": next_omega,
            "contact_point": wheel.get("contact_point", Vector3.ZERO),
            "contact_normal": wheel.get("contact_normal", Vector3.UP),
            "surface_friction": surface_friction,
            "collider_name": collider.name if collider != null else "",
        })

    SpeedEffects.apply(state, config, body_state["up"])
    var body_basis: Basis = body_state["basis"]
    var local_angular_velocity: Vector3 = body_basis.inverse() * state.angular_velocity
    var roll_angle := atan2(body_state["right"].dot(Vector3.UP), body_state["up"].dot(Vector3.UP))
    var average_driven_slip := driven_slip_sum / maxf(float(driven_slip_count), 1.0)

    return {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "engine_rpm": power_system.engine_rpm,
        "gear": "R" if reversing else str(power_system.current_gear),
        "throttle": throttle_input,
        "brake": service_brake_input,
        "handbrake": handbrake_input,
        "steering": steering_input,
        "slip_angle_deg": rad_to_deg(float(body_state["slip_angle_rad"])),
        "yaw_rate": float(body_state["yaw_rate_rad_s"]),
        "yaw_rate_rad_s": state.angular_velocity.dot(body_state["up"]),
        "roll_rate_rad_s": local_angular_velocity.x,
        "pitch_rate_rad_s": local_angular_velocity.z,
        "roll_angle_deg": rad_to_deg(roll_angle),
        "wheel_contacts": contact_count,
        "wheel_contact_details": wheel_contact_details,
        "is_reversing": reversing,
        "reverse_latched": reversing,
        "wheel_loads": wheel_loads,
        "wheel_slip_angles_deg": wheel_slip_angles.map(func(value): return rad_to_deg(value)),
        "wheel_long_slip_ratios": wheel_long_slips,
        "wheel_longitudinal_forces_n": wheel_long_forces,
        "wheel_lateral_forces_n": wheel_lateral_forces,
        "wheel_grip_usages": wheel_grip_usages,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": body_state["forward"],
        "forward_speed_mps": speed_mps,
        "linear_speed_mps": float(body_state["linear_speed_mps"]),
        "drive_torque_nm": total_drive_torque,
        "drive_acceleration_mps2": float(motion_report.get("drive_acceleration_mps2", 0.0)),
        "brake_deceleration_mps2": float(motion_report.get("brake_deceleration_mps2", 0.0)),
        "lateral_resistance": float(motion_report.get("lateral_resistance", 0.0)),
        "target_yaw_rate_rad_s": float(motion_report.get("target_yaw_rate_rad_s", 0.0)),
        "yaw_inertia_kg_m2": float(motion_report.get("yaw_inertia_kg_m2", 0.0)),
        "differential_yaw_torque_nm": float(motion_report.get("differential_yaw_torque_nm", 0.0)),
        "contact_factor": contact_factor,
        "surface_grip_factor": surface_grip_factor,
        "average_driven_wheel_omega": average_driven_omega,
        "average_driven_slip_ratio": average_driven_slip,
        "average_surface_friction": average_surface_friction,
        "traction_control_scale": 1.0,
    }
