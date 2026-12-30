class_name ArcadeBodyDynamics
extends RefCounted

func read_state(state: PhysicsDirectBodyState3D) -> Dictionary:
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var right := basis.x.normalized()
    var forward_speed := state.linear_velocity.dot(forward)
    var lateral_speed := state.linear_velocity.dot(right)
    return {
        "basis": basis,
        "up": up,
        "forward": forward,
        "right": right,
        "speed_mps": forward_speed,
        "linear_speed_mps": state.linear_velocity.length(),
        "lateral_speed_mps": lateral_speed,
        "slip_angle_rad": atan2(lateral_speed, maxf(absf(forward_speed), 1.0)),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
    }
