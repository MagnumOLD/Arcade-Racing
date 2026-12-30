class_name VehicleTireSystem
extends RefCounted

const ArcadeTireModel = preload("res://game/scripts/vehicle/arcade_tire_model.gd")


static func evaluate(
    wheel: Dictionary,
    config: VehicleConfig,
    axle_grip_multiplier: float,
    handbrake_input: float,
    drift_state: float
) -> Dictionary:
    var surface_friction := 1.0
    var collider := wheel.get("collider") as Node
    if collider != null and collider.has_meta("surface_friction"):
        surface_friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)

    var result := {
        "surface_friction": surface_friction,
        "longitudinal_force": 0.0,
        "lateral_force": 0.0,
        "long_slip_ratio": 0.0,
        "slip_angle": 0.0,
    }
    var normal_load := float(wheel["normal_load"])
    if not bool(wheel["contact"]) or normal_load <= 1.0:
        return result

    var tyre: Dictionary = ArcadeTireModel.evaluate(
        float(wheel["longitudinal_speed"]),
        float(wheel["lateral_speed"]),
        float(wheel["omega"]),
        config.wheel_radius,
        normal_load,
        config.mass_kg,
        surface_friction,
        config.tire_static_friction,
        config.tire_sliding_friction,
        config.tire_peak_slip_angle_rad,
        config.tire_slide_angle_rad,
        bool(wheel["is_front"]),
        handbrake_input,
        drift_state,
        axle_grip_multiplier,
        PhysicsRuntimeConfig.surface_grip_multiplier,
        config.tire_high_slip_lateral_grip_ratio
    )
    result["longitudinal_force"] = float(tyre["longitudinal_force"])
    result["lateral_force"] = float(tyre["lateral_force"])
    result["long_slip_ratio"] = float(tyre["long_slip_ratio"])
    result["slip_angle"] = float(tyre["slip_angle"])
    return result
