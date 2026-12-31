extends RefCounted

static func get_grip(config: VehicleConfig, drift_amount: float, handbrake: float) -> float:
    var grip := lerpf(config.grip_strength, config.drift_grip_strength, clampf(drift_amount, 0.0, 1.0))
    grip *= lerpf(1.0, 0.58, clampf(handbrake, 0.0, 1.0))
    return maxf(grip * PhysicsRuntimeConfig.surface_grip_multiplier, 0.1)
