class_name VehicleAerodynamics
extends RefCounted


static func apply_forces(
    state: PhysicsDirectBodyState3D,
    config: VehicleConfig,
    forward: Vector3,
    up: Vector3,
    forward_speed: float
) -> void:
    var velocity := state.linear_velocity
    var speed_squared := velocity.length_squared()
    if speed_squared > 0.0001:
        var drag_magnitude := 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.drag_coefficient * config.frontal_area_m2 * speed_squared
        state.apply_central_force(-velocity.normalized() * drag_magnitude)
    var downforce_magnitude := 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.downforce_coefficient * config.frontal_area_m2 * speed_squared
    state.apply_central_force(-up * downforce_magnitude)
