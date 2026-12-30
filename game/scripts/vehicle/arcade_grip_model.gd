class_name ArcadeGripModel
extends RefCounted

static func evaluate(wheel: Dictionary, config: VehicleConfig, handbrake_input: float) -> Dictionary:
    var normal_load := float(wheel.get("normal_load", 0.0))
    if not bool(wheel.get("contact", false)) or normal_load <= 1.0:
        return {"longitudinal_force": 0.0, "lateral_force": 0.0, "slip_angle": 0.0, "long_slip_ratio": 0.0, "grip_usage": 0.0, "surface_friction": 1.0}
    var collider := wheel.get("collider") as Node
    var surface_friction := 1.0
    if collider != null and collider.has_meta("surface_friction"):
        surface_friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)
    var is_front := bool(wheel.get("is_front", false))
    var axle_grip := config.front_grip if is_front else config.rear_grip
    var drift_retention := config.front_drift_retention if is_front else config.rear_drift_retention
    if not is_front:
        axle_grip = lerpf(axle_grip, axle_grip * config.handbrake_grip_multiplier, handbrake_input)
    var capacity := maxf(normal_load * axle_grip * surface_friction * PhysicsRuntimeConfig.surface_grip_multiplier, 1.0)
    var longitudinal_speed := float(wheel.get("longitudinal_speed", 0.0))
    var lateral_speed := float(wheel.get("lateral_speed", 0.0))
    var wheel_omega := float(wheel.get("omega", 0.0))
    var slip_speed := wheel_omega * maxf(config.wheel_radius, 0.05) - longitudinal_speed
    var long_slip_ratio := slip_speed / maxf(absf(longitudinal_speed), 2.0)
    var longitudinal_force := tanh(slip_speed * config.longitudinal_response) * capacity
    var slip_angle := atan2(lateral_speed, maxf(absf(longitudinal_speed), 2.0))
    var slip_abs := absf(slip_angle)
    var start_angle := deg_to_rad(maxf(config.drift_start_angle_deg, 1.0))
    var full_angle := deg_to_rad(maxf(config.drift_full_angle_deg, config.drift_start_angle_deg + 1.0))
    var peak_response := maxf(tanh(start_angle * config.lateral_response), 0.001)
    var lateral_shape := clampf(tanh(slip_abs * config.lateral_response) / peak_response, 0.0, 1.0)
    var drift_progress := smoothstep(start_angle, full_angle, slip_abs)
    var retention := lerpf(1.0, clampf(drift_retention, 0.1, 1.0), drift_progress)
    var lateral_force := -signf(lateral_speed) * capacity * lateral_shape * retention
    var combined_usage := sqrt(pow(longitudinal_force / capacity, 2.0) + pow(lateral_force / capacity, 2.0))
    if combined_usage > 1.0:
        var scale := 1.0 / combined_usage
        longitudinal_force *= scale
        lateral_force *= scale
    return {
        "longitudinal_force": longitudinal_force,
        "lateral_force": lateral_force,
        "slip_angle": slip_angle,
        "long_slip_ratio": long_slip_ratio,
        "grip_usage": minf(combined_usage, 1.0),
        "surface_friction": surface_friction,
    }
