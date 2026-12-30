class_name VehiclePowertrain
extends RefCounted

var engine_rpm: float = 900.0
var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched: bool = false
var _shift_timer: float = 0.0


func initialize(config: VehicleConfig) -> void:
    engine_rpm = config.idle_rpm
    current_gear = 1
    is_reversing = false
    _reverse_latched = false
    _shift_timer = 0.0


func update_reverse_state(throttle_command: float, brake_command: float, forward_speed: float) -> bool:
    if throttle_command > 0.1 or brake_command <= 0.1:
        _reverse_latched = false
    elif absf(forward_speed) < 1.2:
        _reverse_latched = true
    is_reversing = _reverse_latched
    return is_reversing


func update(
    config: VehicleConfig,
    dt: float,
    average_driven_omega: float,
    forward_speed: float,
    throttle_input: float,
    reverse_active: bool
) -> float:
    var ratio: float = config.reverse_gear_ratio if reverse_active else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    var wheel_rpm: float = absf(average_driven_omega) * 60.0 / TAU
    var target_rpm: float = maxf(config.idle_rpm, wheel_rpm * absf(ratio) * config.final_drive_ratio)
    if absf(forward_speed) < 1.0 and throttle_input > 0.05:
        target_rpm = maxf(target_rpm, config.idle_rpm + throttle_input * 2600.0)
    if throttle_input < 0.05 and absf(forward_speed) < 1.0:
        target_rpm = config.idle_rpm
    engine_rpm = move_toward(
        engine_rpm,
        clampf(target_rpm, config.idle_rpm, config.redline_rpm),
        dt * config.engine_rpm_response * 1000.0
    )

    if not reverse_active:
        if _shift_timer > 0.0:
            _shift_timer = maxf(0.0, _shift_timer - dt)
        elif engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
            current_gear += 1
            _shift_timer = config.shift_time_s
        elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
            current_gear -= 1
            _shift_timer = config.shift_time_s

    var engine_torque: float = _torque_at_rpm(config, engine_rpm) * throttle_input * config.engine_torque_multiplier
    if throttle_input < 0.05 and absf(average_driven_omega) > 1.0:
        engine_torque -= signf(average_driven_omega) * config.engine_braking_nm
    var shift_factor: float = 0.15 if _shift_timer > 0.0 else 1.0
    ratio = -config.reverse_gear_ratio if reverse_active else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    return engine_torque * ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor


func _torque_at_rpm(config: VehicleConfig, rpm: float) -> float:
    if config.torque_rpm_points.is_empty() or config.torque_nm_points.is_empty():
        return 0.0
    var count: int = mini(config.torque_rpm_points.size(), config.torque_nm_points.size())
    if count == 1:
        return config.torque_nm_points[0]
    var sample_rpm: float = clampf(rpm, config.torque_rpm_points[0], config.torque_rpm_points[count - 1])
    for index in range(count - 1):
        var low_rpm: float = config.torque_rpm_points[index]
        var high_rpm: float = config.torque_rpm_points[index + 1]
        if sample_rpm <= high_rpm:
            var blend: float = inverse_lerp(low_rpm, high_rpm, sample_rpm)
            return lerpf(config.torque_nm_points[index], config.torque_nm_points[index + 1], blend)
    return config.torque_nm_points[count - 1]
