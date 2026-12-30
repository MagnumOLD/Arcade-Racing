class_name VehicleDifferential
extends RefCounted


static func distribute_torque(
    total_drive_torque: float,
    wheel_index: int,
    wheel_states: Array[Dictionary],
    config: VehicleConfig
) -> float:
    var driven_indices: Array[int] = []
    var average_omega := 0.0
    for index in range(wheel_states.size()):
        if bool(wheel_states[index]["is_driven"]):
            driven_indices.append(index)
            average_omega += float(wheel_states[index]["omega"])

    var driven_count := driven_indices.size()
    if driven_count == 0 or not bool(wheel_states[wheel_index]["is_driven"]):
        return 0.0
    var base_torque := total_drive_torque / float(driven_count)
    var locking_strength := clampf(config.differential_locking_strength, 0.0, 1.0)
    if driven_count < 2 or locking_strength <= 0.0:
        return base_torque

    average_omega /= float(driven_count)
    var maximum_delta := 0.0
    for index in driven_indices:
        maximum_delta = maxf(maximum_delta, absf(average_omega - float(wheel_states[index]["omega"])))
    if maximum_delta < 0.001:
        return base_torque

    var bias_sum := 0.0
    var wheel_bias := 0.0
    for index in driven_indices:
        var bias := (average_omega - float(wheel_states[index]["omega"])) / maximum_delta
        bias_sum += bias
        if index == wheel_index:
            wheel_bias = bias
    var centered_bias := wheel_bias - bias_sum / float(driven_count)
    var torque_multiplier := 1.0 + centered_bias * locking_strength * 0.5
    return base_torque * torque_multiplier
