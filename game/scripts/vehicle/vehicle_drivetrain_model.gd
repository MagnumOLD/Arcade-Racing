class_name VehicleDrivetrainModel
extends RefCounted

const EngineModel = preload("res://game/scripts/vehicle/vehicle_engine_model.gd")
const TransmissionModel = preload("res://game/scripts/vehicle/vehicle_transmission_model.gd")

var engine = EngineModel.new()
var transmission = TransmissionModel.new()

var engine_rpm: float:
    get:
        return engine.engine_rpm

var current_gear: int:
    get:
        return transmission.current_gear

var is_reversing: bool:
    get:
        return transmission.is_reversing

func initialize(config: VehicleConfig) -> void:
    engine.initialize(config)
    transmission.initialize()

func update_reverse(throttle: float, brake: float, speed_mps: float) -> bool:
    return transmission.update_reverse(throttle, brake, speed_mps)

func calculate_axle_torque(config: VehicleConfig, delta: float, average_wheel_omega: float, speed_mps: float, throttle: float, reverse: bool) -> float:
    var ratio := transmission.get_current_ratio(config, reverse)
    engine.update_rpm(config, delta, average_wheel_omega, speed_mps, ratio, throttle)
    var shift_factor := transmission.update_shift(config, delta, engine.engine_rpm, reverse)
    var crank_torque := engine.calculate_torque(config, throttle, average_wheel_omega)
    return crank_torque * ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor
