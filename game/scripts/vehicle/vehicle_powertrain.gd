class_name VehiclePowertrain
extends RefCounted

const EngineSystem = preload("res://game/scripts/vehicle/vehicle_engine.gd")
const TransmissionSystem = preload("res://game/scripts/vehicle/vehicle_transmission.gd")

var engine = EngineSystem.new()
var transmission = TransmissionSystem.new()


var engine_rpm: float:
    get:
        return engine.rpm


var current_gear: int:
    get:
        return transmission.current_gear


func initialize(config: VehicleConfig) -> void:
    engine.initialize(config)
    transmission.initialize()


func update_reverse_state(throttle_command: float, brake_command: float, forward_speed: float) -> bool:
    return transmission.update_reverse_state(throttle_command, brake_command, forward_speed)


func update(
    config: VehicleConfig,
    delta: float,
    average_driven_wheel_omega: float,
    forward_speed: float,
    throttle_input: float,
    reverse_active: bool
) -> float:
    var input_gear_ratio: float = transmission.get_current_ratio(config, reverse_active)
    engine.update_rpm(
        config,
        delta,
        average_driven_wheel_omega,
        forward_speed,
        throttle_input,
        input_gear_ratio
    )
    var road_wheel_rpm := absf(forward_speed) / maxf(config.wheel_radius, 0.01) * 60.0 / TAU
    var shift_rpm := road_wheel_rpm * absf(input_gear_ratio) * config.final_drive_ratio
    var shift_factor: float = transmission.update_shift_state(
        config,
        delta,
        shift_rpm,
        reverse_active
    )
    var output_gear_ratio: float = transmission.get_current_ratio(config, reverse_active)
    var engine_torque: float = engine.calculate_torque(
        config,
        throttle_input,
        average_driven_wheel_omega
    )
    return engine_torque * output_gear_ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor
