class_name VehiclePhysicsModel
extends RefCounted

const AIR_DENSITY := 1.225
const GRAVITY := 9.8
const QUERY_MARGIN_M := 0.18

var engine_rpm: float = 900.0
var current_gear: int = 1
var _reverse_latched := false
var _shift_timer := 0.0
var _wheel_queries: Array[PhysicsRayQueryParameters3D] = []


func initialize(_config: VehicleConfig, body: RigidBody3D, wheel_states: Array[Dictionary]) -> void:
    _wheel_queries.clear()
    for _wheel in wheel_states:
        var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, _config.wheel_query_collision_mask, [body.get_rid()])
        query.hit_back_faces = true
        _wheel_queries.append(query)
    engine_rpm = _config.idle_rpm
    current_gear = 1
    _reverse_latched = false
    _shift_timer = 0.0


func step(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, controls: Dictionary, wheel_states: Array[Dictionary], steering_angle_rad: float) -> Dictionary:
    var dt := state.step
    if dt <= 0.0 or wheel_states.size() != 4 or _wheel_queries.size() != 4:
        return {}

    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var right := basis.x.normalized()
    var forward_speed := state.linear_velocity.dot(forward)
    var linear_speed := state.linear_velocity.length()
    var throttle := clampf(float(controls.get("throttle", 0.0)), 0.0, 1.0)
    var brake := clampf(float(controls.get("brake", 0.0)), 0.0, 1.0)
    var handbrake := clampf(float(controls.get("handbrake", 0.0)), 0.0, 1.0)
    var steering := clampf(float(controls.get("steering", 0.0)), -1.0, 1.0)

    _update_contacts(state, body, config, wheel_states, forward, right, up, steering_angle_rad)

    if absf(forward_speed) < 0.8 and brake > 0.2 and throttle < 0.05:
        _reverse_latched = true
    elif throttle > 0.05:
        _reverse_latched = false
    var reversing := _reverse_latched
    var drive_input := brake if reversing else throttle
    var service_brake := 0.0 if reversing else brake

    var rear_left := -1
    var rear_right := -1
    var driven_omega_sum := 0.0
    var driven_count := 0
    var contacts := 0
    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        if bool(wheel.get("contact", false)):
            contacts += 1
        if bool(wheel.get("is_driven", false)):
            driven_omega_sum += float(wheel.get("omega", 0.0))
            driven_count += 1
            var anchor: Vector3 = wheel.get("anchor_local", Vector3.ZERO)
            if anchor.x < 0.0:
                rear_left = index
            else:
                rear_right = index
    var average_rear_omega := driven_omega_sum / maxf(float(driven_count), 1.0)
    var axle_torque := _calculate_axle_torque(config, dt, average_rear_omega, forward_speed, drive_input, reversing)
    var lock := clampf(config.rear_differential_locking_strength, 0.0, 1.0)
    var left_omega := float(wheel_states[rear_left].get("omega", 0.0)) if rear_left >= 0 else average_rear_omega
    var right_omega := float(wheel_states[rear_right].get("omega", 0.0)) if rear_right >= 0 else average_rear_omega
    var bias := clampf((right_omega - left_omega) / 40.0, -0.25, 0.25) * lock
    var left_drive_torque := axle_torque * (0.5 + bias)
    var right_drive_torque := axle_torque - left_drive_torque

    var wheel_loads: Array[float] = []
    var wheel_slip_angles: Array[float] = []
    var wheel_long_slips: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lateral_forces: Array[float] = []
    var wheel_grip_usages: Array[float] = []
    var wheel_details: Array[Dictionary] = []
    var total_longitudinal_force := 0.0
    var total_lateral_force := 0.0
    var total_contact_load := 0.0
    var total_surface_load := 0.0

    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        var is_front := bool(wheel.get("is_front", false))
        var is_driven := bool(wheel.get("is_driven", false))
        var drive_torque := 0.0
        if index == rear_left:
            drive_torque = left_drive_torque
        elif index == rear_right:
            drive_torque = right_drive_torque

        var normal_load := maxf(float(wheel.get("normal_load", 0.0)), 0.0)
        var surface_friction := float(wheel.get("surface_friction", 1.0))
        var wheel_speed := float(wheel.get("longitudinal_speed", forward_speed))
        var lateral_speed := float(wheel.get("lateral_speed", 0.0))
        var omega := float(wheel.get("omega", 0.0))
        if bool(wheel.get("contact", false)) and absf(omega) < 0.1:
            omega = wheel_speed / maxf(config.wheel_radius, 0.05)

        var brake_torque := _calculate_brake_torque(config, is_front, service_brake, handbrake)
        var brake_direction := signf(omega)
        if is_zero_approx(brake_direction):
            brake_direction = signf(wheel_speed)
        var requested_longitudinal := (drive_torque - brake_torque * brake_direction) / maxf(config.wheel_radius, 0.05)
        var slip_angle := atan2(lateral_speed, maxf(absf(wheel_speed), 1.0))
        var slip_ratio := (omega * config.wheel_radius - wheel_speed) / maxf(absf(wheel_speed), 2.0)

        var peak_angle := maxf(config.tire_peak_slip_angle_rad, 0.02)
        var slide_angle := maxf(config.tire_slide_angle_rad, peak_angle + 0.05)
        var slide_progress := clampf((absf(slip_angle) - peak_angle) / (slide_angle - peak_angle), 0.0, 1.0)
        var base_friction := lerpf(config.tire_static_friction, config.tire_sliding_friction, slide_progress)
        var axle_multiplier := config.front_tire_grip_multiplier if is_front else config.rear_tire_grip_multiplier
        if not is_front:
            axle_multiplier *= lerpf(1.0, config.handbrake_grip_multiplier, handbrake)
        var grip_capacity := normal_load * base_friction * axle_multiplier * surface_friction
        var lateral_capacity := grip_capacity * lerpf(1.0, config.tire_high_slip_lateral_grip_ratio, slide_progress)
        var requested_lateral := -tan(slip_angle) * normal_load * 5.0
        var longitudinal_force := requested_longitudinal
        var lateral_force := clampf(requested_lateral, -lateral_capacity, lateral_capacity)
        var combined_force := Vector2(longitudinal_force, lateral_force)
        var combined_limit := maxf(grip_capacity, 0.0)
        if combined_force.length() > combined_limit and combined_force.length() > 0.001:
            combined_force *= combined_limit / combined_force.length()
        longitudinal_force = combined_force.x
        lateral_force = combined_force.y
        var grip_usage := combined_force.length() / combined_limit if combined_limit > 0.1 else 0.0

        if bool(wheel.get("contact", false)):
            var wheel_forward: Vector3 = wheel.get("wheel_forward", forward)
            var wheel_right: Vector3 = wheel.get("wheel_right", right)
            var contact_point: Vector3 = wheel.get("contact_point", state.transform.origin)
            var force := wheel_forward * longitudinal_force + wheel_right * lateral_force
            if force.length_squared() > 0.0001:
                state.apply_force(force, contact_point - state.transform.origin)
            total_longitudinal_force += longitudinal_force
            total_lateral_force += lateral_force
            total_contact_load += normal_load
            total_surface_load += normal_load * surface_friction

        var inertia := maxf(config.wheel_inertia_kg_m2, 0.05)
        var net_wheel_torque := drive_torque - brake_torque * brake_direction - longitudinal_force * config.wheel_radius
        omega += net_wheel_torque / inertia * dt
        omega = clampf(omega, -500.0, 500.0)
        wheel["omega"] = omega
        wheel["slip_angle"] = slip_angle
        wheel["long_slip"] = slip_ratio
        wheel["longitudinal_force"] = longitudinal_force
        wheel["lateral_force"] = lateral_force
        wheel["grip_usage"] = grip_usage
        wheel_states[index] = wheel

        wheel_loads.append(normal_load)
        wheel_slip_angles.append(rad_to_deg(slip_angle))
        wheel_long_slips.append(slip_ratio)
        wheel_long_forces.append(longitudinal_force)
        wheel_lateral_forces.append(lateral_force)
        wheel_grip_usages.append(grip_usage)
        wheel_details.append({
            "name": String(wheel.get("name", "wheel_%d" % index)),
            "is_front": is_front,
            "contact": bool(wheel.get("contact", false)),
            "compression_m": float(wheel.get("compression", 0.0)),
            "suspension_compression_velocity_mps": float(wheel.get("suspension_compression_velocity", 0.0)),
            "suspension_force_n": float(wheel.get("suspension_force", 0.0)),
            "normal_load_n": normal_load,
            "longitudinal_force_n": longitudinal_force,
            "lateral_force_n": lateral_force,
            "slip_angle_deg": rad_to_deg(slip_angle),
            "long_slip_ratio": slip_ratio,
            "grip_usage": grip_usage,
            "omega_rad_s": omega,
            "surface_friction": surface_friction,
            "contact_point": wheel.get("contact_point", Vector3.ZERO),
            "contact_normal": wheel.get("contact_normal", up),
        })

    var drag_force := 0.5 * AIR_DENSITY * config.drag_coefficient * config.frontal_area_m2 * forward_speed * absf(forward_speed)
    if absf(drag_force) > 0.01:
        state.apply_central_force(-forward * drag_force)
    var downforce := 0.5 * AIR_DENSITY * config.downforce_coefficient * config.frontal_area_m2 * linear_speed * linear_speed
    if downforce > 0.01 and contacts > 0:
        state.apply_central_force(-up * downforce)

    var slip_angle_body := atan2(state.linear_velocity.dot(right), maxf(absf(forward_speed), 0.5))
    return {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": forward_speed,
        "speed_kmh": absf(forward_speed) * 3.6,
        "linear_speed_mps": linear_speed,
        "engine_rpm": engine_rpm,
        "gear": "R" if reversing else str(current_gear),
        "throttle": drive_input,
        "brake": service_brake,
        "handbrake": handbrake,
        "steering": steering,
        "slip_angle_deg": rad_to_deg(slip_angle_body),
        "yaw_rate": state.angular_velocity.dot(up),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
        "wheel_contacts": contacts,
        "wheel_contact_details": wheel_details,
        "is_reversing": reversing,
        "wheel_loads": wheel_loads,
        "wheel_slip_angles_deg": wheel_slip_angles,
        "wheel_long_slip_ratios": wheel_long_slips,
        "wheel_longitudinal_forces_n": wheel_long_forces,
        "wheel_lateral_forces_n": wheel_lateral_forces,
        "wheel_grip_usages": wheel_grip_usages,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": forward,
        "forward_speed_mps": forward_speed,
        "drive_torque_nm": axle_torque,
        "drive_acceleration_mps2": total_longitudinal_force / maxf(config.mass_kg, 1.0),
        "longitudinal_acceleration_mps2": total_longitudinal_force / maxf(config.mass_kg, 1.0),
        "lateral_acceleration_mps2": total_lateral_force / maxf(config.mass_kg, 1.0),
        "brake_deceleration_mps2": absf(total_longitudinal_force / maxf(config.mass_kg, 1.0)) if service_brake > 0.0 else 0.0,
        "aerodynamic_drag_n": drag_force,
        "downforce_n": downforce,
        "differential_left_torque_nm": left_drive_torque,
        "differential_right_torque_nm": right_drive_torque,
        "contact_factor": float(contacts) / 4.0,
        "surface_grip_factor": total_surface_load / maxf(total_contact_load, 0.001),
        "average_driven_wheel_omega": average_rear_omega,
        "traction_control_scale": 1.0,
    }


