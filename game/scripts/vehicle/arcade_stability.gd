extends RefCounted

static func get_assist_strength(config: VehicleConfig, drift_amount: float) -> float:
    return lerpf(
        config.stability_strength,
        config.drift_stability_strength,
        clampf(drift_amount, 0.0, 1.0)
    )
