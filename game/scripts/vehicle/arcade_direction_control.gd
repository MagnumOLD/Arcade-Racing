class_name ArcadeDirectionControl
extends RefCounted

var current_angle_rad: float = 0.0

func update(steering_input: float, speed_mps: float, config: VehicleConfig, delta: float) -> float:
    var speed_factor := clampf(absf(speed_mps) / maxf(config.steering_speed_reference_mps, 1.0), 0.0, 1.0)
    var high_speed_limit := deg_to_rad(config.max_steer_angle_deg) * config.high_speed_steer_factor
    var low_speed_limit := deg_to_rad(config.max_steer_angle_deg)
    var steer_limit := lerpf(low_speed_limit, high_speed_limit, speed_factor)
    var target_angle := -steering_input * steer_limit
    current_angle_rad = move_toward(
        current_angle_rad,
        target_angle,
        deg_to_rad(config.steering_rate_deg_s) * delta
    )
    return current_angle_rad
