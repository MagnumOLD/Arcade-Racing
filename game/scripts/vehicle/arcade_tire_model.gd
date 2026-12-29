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
    lateral_stiffness: float,
    longitudinal_stiffness: float,
    peak_slip_ratio: float,
    slide_slip_ratio: float,
    is_front: bool,
    handbrake: float,
    axle_grip_multiplier: float,
    world_grip_multiplier: float
) -> Dictionary:
    var slip_angle := atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))
    var absolute_slip_angle := absf(slip_angle)
    var lateral_peak_angle := maxf(peak_slip_angle, 0.01)
    var lateral_slide_angle := maxf(slide_slip_angle, lateral_peak_angle + 0.01)
    var lateral_response := _normalized_slip_response(
        absolute_slip_angle,
        lateral_peak_angle,
        lateral_stiffness
    )
    var lateral_slide_blend := _smoothstep01(
        (absolute_slip_angle - lateral_peak_angle) / (lateral_slide_angle - lateral_peak_angle)
    )

    var longitudinal_slip_speed := wheel_omega * wheel_radius - longitudinal_speed
    var longitudinal_slip_ratio := longitudinal_slip_speed / maxf(absf(longitudinal_speed), 2.0)
    var absolute_slip_ratio := absf(longitudinal_slip_ratio)
    var longitudinal_peak_ratio := maxf(peak_slip_ratio, 0.01)
    var longitudinal_slide_ratio := maxf(slide_slip_ratio, longitudinal_peak_ratio + 0.01)
    var longitudinal_response := _normalized_slip_response(
        absolute_slip_ratio,
        longitudinal_peak_ratio,
        longitudinal_stiffness
    )
    var longitudinal_slide_blend := _smoothstep01(
        (absolute_slip_ratio - longitudinal_peak_ratio) / (longitudinal_slide_ratio - longitudinal_peak_ratio)
    )

    var modifier := maxf(surface_friction, 0.05) * axle_grip_multiplier * world_grip_multiplier
    if not is_front:
        modifier *= lerpf(1.0, 0.46, clampf(handbrake, 0.0, 1.0))

    var peak_mu := maxf(peak_friction, 0.05) * modifier
    var sliding_mu := maxf(sliding_friction, 0.05) * modifier
    var combined_slide_blend := maxf(lateral_slide_blend, longitudinal_slide_blend)
    var friction := lerpf(peak_mu, sliding_mu, combined_slide_blend)
    var force_limit := maxf(normal_load * friction, 1.0)

    var longitudinal_force := signf(longitudinal_slip_speed) * normal_load * peak_mu * longitudinal_response
    var lateral_force := -signf(lateral_speed) * normal_load * peak_mu * lateral_response

    var combined_force := Vector2(longitudinal_force, lateral_force).length()
    if combined_force > force_limit:
        var scale := force_limit / combined_force
        longitudinal_force *= scale
        lateral_force *= scale

    return {
        "longitudinal_force": longitudinal_force,
        "lateral_force": lateral_force,
        "slip_angle": slip_angle,
        "long_slip_ratio": longitudinal_slip_ratio,
        "friction": friction,
    }


static func _normalized_slip_response(slip: float, peak_slip: float, stiffness: float) -> float:
    var safe_stiffness := maxf(stiffness, 0.1)
    var peak_response := atan(safe_stiffness * peak_slip)
    if peak_response <= 0.0001:
        return 0.0
    return clampf(atan(safe_stiffness * minf(slip, peak_slip)) / peak_response, 0.0, 1.0)


static func _smoothstep01(value: float) -> float:
    var t := clampf(value, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
