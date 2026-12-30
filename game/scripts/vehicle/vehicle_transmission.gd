class_name VehicleTransmission
extends RefCounted

var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched: bool = false
var _shift_timer: float = 0.0


func initialize() -> void:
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


func get_current_ratio(config: VehicleConfig, reverse_active: bool) -> float:
    if reverse_active:
        return config.reverse_gear_ratio
    var gear_index := clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)
    return config.gear_ratios[gear_index]


func update_shift_state(config: VehicleConfig, delta: float, engine_rpm: float, reverse_active: bool) -> float:
    if not reverse_active:
        if _shift_timer > 0.0:
            _shift_timer = maxf(0.0, _shift_timer - delta)
        elif engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
            current_gear += 1
            _shift_timer = config.shift_time_s
        elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
            current_gear -= 1
            _shift_timer = config.shift_time_s
    if _shift_timer <= 0.0:
        return 1.0
    var shift_progress := 1.0 - _shift_timer / maxf(config.shift_time_s, 0.001)
    return lerpf(config.shift_torque_retention, 1.0, clampf(shift_progress, 0.0, 1.0))
