class_name VehicleDifferentialModel
extends RefCounted

func distribute_rear_torque(config: VehicleConfig, wheel_states: Array[Dictionary], axle_torque_nm: float) -> Dictionary:
    var left_index := -1
    var right_index := -1
    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        if not bool(wheel.get("is_driven", false)) or bool(wheel.get("is_front", false)):
            continue
        var anchor: Vector3 = wheel.get("anchor_local", Vector3.ZERO)
        if anchor.x < 0.0:
            left_index = index
        else:
            right_index = index
    if left_index < 0 or right_index < 0:
        return {"left_torque_nm": axle_torque_nm * 0.5, "right_torque_nm": axle_torque_nm * 0.5, "left_index": left_index, "right_index": right_index}
    var left_omega := float(wheel_states[left_index].get("omega", 0.0))
    var right_omega := float(wheel_states[right_index].get("omega", 0.0))
    var mean_omega := maxf((absf(left_omega) + absf(right_omega)) * 0.5, 5.0)
    var speed_bias := clampf((right_omega - left_omega) / mean_omega, -1.0, 1.0)
    var lock := clampf(config.rear_differential_locking_strength, 0.0, 1.0)
    var transfer_fraction := speed_bias * lock * 0.25
    var left_torque := axle_torque_nm * (0.5 + transfer_fraction)
    var right_torque := axle_torque_nm - left_torque
    return {"left_torque_nm": left_torque, "right_torque_nm": right_torque, "left_index": left_index, "right_index": right_index}
