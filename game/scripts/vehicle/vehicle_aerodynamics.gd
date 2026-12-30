class_name VehicleAerodynamics
extends RefCounted


static func apply_forces(
    state: PhysicsDirectBodyState3D,
    config: VehicleConfig,
    forward: Vector3,
    up: Vector3,
    forward_speed: float
) -> void:
    var speed_squared: float = forward_speed * absf(forward_speed)
    var drag_magnitude: float = 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.drag_coefficient * config.frontal_area_m2 * speed_squared
    state.apply_central_force(-forward * drag_magnitude)
    var downforce_magnitude: float = 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.downforce_coefficient * config.frontal_area_m2 * forward_speed * forward_speed
    state.apply_central_force(-up * downforce_magnitude)
