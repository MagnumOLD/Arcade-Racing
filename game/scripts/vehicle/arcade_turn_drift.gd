extends RefCounted

static func update(
    config: VehicleConfig,
    current_amount: float,
    steering: float,
    throttle: float,
    handbrake: float,
    speed_mps: float,
    lateral_speed: float,
    delta: float
) -> Dictionary:
    var target_amount := 0.0
    var speed_kmh := absf(speed_mps) * 3.6
    var handbrake_start_speed := maxf(config.drift_initiation_speed_kmh * 0.45, 12.0)
    if handbrake > 0.08 and speed_kmh >= handbrake_start_speed:
        target_amount = 1.0
    elif speed_kmh >= config.drift_initiation_speed_kmh and throttle > 0.25 and absf(steering) > 0.32:
        target_amount = 0.55

    var rate := config.drift_recovery_rate if target_amount < current_amount else config.drift_build_rate
    var amount := move_toward(current_amount, target_amount, rate * delta)
    var direction := signf(steering)
    if absf(direction) < 0.01:
        direction = signf(-lateral_speed)
    var target_lateral_speed := -direction * absf(speed_mps) * sin(deg_to_rad(config.drift_angle_degrees)) * amount
    return {
        "amount": amount,
        "target_lateral_speed": target_lateral_speed,
    }
