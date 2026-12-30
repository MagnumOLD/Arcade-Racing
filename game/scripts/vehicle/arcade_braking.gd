class_name ArcadeBraking
extends RefCounted

static func wheel_brake_torque(config: VehicleConfig, wheel: Dictionary, brake_input: float, handbrake_input: float) -> float:
    var is_front := bool(wheel.get("is_front", false))
    var share := config.front_brake_bias if is_front else 1.0 - config.front_brake_bias
    var service_force := config.service_brake_force_n * brake_input * share * 0.5
    var parking_force := 0.0 if is_front else config.handbrake_force_n * handbrake_input * 0.5
    var omega := float(wheel.get("omega", 0.0))
    var speed := float(wheel.get("longitudinal_speed", 0.0))
    var direction := signf(omega)
    if absf(omega) < 0.2:
        direction = signf(speed)
    if is_zero_approx(direction):
        direction = 1.0
    return direction * (service_force + parking_force) * config.wheel_radius
