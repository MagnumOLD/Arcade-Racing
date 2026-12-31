class_name ArcadeBodyDynamics
extends RefCounted

func read_state(state: PhysicsDirectBodyState3D) -> Dictionary:
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var right := basis.x.normalized()
    var forward_speed := state.linear_velocity.dot(forward)
    var lateral_speed := state.linear_velocity.dot(right)
    return {
        "basis": basis,
        "up": up,
        "forward": forward,
        "right": right,
        "speed_mps": forward_speed,
        "linear_speed_mps": state.linear_velocity.length(),
        "lateral_speed_mps": lateral_speed,
        "slip_angle_rad": atan2(lateral_speed, maxf(absf(forward_speed), 0.5)),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
    }

func calculate_targets(config: VehicleConfig, body_state: Dictionary, steering_angle_rad: float, throttle_input: float, handbrake_input: float) -> Dictionary:
    var speed := absf(float(body_state.get("speed_mps", 0.0)))
    var slip_angle := absf(float(body_state.get("slip_angle_rad", 0.0)))
    var drift_progress := smoothstep(
        deg_to_rad(config.arcade_drift_onset_deg),
        deg_to_rad(maxf(config.arcade_drift_onset_deg + 1.0, config.arcade_drift_full_angle_deg)),
        slip_angle
    )
    var lateral_resistance := config.arcade_lateral_resistance
    if throttle_input > 0.12:
        lateral_resistance = lerpf(lateral_resistance, config.arcade_drift_resistance, drift_progress * clampf(throttle_input * config.arcade_drift_throttle_bias, 0.0, 1.0))
    lateral_resistance *= lerpf(1.0, 0.35, handbrake_input)

    var speed_factor := clampf(speed / 8.0, 0.0, 1.0)
    var target_yaw_rate := steering_angle_rad * speed / maxf(config.wheelbase_m, 1.0)
    target_yaw_rate *= 1.0 + throttle_input * 0.12 + handbrake_input * config.arcade_handbrake_yaw_gain
    target_yaw_rate *= speed_factor
    target_yaw_rate = clampf(target_yaw_rate, -config.arcade_yaw_rate_limit, config.arcade_yaw_rate_limit)
    return {
        "lateral_resistance": lateral_resistance,
        "target_yaw_rate_rad_s": target_yaw_rate,
        "drift_progress": drift_progress,
    }

func calculate_brake_deceleration(config: VehicleConfig, brake_input: float, handbrake_input: float) -> float:
    var service := config.service_brake_force_n / maxf(config.mass_kg, 1.0) * brake_input
    var handbrake := config.handbrake_force_n / maxf(config.mass_kg, 1.0) * handbrake_input * 0.72
    return (service + handbrake) * config.arcade_braking_scale

func calculate_ground_force_scale(contact_factor: float, surface_grip_factor: float) -> float:
    return clampf(contact_factor, 0.0, 1.0) * clampf(surface_grip_factor, 0.05, 2.0)

func calculate_effective_yaw_inertia(inverse_inertia_tensor: Basis, up: Vector3) -> float:
    var axis := up.normalized()
    var inverse_inertia := axis.dot(inverse_inertia_tensor * axis)
    return 1.0 / maxf(inverse_inertia, 0.000001)

func calculate_differential_yaw_torque(config: VehicleConfig, wheel_states: Array[Dictionary], total_drive_torque_nm: float) -> float:
    var lock_strength := clampf(config.rear_differential_locking_strength, 0.0, 1.0)
    if lock_strength <= 0.0 or absf(total_drive_torque_nm) <= 0.001:
        return 0.0

    var left_omega := 0.0
    var right_omega := 0.0
    var has_left := false
    var has_right := false
    for wheel in wheel_states:
        if not bool(wheel.get("is_driven", false)) or bool(wheel.get("is_front", false)):
            continue
        var anchor: Vector3 = wheel.get("anchor_local", Vector3.ZERO)
        if anchor.x < 0.0:
            left_omega = float(wheel.get("omega", 0.0))
            has_left = true
        elif anchor.x > 0.0:
            right_omega = float(wheel.get("omega", 0.0))
            has_right = true
    if not has_left or not has_right:
        return 0.0

    var average_omega := (absf(left_omega) + absf(right_omega)) * 0.5
    var speed_difference := (left_omega - right_omega) / maxf(average_omega, 8.0)
    var torque_transfer := clampf(speed_difference, -1.0, 1.0) * lock_strength * 0.35
    return (total_drive_torque_nm / maxf(config.wheel_radius, 0.05)) * torque_transfer * maxf(config.track_width_m, 0.1) * 0.5

