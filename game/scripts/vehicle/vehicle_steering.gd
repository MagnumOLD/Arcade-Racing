class_name VehicleSteering
extends RefCounted

var current_angle_rad: float = 0.0


func update(
    steering_input: float,
    vehicle_speed_mps: float,
    config: VehicleConfig,
    delta: float
) -> float:
    var speed_factor := clampf(absf(vehicle_speed_mps) / 75.0, 0.0, 1.0)
    var steer_limit := lerpf(
        config.max_steer_angle_rad,
        config.max_steer_angle_rad * config.high_speed_steer_factor,
        speed_factor
    )
    var target_angle := -steering_input * steer_limit
    current_angle_rad = move_toward(
        current_angle_rad,
        target_angle,
        deg_to_rad(config.steering_rate_deg_s) * delta
    )
    return current_angle_rad
