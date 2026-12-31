class_name VehicleBodyDynamicsModel
extends RefCounted

func read_motion_state(state: PhysicsDirectBodyState3D) -> Dictionary:
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var right := basis.x.normalized()
    var velocity := state.linear_velocity
    var forward_speed := velocity.dot(forward)
    var lateral_speed := velocity.dot(right)
    var local_angular_velocity := basis.inverse() * state.angular_velocity
    return {
        "basis": basis,
        "up": up,
        "forward": forward,
        "right": right,
        "velocity": velocity,
        "forward_speed_mps": forward_speed,
        "lateral_speed_mps": lateral_speed,
        "linear_speed_mps": velocity.length(),
        "slip_angle_rad": atan2(lateral_speed, maxf(absf(forward_speed), 0.5)),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
        "roll_rate_rad_s": local_angular_velocity.x,
        "pitch_rate_rad_s": local_angular_velocity.z,
        "effective_yaw_inertia_kg_m2": 1.0 / maxf(up.dot(state.inverse_inertia_tensor * up), 0.000001),
    }
