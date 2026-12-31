extends RefCounted

static func get_yaw_rate(config: VehicleConfig, steering: float, speed_mps: float, drift_amount: float) -> float:
    var speed_factor := clampf(absf(speed_mps) / 22.0, 0.0, 1.0)
    var response := lerpf(config.steering_low_speed_factor, config.steering_high_speed_factor, speed_factor)
    var drift_response := lerpf(1.0, config.drift_turn_multiplier, clampf(drift_amount, 0.0, 1.0))
    return -steering * deg_to_rad(config.max_yaw_rate_degrees) * response * drift_response