func _update_contacts(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary], forward: Vector3, right: Vector3, up: Vector3, steering_angle_rad: float) -> void:
    var space := body.get_world_3d().direct_space_state
    var dt := state.step
    for index in range(4):
        var wheel: Dictionary = wheel_states[index]
        var anchor: Vector3 = wheel.get("anchor_local", Vector3.ZERO)
        var mount_local := anchor + Vector3.UP * config.suspension_rest_length
        var mount_world: Vector3 = state.transform * mount_local
        var ray_length := config.suspension_rest_length + config.suspension_rebound_travel_m + config.wheel_radius + QUERY_MARGIN_M
        var query := _wheel_queries[index]
        query.from = mount_world
        query.to = mount_world - up * ray_length
        var hit := space.intersect_ray(query)

        wheel["contact"] = not hit.is_empty()
        wheel["normal_load"] = 0.0
        wheel["suspension_force"] = 0.0
        wheel["compression"] = 0.0
        wheel["road_height_m"] = 0.0
        wheel["contact_point"] = Vector3.ZERO
        wheel["contact_normal"] = up
        wheel["collider"] = null
        wheel["longitudinal_speed"] = 0.0
        wheel["lateral_speed"] = 0.0
        wheel["wheel_forward"] = forward
        wheel["wheel_right"] = right
        wheel["surface_friction"] = 1.0

        if hit.is_empty():
            wheel["suspension_velocity_initialized"] = false
            wheel["visual_center_world"] = mount_world - up * (config.suspension_rest_length + config.suspension_rebound_travel_m)
            wheel_states[index] = wheel
            continue

        var point: Vector3 = hit["position"]
        var normal: Vector3 = (hit["normal"] as Vector3).normalized()
        var suspension_length := mount_world.distance_to(point) - config.wheel_radius
        var raw_compression := config.suspension_rest_length - suspension_length
        var compression := clampf(raw_compression, -config.suspension_rebound_travel_m, config.suspension_compression_travel_m)
        var compression_velocity := 0.0
        if bool(wheel.get("suspension_velocity_initialized", false)) and dt > 0.0:
            var raw_velocity := (raw_compression - float(wheel.get("previous_raw_compression", raw_compression))) / dt
            compression_velocity = lerpf(float(wheel.get("suspension_compression_velocity", 0.0)), raw_velocity, clampf(dt / (0.025 + dt), 0.0, 1.0))
        var spring_force := config.suspension_spring_stiffness_n_m * maxf(compression, 0.0)
        var damper_force := config.suspension_damping_n_s_m * compression_velocity
        var force_limit := config.mass_kg * GRAVITY * 2.5 / 4.0
        var support_force := clampf(spring_force + damper_force, 0.0, force_limit)
        if support_force > 0.1:
            state.apply_force(up * support_force, mount_world - state.transform.origin)

        var wheel_forward := forward
        if bool(wheel.get("is_front", false)):
            wheel_forward = forward.rotated(up, steering_angle_rad)
        wheel_forward = wheel_forward.slide(normal).normalized()
        if wheel_forward.length_squared() < 0.5:
            wheel_forward = forward
        var wheel_right := wheel_forward.cross(normal).normalized()
        var contact_offset := point - state.transform.origin
        var contact_velocity := state.linear_velocity + state.angular_velocity.cross(contact_offset)
        var collider := hit.get("collider") as Node
        var surface_friction := 1.0
        if collider != null and collider.has_meta("surface_friction"):
            surface_friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)

        wheel["normal_load"] = support_force * maxf(normal.dot(up), 0.2)
        wheel["suspension_force"] = support_force
        wheel["compression"] = compression
        wheel["raw_compression"] = raw_compression
        wheel["previous_raw_compression"] = raw_compression
        wheel["suspension_compression_velocity"] = compression_velocity
        wheel["suspension_velocity_initialized"] = true
        wheel["road_height_m"] = point.y
        wheel["contact_point"] = point
        wheel["contact_normal"] = normal
        wheel["collider"] = collider
        wheel["wheel_forward"] = wheel_forward
        wheel["wheel_right"] = wheel_right
        wheel["longitudinal_speed"] = contact_velocity.dot(wheel_forward)
        wheel["lateral_speed"] = contact_velocity.dot(wheel_right)
        wheel["surface_friction"] = surface_friction
        wheel["visual_center_world"] = point + normal * config.wheel_radius
        wheel_states[index] = wheel


