extends RefCounted

static func update(
    delta: float,
    config: VehicleConfig,
    current_speed: float,
    throttle: float,
    brake: float,
    handbrake: float,
    current_rpm: float,
    reverse_latched: bool
) -> Dictionary:
    var reversing := reverse_latched
    if throttle > 0.05:
        reversing = false
    elif brake > 0.1 and absf(current_speed) < 1.5:
        reversing = true

    var throttle_input := brake if reversing else throttle
    var brake_input := 0.0 if reversing else brake
    var speed := current_speed
    var speed_limit := config.max_speed_kmh / 3.6

    if reversing:
        speed -= config.reverse_acceleration_mps2 * throttle_input * delta
        speed = maxf(speed, -config.reverse_speed_kmh / 3.6)
    elif throttle_input > 0.0:
        var speed_ratio := clampf(absf(speed) / maxf(speed_limit, 1.0), 0.0, 1.0)
        var acceleration := config.acceleration_mps2 * config.engine_torque_multiplier
        acceleration *= lerpf(1.0, 0.28, speed_ratio)
        speed += acceleration * throttle_input * delta

    if brake_input > 0.0:
        speed = move_toward(speed, 0.0, config.brake_deceleration_mps2 * brake_input * delta)
    elif throttle_input <= 0.0 and not reversing:
        speed = move_toward(speed, 0.0, config.coast_deceleration_mps2 * delta)

    if handbrake > 0.0:
        speed = move_toward(speed, 0.0, config.handbrake_deceleration_mps2 * handbrake * delta)

    speed = clampf(speed, -config.reverse_speed_kmh / 3.6, speed_limit)

    var speed_ratio := clampf(absf(speed) / maxf(speed_limit, 1.0), 0.0, 1.0)
    var gear_count := maxi(config.gear_ratios.size(), 1)
    var last_ratio := maxf(config.gear_ratios[gear_count - 1] if not config.gear_ratios.is_empty() else 1.0, 0.01)
    var gear := gear_count
    var target_rpm := config.redline_rpm

    for gear_index in range(gear_count):
        var ratio := config.gear_ratios[gear_index] if not config.gear_ratios.is_empty() else 1.0
        var gear_rpm := config.idle_rpm + (config.redline_rpm - config.idle_rpm) * speed_ratio * ratio / last_ratio
        if gear_rpm <= config.redline_rpm:
            gear = gear_index + 1
            target_rpm = gear_rpm
            break

    target_rpm = maxf(target_rpm, config.idle_rpm + throttle_input * 2200.0)
    target_rpm = minf(target_rpm, config.redline_rpm)
    if throttle_input <= 0.01 and absf(speed) < 0.5:
        target_rpm = config.idle_rpm

    var rpm := lerpf(current_rpm, target_rpm, clampf(delta * config.engine_rpm_response, 0.0, 1.0))
    return {
        "speed_mps": speed,
        "engine_rpm": rpm,
        "gear": gear,
        "is_reversing": reversing,
        "throttle": throttle_input,
        "brake": brake_input,
    }
