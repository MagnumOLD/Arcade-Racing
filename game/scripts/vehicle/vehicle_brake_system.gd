class_name VehicleBrakeSystem
extends RefCounted


static func calculate_wheel_brake_torque(
    config: VehicleConfig,
    is_front: bool,
    brake_input: float,
    handbrake_input: float,
    wheel_omega: float,
    longitudinal_speed: float
) -> float:
    var axle_brake_share := config.front_brake_bias if is_front else (1.0 - config.front_brake_bias)
    var service_brake_torque := brake_input * config.max_brake_torque_nm * axle_brake_share * 0.5
    var parking_brake_torque := handbrake_input * config.handbrake_torque_nm * 0.5 if not is_front else 0.0
    var brake_direction := signf(wheel_omega)
    if absf(wheel_omega) < 0.2:
        brake_direction = signf(longitudinal_speed)
    if is_zero_approx(brake_direction):
        brake_direction = 1.0
    return brake_direction * (service_brake_torque + parking_brake_torque)
