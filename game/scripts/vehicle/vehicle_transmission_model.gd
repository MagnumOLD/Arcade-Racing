class_name VehicleTransmissionModel
extends RefCounted

var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched := false
var _shift_timer := 0.0

func initialize() -> void:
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

func get_current_ratio(config: VehicleConfig, reverse: bool) -> float:
    if reverse:
        return -absf(config.reverse_gear_ratio)
    if config.gear_ratios.is_empty():
        return 1.0
    return config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]

func update_shift(config: VehicleConfig, delta: float, engine_rpm: float, reverse: bool) -> float:
    if not reverse:
        _shift_timer = maxf(0.0, _shift_timer - delta)
        if _shift_timer <= 0.0:
            if engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
                current_gear += 1
                _shift_timer = config.shift_time_s
            elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
                current_gear -= 1
                _shift_timer = config.shift_time_s
    if _shift_timer <= 0.0:
        return 1.0
    var progress := 1.0 - _shift_timer / maxf(config.shift_time_s, 0.001)
    return lerpf(config.shift_torque_retention, 1.0, clampf(progress, 0.0, 1.0))
