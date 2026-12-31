class_name VehicleAerodynamicsModel
extends RefCounted

func apply_forces(state: PhysicsDirectBodyState3D, config: VehicleConfig, velocity: Vector3, up: Vector3, grounded_wheels: int) -> Dictionary:
    var air_density := 1.225 * PhysicsRuntimeConfig.air_density_multiplier
    var speed := velocity.length()
    var drag_force_n := 0.0
    if speed > 0.1:
        drag_force_n = 0.5 * air_density * config.drag_coefficient * config.frontal_area_m2 * speed * speed
        state.apply_central_force(-velocity.normalized() * drag_force_n)
    var downforce_n := 0.5 * air_density * config.downforce_coefficient * config.frontal_area_m2 * speed * speed
    if grounded_wheels > 0 and downforce_n > 0.0:
        state.apply_central_force(-up * downforce_n)
    return {"drag_force_n": drag_force_n, "downforce_n": downforce_n}
