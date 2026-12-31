class_name VehicleBrakingModel
extends RefCounted

func calculate_wheel_brake_torque(config: VehicleConfig, wheel: Dictionary, brake_input: float, handbrake_input: float) -> float:
    var is_front := bool(wheel.get("is_front", false))
    var service_share := config.front_brake_bias if is_front else (1.0 - config.front_brake_bias)
    var service_torque := config.max_brake_torque_nm * clampf(brake_input, 0.0, 1.0) * service_share * 0.5
    var handbrake_torque := 0.0
    if not is_front:
        handbrake_torque = config.handbrake_torque_nm * clampf(handbrake_input, 0.0, 1.0) * 0.5
    return service_torque + handbrake_torque

func wheel_brake_direction(omega: float, longitudinal_speed: float) -> float:
    if absf(omega) > 0.5:
        return signf(omega)
    return signf(longitudinal_speed)
