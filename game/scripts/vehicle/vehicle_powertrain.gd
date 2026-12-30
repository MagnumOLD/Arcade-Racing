class_name VehiclePowertrain
extends RefCounted

var engine_rpm: float = 900.0
var current_gear: int = 1
var _shift_timer: float = 0.0


func initialize(config: VehicleConfig) -> void:
    engine_rpm = config.idle_rpm
    current_gear = 1
    _shift_timer = 0.0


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

    var engine_torque: float = config.torque_at_rpm(engine_rpm) * throttle_input * config.engine_torque_multiplier
    if throttle_input < 0.05 and absf(average_driven_omega) > 1.0:
        engine_torque -= signf(average_driven_omega) * config.engine_braking_nm
    var shift_factor: float = 0.15 if _shift_timer > 0.0 else 1.0
    ratio = -config.reverse_gear_ratio if reverse_active else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    return engine_torque * ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor
