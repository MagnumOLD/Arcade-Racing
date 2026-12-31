class_name VehicleTireModel
extends RefCounted

func calculate_forces(config: VehicleConfig, wheel: Dictionary, handbrake: float) -> Dictionary:
    if not bool(wheel.get("contact", false)):
        return {"longitudinal_n": 0.0, "lateral_n": 0.0, "slip_ratio": 0.0, "slip_angle_rad": 0.0, "grip_usage": 0.0}
    var load_n := maxf(float(wheel.get("normal_load", 0.0)), 0.0)
    if load_n <= 0.1:
        return {"longitudinal_n": 0.0, "lateral_n": 0.0, "slip_ratio": 0.0, "slip_angle_rad": 0.0, "grip_usage": 0.0}
    var radius := maxf(config.wheel_radius, 0.05)
    var omega := float(wheel.get("omega", 0.0))
    var longitudinal_speed := float(wheel.get("longitudinal_speed", 0.0))
    var lateral_speed := float(wheel.get("lateral_speed", 0.0))
    var slip_ratio := (omega * radius - longitudinal_speed) / maxf(absf(longitudinal_speed), 3.0)
    slip_ratio = clampf(slip_ratio, -3.0, 3.0)
    var slip_angle := atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))
    var is_front := bool(wheel.get("is_front", false))
    var axle_multiplier := config.front_tire_grip_multiplier if is_front else config.rear_tire_grip_multiplier
    var surface_multiplier := clampf(float(wheel.get("surface_friction", 1.0)), 0.05, 2.0)
    var handbrake_multiplier := 1.0
    if not is_front:
        handbrake_multiplier = lerpf(1.0, config.handbrake_grip_multiplier, clampf(handbrake, 0.0, 1.0))
    var peak_mu := maxf(config.tire_static_friction * axle_multiplier * surface_multiplier * handbrake_multiplier, 0.05)
    var sliding_mu := maxf(config.tire_sliding_friction * axle_multiplier * surface_multiplier * handbrake_multiplier, 0.03)
    var peak_angle := maxf(config.tire_peak_slip_angle_rad, 0.01)
    var slide_angle := maxf(config.tire_slide_angle_rad, peak_angle + 0.01)
    var lateral_ratio := absf(slip_angle) / peak_angle
    var lateral_shape := tanh(lateral_ratio)
    var post_peak := clampf((absf(slip_angle) - peak_angle) / maxf(slide_angle - peak_angle, 0.01), 0.0, 1.0)
    var lateral_mu := lerpf(peak_mu, sliding_mu, post_peak)
    var cornering_stiffness := load_n * peak_mu / peak_angle
    var longitudinal_stiffness := load_n * peak_mu * 2.4
    var requested_longitudinal := clampf(slip_ratio * longitudinal_stiffness, -load_n * peak_mu, load_n * peak_mu)
    var requested_lateral := -signf(slip_angle) * minf(absf(slip_angle) / peak_angle, 1.0) * load_n * peak_mu
    if absf(slip_angle) > peak_angle:
        requested_lateral = -signf(slip_angle) * load_n * lateral_mu
    var combined_capacity := load_n * maxf(peak_mu, sliding_mu)
    var normalized_force := Vector2(requested_longitudinal, requested_lateral)
    var requested_length := normalized_force.length()
    var force_scale := minf(1.0, combined_capacity / maxf(requested_length, 0.001))
    var longitudinal_force := requested_longitudinal * force_scale
    var lateral_force := requested_lateral * force_scale
    var grip_usage := Vector2(longitudinal_force, lateral_force).length() / maxf(combined_capacity, 0.001)
    return {
        "longitudinal_n": longitudinal_force,
        "lateral_n": lateral_force,
        "slip_ratio": slip_ratio,
        "slip_angle_rad": slip_angle,
        "grip_usage": grip_usage,
        "cornering_stiffness_n_rad": cornering_stiffness,
        "grip_capacity_n": combined_capacity,
    }
