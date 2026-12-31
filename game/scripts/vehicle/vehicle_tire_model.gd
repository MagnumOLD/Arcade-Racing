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
    var surface_multiplier := clampf(float(wheel.get("surface_friction", 1.0)) * PhysicsRuntimeConfig.surface_grip_multiplier, 0.05, 2.0)
    var reference_load := maxf(config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * 0.25, 1.0)
    var load_sensitivity := pow(maxf(load_n / reference_load, 0.1), -config.tire_load_sensitivity)
    var handbrake_multiplier := 1.0
    if not is_front:
        handbrake_multiplier = lerpf(1.0, config.handbrake_grip_multiplier, clampf(handbrake, 0.0, 1.0))
    var peak_mu := maxf(config.tire_static_friction * axle_multiplier * surface_multiplier * handbrake_multiplier * load_sensitivity, 0.05)
    var sliding_mu := maxf(minf(config.tire_sliding_friction, config.tire_static_friction * config.tire_high_slip_lateral_grip_ratio) * axle_multiplier * surface_multiplier * handbrake_multiplier * load_sensitivity, 0.03)
    var peak_angle := maxf(config.tire_peak_slip_angle_rad, 0.01)
    var slide_angle := maxf(config.tire_slide_angle_rad, peak_angle + 0.01)
    var post_peak := clampf((absf(slip_angle) - peak_angle) / maxf(slide_angle - peak_angle, 0.01), 0.0, 1.0)
    var lateral_mu := lerpf(peak_mu, sliding_mu, post_peak)
    var longitudinal_peak_slip := maxf(config.tire_peak_slip_ratio, 0.01)
    var longitudinal_slide_slip := maxf(config.tire_slide_slip_ratio, longitudinal_peak_slip + 0.01)
    var longitudinal_post_peak := clampf((absf(slip_ratio) - longitudinal_peak_slip) / (longitudinal_slide_slip - longitudinal_peak_slip), 0.0, 1.0)
    var longitudinal_mu := lerpf(peak_mu, sliding_mu, longitudinal_post_peak)
    var cornering_stiffness := load_n * peak_mu / peak_angle
    var requested_longitudinal := signf(slip_ratio) * minf(absf(slip_ratio) / longitudinal_peak_slip, 1.0) * load_n * longitudinal_mu
    var requested_lateral := -signf(slip_angle) * minf(absf(slip_angle) / peak_angle, 1.0) * load_n * peak_mu
    if absf(slip_angle) > peak_angle:
        requested_lateral = -signf(slip_angle) * load_n * lateral_mu
    var longitudinal_capacity := maxf(load_n * longitudinal_mu, 0.1)
    var lateral_capacity := maxf(load_n * lateral_mu, 0.1)
    var combined_usage := sqrt(pow(requested_longitudinal / longitudinal_capacity, 2.0) + pow(requested_lateral / lateral_capacity, 2.0))
    var force_scale := 1.0 / maxf(combined_usage, 1.0)
    var combined_capacity := maxf(longitudinal_capacity, lateral_capacity)
    var longitudinal_force := requested_longitudinal * force_scale
    var lateral_force := requested_lateral * force_scale
    var grip_usage := sqrt(pow(longitudinal_force / longitudinal_capacity, 2.0) + pow(lateral_force / lateral_capacity, 2.0))
    return {
        "longitudinal_n": longitudinal_force,
        "lateral_n": lateral_force,
        "slip_ratio": slip_ratio,
        "slip_angle_rad": slip_angle,
        "grip_usage": grip_usage,
        "cornering_stiffness_n_rad": cornering_stiffness,
        "grip_capacity_n": combined_capacity,
        "longitudinal_capacity_n": longitudinal_capacity,
        "lateral_capacity_n": lateral_capacity,
    }
