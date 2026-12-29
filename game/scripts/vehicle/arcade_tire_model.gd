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

    var friction := lerpf(peak_friction, sliding_friction, slip_blend)
    if not is_front:
        friction *= lerpf(1.0, 0.46, handbrake)
    friction *= maxf(surface_friction, 0.05)
    friction *= axle_grip_multiplier * world_grip_multiplier
    var force_limit := maxf(normal_load * friction, 1.0)

    var longitudinal_slip_speed := wheel_omega * wheel_radius - longitudinal_speed
    var longitudinal_slip_ratio := longitudinal_slip_speed / maxf(absf(longitudinal_speed), 2.0)
    var longitudinal_force := clampf(longitudinal_slip_speed * vehicle_mass * 0.72, -force_limit, force_limit)
    var lateral_force := clampf(-lateral_speed * vehicle_mass * 0.82, -force_limit, force_limit)

    var combined_force := sqrt(longitudinal_force * longitudinal_force + lateral_force * lateral_force)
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
