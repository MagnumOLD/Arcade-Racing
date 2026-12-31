extends RefCounted

static func correct_lateral_speed(
    config: VehicleConfig,
    lateral_speed: float,
    target_lateral_speed: float,
    grip: float,
    drift_amount: float,
    delta: float
) -> float:
    var correction_rate := lerpf(
        config.stability_strength,
        config.drift_stability_strength,
        clampf(drift_amount, 0.0, 1.0)
    )
    var grip_scale := clampf(grip / maxf(config.grip_strength, 0.1), 0.25, 1.5)
    return move_toward(lateral_speed, target_lateral_speed, correction_rate * grip_scale * delta)
