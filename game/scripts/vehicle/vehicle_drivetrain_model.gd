class_name VehicleDrivetrainModel
extends RefCounted

var engine_rpm: float = 900.0
var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched := false
var _shift_timer := 0.0

func initialize(config: VehicleConfig) -> void:
    engine_rpm = config.idle_rpm
    current_gear = 1
    is_reversing = false
    _reverse_latched = false
    _shift_timer = 0.0

func update_reverse(throttle: float, brake: float, speed_mps: float) -> bool:
    if throttle > 0.1 or brake <= 0.1:
        _reverse_latched = false
    elif absf(speed_mps) < 1.2:
        _reverse_latched = true
    is_reversing = _reverse_latched
    return is_reversing

func calculate_axle_torque(config: VehicleConfig, delta: float, average_wheel_omega: float, speed_mps: float, throttle: float, reverse: bool) -> float:
    var ratio := -absf(config.reverse_gear_ratio) if reverse else _gear_ratio(config)
    var wheel_rpm := absf(average_wheel_omega) * 60.0 / TAU
    var target_rpm := maxf(config.idle_rpm, wheel_rpm * absf(ratio) * config.final_drive_ratio)
    if absf(speed_mps) < 1.0 and throttle > 0.05:
        target_rpm = maxf(target_rpm, config.idle_rpm + throttle * 2200.0)
    engine_rpm = move_toward(engine_rpm, clampf(target_rpm, config.idle_rpm, config.redline_rpm), delta * config.engine_rpm_response * 1000.0)
    if not reverse:
        _shift_timer = maxf(0.0, _shift_timer - delta)
        if _shift_timer <= 0.0:
            if engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
                current_gear += 1
                _shift_timer = config.shift_time_s
            elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
                current_gear -= 1
                _shift_timer = config.shift_time_s
    var shift_factor := 1.0
    if _shift_timer > 0.0:
        var progress := 1.0 - _shift_timer / maxf(config.shift_time_s, 0.001)
        shift_factor = lerpf(config.shift_torque_retention, 1.0, clampf(progress, 0.0, 1.0))
    var engine_torque := _torque_at_rpm(config, engine_rpm) * throttle * config.engine_torque_multiplier
    if throttle < 0.05 and absf(average_wheel_omega) > 1.0:
        engine_torque -= signf(average_wheel_omega) * config.engine_braking_nm
    return engine_torque * ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor

func _gear_ratio(config: VehicleConfig) -> float:
    if config.gear_ratios.is_empty():
        return 1.0
    return config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]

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
