class_name VehicleSteeringModel
extends RefCounted

var current_angle_rad := 0.0

func update(steering_input: float, speed_mps: float, config: VehicleConfig, delta: float) -> float:
    var speed_factor := clampf(absf(speed_mps) / maxf(config.steering_speed_reference_mps, 1.0), 0.0, 1.0)
    var high_speed_limit := config.max_steer_angle_rad * config.high_speed_steer_factor
    var steer_limit := lerpf(config.max_steer_angle_rad, high_speed_limit, speed_factor)
    var target := -clampf(steering_input, -1.0, 1.0) * steer_limit
    current_angle_rad = move_toward(current_angle_rad, target, deg_to_rad(config.steering_rate_deg_s) * delta)
    return current_angle_rad
