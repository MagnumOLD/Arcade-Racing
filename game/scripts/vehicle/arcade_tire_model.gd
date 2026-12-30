extends RefCounted

static func evaluate(
    longitudinal_speed: float,
    lateral_speed: float,
    wheel_omega: float,
    wheel_radius: float,
    normal_load: float,
    vehicle_mass: float,
    surface_friction: float,
    peak_friction: float,
    sliding_friction: float,
    peak_slip_angle: float,
    slide_slip_angle: float,
    is_front: bool,
    handbrake: float,
    drift_state: float,
    axle_grip_multiplier: float,
    world_grip_multiplier: float
) -> Dictionary:
    var slip_angle := atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))
    var slip_blend := clampf(
        (absf(slip_angle) - peak_slip_angle) / maxf(slide_slip_angle - peak_slip_angle, 0.01),
        0.0,
        1.0
    )
    slip_blend = slip_blend * slip_blend * (3.0 - 2.0 * slip_blend)

    var grip_multiplier := maxf(surface_friction, 0.05) * axle_grip_multiplier * world_grip_multiplier
    var drift_amount := 0.0
    if not is_front:
        drift_amount = maxf(clampf(handbrake, 0.0, 1.0), clampf(drift_state, 0.0, 1.0))

    var friction := lerpf(peak_friction, sliding_friction, slip_blend) * grip_multiplier
    var longitudinal_force_limit := maxf(normal_load * friction, 1.0)
    var lateral_grip_multiplier := lerpf(1.0, 0.68, drift_amount)
    var peak_lateral_force_limit := maxf(normal_load * peak_friction * grip_multiplier * lateral_grip_multiplier, 1.0)
    var sliding_lateral_force_limit := maxf(normal_load * sliding_friction * grip_multiplier * lateral_grip_multiplier, 1.0)

    var longitudinal_slip_speed := wheel_omega * wheel_radius - longitudinal_speed
    var longitudinal_slip_ratio := longitudinal_slip_speed / maxf(absf(longitudinal_speed), 2.0)
    var raw_longitudinal_force := longitudinal_slip_speed * vehicle_mass * 0.72
    var longitudinal_force := tanh(raw_longitudinal_force / longitudinal_force_limit) * longitudinal_force_limit

    var slip_angle_abs := absf(slip_angle)
    var lateral_force_magnitude := 0.0
    if slip_angle_abs <= peak_slip_angle:
        lateral_force_magnitude = peak_lateral_force_limit * clampf(
            slip_angle_abs / maxf(peak_slip_angle, 0.01),
            0.0,
            1.0
        )
    elif slip_angle_abs < slide_slip_angle:
        var slide_progress := clampf(
            (slip_angle_abs - peak_slip_angle) / maxf(slide_slip_angle - peak_slip_angle, 0.01),
            0.0,
            1.0
        )
        slide_progress = slide_progress * slide_progress * (3.0 - 2.0 * slide_progress)
        lateral_force_magnitude = lerpf(peak_lateral_force_limit, sliding_lateral_force_limit, slide_progress)
    else:
        var high_slip_progress := clampf(
            (slip_angle_abs - slide_slip_angle) / deg_to_rad(30.0),
            0.0,
            1.0
        )
        lateral_force_magnitude = sliding_lateral_force_limit * lerpf(1.0, 0.85, high_slip_progress)

    var lateral_force := -signf(lateral_speed) * lateral_force_magnitude

    var longitudinal_usage := longitudinal_force / longitudinal_force_limit
    if not is_front:
        longitudinal_usage *= lerpf(1.0, 0.65, drift_amount)
    var lateral_force_limit := lerpf(peak_lateral_force_limit, sliding_lateral_force_limit, slip_blend)
    var lateral_usage := lateral_force / maxf(lateral_force_limit, 1.0)
    var combined_usage := sqrt(longitudinal_usage * longitudinal_usage + lateral_usage * lateral_usage)
    if combined_usage > 1.0:
        var scale := 1.0 / combined_usage
        longitudinal_force *= scale
        lateral_force *= scale

    return {
        "longitudinal_force": longitudinal_force,
        "lateral_force": lateral_force,
        "slip_angle": slip_angle,
        "long_slip_ratio": longitudinal_slip_ratio,
        "friction": friction,
    }
