class_name VehicleWheelVisuals
extends RefCounted


static func update_wheels(
    wheel_states: Array[Dictionary],
    steering_angle_rad: float,
    config: VehicleConfig,
    delta: float
) -> void:
    for wheel in wheel_states:
        var steer_pivot := wheel["steer_pivot"] as Node3D
        var spin_pivot := wheel["spin_pivot"] as Node3D
        if bool(wheel["is_front"]):
            steer_pivot.rotation.y = steering_angle_rad
        else:
            steer_pivot.rotation.y = 0.0
        steer_pivot.global_position = wheel["visual_center_world"]
        wheel["spin_angle"] = float(wheel["spin_angle"]) + float(wheel["omega"]) * delta
        var spin_axis := config.wheel_spin_axis.normalized()
        if spin_axis.length_squared() < 0.5:
            spin_axis = Vector3.RIGHT
        spin_pivot.basis = Basis(spin_axis, float(wheel["spin_angle"]))