func _calculate_axle_torque(config: VehicleConfig, dt: float, driven_omega: float, speed_mps: float, throttle: float, reversing: bool) -> float:
    var ratio := config.reverse_gear_ratio if reversing else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    var wheel_rpm := absf(speed_mps) / maxf(config.wheel_radius, 0.05) * 60.0 / TAU
    var target_rpm := maxf(config.idle_rpm, wheel_rpm * ratio * config.final_drive_ratio)
    if absf(speed_mps) < 1.0 and throttle > 0.0:
        target_rpm = maxf(target_rpm, lerpf(config.idle_rpm, config.redline_rpm * 0.55, throttle))
    engine_rpm = lerpf(engine_rpm, clampf(target_rpm, config.idle_rpm, config.redline_rpm), clampf(dt * config.engine_rpm_response, 0.0, 1.0))

    if not reversing and _shift_timer <= 0.0:
        if engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
            current_gear += 1
            _shift_timer = config.shift_time_s
        elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
            current_gear -= 1
            _shift_timer = config.shift_time_s
    if _shift_timer > 0.0:
        _shift_timer = maxf(_shift_timer - dt, 0.0)

    var engine_torque := _interpolate_torque(config, engine_rpm) * config.engine_torque_multiplier
    var gear_ratio := config.reverse_gear_ratio if reversing else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    var torque := engine_torque * gear_ratio * config.final_drive_ratio * config.drivetrain_efficiency * throttle
    if _shift_timer > 0.0:
        torque *= config.shift_torque_retention
    return -torque if reversing else torque


func _interpolate_torque(config: VehicleConfig, rpm: float) -> float:
    var count := mini(config.torque_rpm_points.size(), config.torque_nm_points.size())
    if count <= 0:
        return 250.0
    if count == 1 or rpm <= config.torque_rpm_points[0]:
        return config.torque_nm_points[0]
    for index in range(count - 1):
        var rpm_a := config.torque_rpm_points[index]
        var rpm_b := config.torque_rpm_points[index + 1]
        if rpm <= rpm_b:
            var t := inverse_lerp(rpm_a, rpm_b, rpm)
            return lerpf(config.torque_nm_points[index], config.torque_nm_points[index + 1], t)
    return config.torque_nm_points[count - 1]


func _calculate_brake_torque(config: VehicleConfig, is_front: bool, service_brake: float, handbrake: float) -> float:
    var service_share := config.front_brake_bias if is_front else 1.0 - config.front_brake_bias
    var service_torque := config.max_brake_torque_nm * service_brake * service_share * 0.5
    var handbrake_torque := 0.0 if is_front else config.handbrake_torque_nm * handbrake
    return service_torque + handbrake_torque
