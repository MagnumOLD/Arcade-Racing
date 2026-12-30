class_name VehicleDifferential
extends RefCounted


static func distribute_torque(
    total_drive_torque: float,
    wheel_index: int,
    wheel_states: Array[Dictionary],
    config: VehicleConfig
) -> float:
    if wheel_index < 0 or wheel_index >= wheel_states.size():
        return 0.0
    var selected_wheel: Dictionary = wheel_states[wheel_index]
    if not bool(selected_wheel["is_driven"]):
        return 0.0

    var front_indices: Array[int] = []
    var rear_indices: Array[int] = []
    var front_omega := 0.0
    var rear_omega := 0.0
    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        if not bool(wheel["is_driven"]):
            continue
        if bool(wheel["is_front"]):
            front_indices.append(index)
            front_omega += float(wheel["omega"])
        else:
            rear_indices.append(index)
            rear_omega += float(wheel["omega"])

    var driven_axle_count := 0
    if not front_indices.is_empty():
        driven_axle_count += 1
        front_omega /= float(front_indices.size())
    if not rear_indices.is_empty():
        driven_axle_count += 1
        rear_omega /= float(rear_indices.size())
    if driven_axle_count == 0:
        return 0.0

    var front_axle_torque := 0.0
    var rear_axle_torque := 0.0
    if driven_axle_count == 1:
        if not front_indices.is_empty():
            front_axle_torque = total_drive_torque
        else:
            rear_axle_torque = total_drive_torque
    else:
        front_axle_torque = total_drive_torque * 0.5
        rear_axle_torque = total_drive_torque * 0.5
        var center_lock := clampf(config.center_differential_locking_strength, 0.0, 1.0)
        var axle_delta := front_omega - rear_omega
        var maximum_axle_delta := absf(axle_delta)
        if maximum_axle_delta > 0.001 and center_lock > 0.0:
            var front_bias := -signf(axle_delta) * center_lock * 0.5
            var rear_bias := signf(axle_delta) * center_lock * 0.5
            front_axle_torque *= 1.0 + front_bias
            rear_axle_torque *= 1.0 + rear_bias

    if bool(selected_wheel["is_front"]):
        return _distribute_axle_torque(
            front_axle_torque,
            wheel_index,
            front_indices,
            wheel_states,
            config.front_differential_locking_strength
        )
    return _distribute_axle_torque(
        rear_axle_torque,
        wheel_index,
        rear_indices,
        wheel_states,
        config.rear_differential_locking_strength
    )


static func _distribute_axle_torque(
    axle_torque: float,
    wheel_index: int,
    axle_indices: Array[int],
    wheel_states: Array[Dictionary],
    locking_strength: float
) -> float:
    if axle_indices.is_empty() or not axle_indices.has(wheel_index):
        return 0.0
    var base_torque := axle_torque / float(axle_indices.size())
    var lock := clampf(locking_strength, 0.0, 1.0)
    if axle_indices.size() < 2 or lock <= 0.0:
        return base_torque

    var average_omega := 0.0
    for index in axle_indices:
        average_omega += float(wheel_states[index]["omega"])
    average_omega /= float(axle_indices.size())

    var maximum_delta := 0.0
    for index in axle_indices:
        maximum_delta = maxf(maximum_delta, absf(average_omega - float(wheel_states[index]["omega"])))
    if maximum_delta < 0.001:
        return base_torque

    # Locking builds progressively with wheel-speed difference instead of
    # applying the maximum torque bias for every non-zero difference.
    var speed_reference := maxf(absf(average_omega), 1.0)
    var lock_response := clampf(maximum_delta / (speed_reference * 0.1), 0.0, 1.0)
    var effective_lock := lock * lock_response

    var bias_sum := 0.0
    var wheel_bias := 0.0
    for index in axle_indices:
        var bias := (average_omega - float(wheel_states[index]["omega"])) / maximum_delta
        bias_sum += bias
        if index == wheel_index:
            wheel_bias = bias
    var centered_bias := wheel_bias - bias_sum / float(axle_indices.size())
    return base_torque * (1.0 + centered_bias * effective_lock * 0.5)
