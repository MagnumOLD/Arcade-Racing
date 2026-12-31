class_name VehicleEngineModel
extends RefCounted

var engine_rpm: float = 900.0

func initialize(config: VehicleConfig) -> void:
    engine_rpm = config.idle_rpm

func update_rpm(config: VehicleConfig, delta: float, average_wheel_omega: float, speed_mps: float, gear_ratio: float, throttle: float) -> void:
    var wheel_rpm := absf(average_wheel_omega) * 60.0 / TAU
    var target_rpm := maxf(config.idle_rpm, wheel_rpm * absf(gear_ratio) * config.final_drive_ratio)
    if absf(speed_mps) < 1.0 and throttle > 0.05:
        target_rpm = maxf(target_rpm, config.idle_rpm + throttle * 2200.0)
    engine_rpm = move_toward(engine_rpm, clampf(target_rpm, config.idle_rpm, config.redline_rpm), delta * config.engine_rpm_response * 1000.0)

func calculate_torque(config: VehicleConfig, throttle: float, average_wheel_omega: float) -> float:
    var torque := _torque_at_rpm(config, engine_rpm) * clampf(throttle, 0.0, 1.0) * config.engine_torque_multiplier
    if throttle < 0.05 and absf(average_wheel_omega) > 1.0:
        torque -= signf(average_wheel_omega) * config.engine_braking_nm
    return torque

func _torque_at_rpm(config: VehicleConfig, rpm: float) -> float:
    var count := mini(config.torque_rpm_points.size(), config.torque_nm_points.size())
    if count <= 0:
        return 0.0
    if count == 1:
        return config.torque_nm_points[0]
    var bounded := clampf(rpm, config.torque_rpm_points[0], config.torque_rpm_points[count - 1])
    for index in range(count - 1):
        if bounded <= config.torque_rpm_points[index + 1]:
            return lerpf(config.torque_nm_points[index], config.torque_nm_points[index + 1], inverse_lerp(config.torque_rpm_points[index], config.torque_rpm_points[index + 1], bounded))
    return config.torque_nm_points[count - 1]
