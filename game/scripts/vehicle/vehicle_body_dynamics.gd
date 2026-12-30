class_name VehicleBodyDynamics
extends RefCounted

var speed_mps: float = 0.0
var slip_angle_rad: float = 0.0
var yaw_rate_rad_s: float = 0.0


func update(
    state: PhysicsDirectBodyState3D,
    handbrake_input: float,
    delta: float
) -> Dictionary:
    var body_basis := state.transform.basis.orthonormalized()
    var up := body_basis.y.normalized()
    var forward := -body_basis.z.normalized()
    var right := body_basis.x.normalized()
    speed_mps = state.linear_velocity.dot(forward)
    slip_angle_rad = atan2(state.linear_velocity.dot(right), maxf(absf(speed_mps), 1.0))
    yaw_rate_rad_s = state.angular_velocity.dot(up)
    var lateral_speed := state.linear_velocity.dot(right)


    return {
        "body_basis": body_basis,
        "up": up,
        "forward": forward,
        "right": right,
        "speed_mps": speed_mps,
        "slip_angle_rad": slip_angle_rad,
        "yaw_rate_rad_s": yaw_rate_rad_s,
        "lateral_speed_mps": lateral_speed,
    }
