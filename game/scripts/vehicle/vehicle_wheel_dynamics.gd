class_name VehicleWheelDynamics
extends RefCounted


static func integrate_angular_velocity(
    wheel_omega: float,
    drive_torque: float,
    brake_torque: float,
    tyre_longitudinal_force: float,
    wheel_radius: float,
    wheel_inertia: float,
    longitudinal_speed: float,
    brake_input: float,
    delta: float
) -> float:
    var tyre_reaction_torque := tyre_longitudinal_force * wheel_radius
    var net_wheel_torque := drive_torque - brake_torque - tyre_reaction_torque
    var angular_acceleration := net_wheel_torque / maxf(wheel_inertia, 0.05)
    var next_omega := clampf(wheel_omega + angular_acceleration * delta, -260.0, 260.0)
    var brake_reference_speed := wheel_omega if absf(wheel_omega) > 0.2 else longitudinal_speed
    if brake_torque * brake_reference_speed > 0.0 and next_omega * brake_reference_speed < 0.0:
        next_omega = 0.0
    elif absf(wheel_omega) < 0.2 and absf(longitudinal_speed) < 0.5 and brake_input > 0.1:
        # A brake applied at rest must hold the wheel instead of allowing brake
        # torque or residual drivetrain torque to spin it backwards.
        next_omega = 0.0
    elif absf(next_omega) < 0.25 and absf(longitudinal_speed) < 0.5 and brake_input > 0.1:
        next_omega = 0.0
    return next_omega
