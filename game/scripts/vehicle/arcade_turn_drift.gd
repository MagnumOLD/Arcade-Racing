extends RefCounted

const ArcadeStability = preload("res://game/scripts/vehicle/arcade_stability.gd")


static func update(
    config: VehicleConfig,
    current_amount: float,
    steering: float,
    throttle: float,
    handbrake: float,
    speed_mps: float,
    lateral_speed: float,
    grip: float,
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
    if is_zero_approx(direction):
        direction = signf(-lateral_speed)

    var target_lateral_speed := -direction * absf(speed_mps) * sin(deg_to_rad(config.drift_angle_degrees)) * amount
    var grip_factor := clampf(grip / maxf(config.grip_strength, 0.1), 0.2, 1.2)
    var assist := ArcadeStability.get_assist_strength(config, amount) * grip_factor
    var corrected_lateral_speed := move_toward(lateral_speed, target_lateral_speed, assist * delta)

    return {
        "amount": amount,
        "lateral_speed": corrected_lateral_speed,
    }