func apply_arcade_motion(
    state: PhysicsDirectBodyState3D,
    config: VehicleConfig,
    body_state: Dictionary,
    steering_angle_rad: float,
    drive_torque_nm: float,
    brake_input: float,
    handbrake_input: float,
    throttle_input: float,
    contact_factor: float,
    surface_grip_factor: float = 1.0,
    differential_yaw_torque_nm: float = 0.0
) -> Dictionary:
    var dt := state.step
    if dt <= 0.0:
        return {}

    var forward: Vector3 = body_state["forward"]
    var right: Vector3 = body_state["right"]
    var up: Vector3 = body_state["up"]
    var forward_speed := float(body_state["speed_mps"])
    var lateral_speed := float(body_state["lateral_speed_mps"])
    var ground_force_scale := calculate_ground_force_scale(contact_factor, surface_grip_factor)
    var targets := calculate_targets(config, body_state, steering_angle_rad, throttle_input, handbrake_input)

    var requested_drive_acceleration := drive_torque_nm / maxf(config.wheel_radius * config.mass_kg, 1.0)
    requested_drive_acceleration = clampf(requested_drive_acceleration, -18.0, 22.0) * config.arcade_acceleration_scale
    var drive_acceleration := requested_drive_acceleration * ground_force_scale
    if absf(drive_acceleration) > 0.0001:
        state.apply_central_force(forward * drive_acceleration * config.mass_kg)

    var requested_brake_deceleration := calculate_brake_deceleration(config, brake_input, handbrake_input)
    var brake_deceleration := requested_brake_deceleration * ground_force_scale
    if absf(forward_speed) > 0.15 and brake_deceleration > 0.0:
        state.apply_central_force(-forward * signf(forward_speed) * brake_deceleration * config.mass_kg)

    var lateral_acceleration := -lateral_speed * float(targets["lateral_resistance"]) * ground_force_scale
    lateral_acceleration = clampf(lateral_acceleration, -18.0, 18.0)
    state.apply_central_force(right * lateral_acceleration * config.mass_kg)

    var current_yaw_rate := float(body_state["yaw_rate_rad_s"])
    var requested_yaw_acceleration := (float(targets["target_yaw_rate_rad_s"]) - current_yaw_rate) * config.arcade_yaw_response
    requested_yaw_acceleration = clampf(requested_yaw_acceleration, -14.0, 14.0)
    var yaw_acceleration := requested_yaw_acceleration * ground_force_scale
    var yaw_inertia := calculate_effective_yaw_inertia(state.inverse_inertia_tensor, up)
    var yaw_torque := yaw_acceleration * yaw_inertia + differential_yaw_torque_nm * ground_force_scale
    if absf(yaw_torque) > 0.0001:
        state.apply_torque(up * yaw_torque)

    return {
        "drive_acceleration_mps2": drive_acceleration,
        "requested_drive_acceleration_mps2": requested_drive_acceleration,
        "brake_deceleration_mps2": brake_deceleration,
        "requested_brake_deceleration_mps2": requested_brake_deceleration,
        "lateral_acceleration_mps2": lateral_acceleration,
        "lateral_resistance": float(targets["lateral_resistance"]),
        "target_yaw_rate_rad_s": float(targets["target_yaw_rate_rad_s"]),
        "yaw_acceleration_rad_s2": yaw_acceleration,
        "yaw_inertia_kg_m2": yaw_inertia,
        "differential_yaw_torque_nm": differential_yaw_torque_nm * ground_force_scale,
        "drift_progress": float(targets["drift_progress"]),
        "contact_factor": contact_factor,
        "surface_grip_factor": surface_grip_factor,
        "ground_force_scale": ground_force_scale,
    }
