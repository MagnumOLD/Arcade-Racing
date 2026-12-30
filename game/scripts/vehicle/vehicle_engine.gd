class_name VehicleEngine
extends RefCounted

var rpm: float = 900.0


func initialize(config: VehicleConfig) -> void:
    rpm = config.idle_rpm


func update_rpm(
    config: VehicleConfig,
    delta: float,
    average_driven_wheel_omega: float,
    forward_speed_mps: float,
    throttle_input: float,
    current_gear_ratio: float
) -> void:
    var wheel_rpm: float = absf(average_driven_wheel_omega) * 60.0 / TAU
    var target_rpm: float = maxf(
        config.idle_rpm,
        wheel_rpm * absf(current_gear_ratio) * config.final_drive_ratio
    )
    if absf(forward_speed_mps) < 1.0 and throttle_input > 0.05:
        target_rpm = maxf(target_rpm, config.idle_rpm + throttle_input * 2600.0)
    if throttle_input < 0.05 and absf(forward_speed_mps) < 1.0:
        target_rpm = config.idle_rpm
    rpm = move_toward(
        rpm,
        clampf(target_rpm, config.idle_rpm, config.redline_rpm),
        delta * config.engine_rpm_response * 1000.0
    )


func calculate_torque(
    config: VehicleConfig,
    throttle_input: float,
    average_driven_wheel_omega: float
) -> float:
    var engine_torque: float = _torque_at_rpm(config, rpm) * throttle_input * config.engine_torque_multiplier
    if throttle_input < 0.05 and absf(average_driven_wheel_omega) > 1.0:
        engine_torque -= signf(average_driven_wheel_omega) * config.engine_braking_nm
    return engine_torque


func _torque_at_rpm(config: VehicleConfig, sample_rpm: float) -> float:
    if config.torque_rpm_points.is_empty() or config.torque_nm_points.is_empty():
        return 0.0
    var count: int = mini(config.torque_rpm_points.size(), config.torque_nm_points.size())
    if count == 1:
        return config.torque_nm_points[0]
    var bounded_rpm: float = clampf(sample_rpm, config.torque_rpm_points[0], config.torque_rpm_points[count - 1])
    for index in range(count - 1):
        var low_rpm: float = config.torque_rpm_points[index]
        var high_rpm: float = config.torque_rpm_points[index + 1]
        if bounded_rpm <= high_rpm:
            var blend: float = inverse_lerp(low_rpm, high_rpm, bounded_rpm)
            return lerpf(config.torque_nm_points[index], config.torque_nm_points[index + 1], blend)
    return config.torque_nm_points[count - 1]
