class_name VehicleDifferential
extends RefCounted


static func distribute_torque(total_drive_torque: float, is_driven_wheel: bool, driven_wheel_count: int) -> float:
    if not is_driven_wheel:
        return 0.0
    return total_drive_torque / maxf(float(driven_wheel_count), 1.0)
