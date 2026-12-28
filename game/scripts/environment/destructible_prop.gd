extends RigidBody3D

@export var prop_kind: StringName = &"sign"
@export var minimum_impact_speed_mps: float = 3.2
@export var impulse_scale: float = 0.42
@export var upward_impulse_scale: float = 0.075

var _has_been_hit: bool = false


func receive_vehicle_impact(vehicle: Node) -> void:
    if _has_been_hit or not is_instance_valid(vehicle):
        return
    if not vehicle is RigidBody3D:
        return

    var vehicle_body := vehicle as RigidBody3D
    var impact_velocity: Vector3 = vehicle_body.linear_velocity
    var impact_speed := impact_velocity.length()
    var threshold := minimum_impact_speed_mps
    if impact_speed < threshold:
        return

    _has_been_hit = true
    freeze = false
    sleeping = false

    var horizontal_velocity := Vector3(impact_velocity.x, 0.0, impact_velocity.z)
    var away_direction := global_position - vehicle_body.global_position
    away_direction.y = 0.0
    if away_direction.length_squared() < 0.0001:
        away_direction = -horizontal_velocity
    if away_direction.length_squared() < 0.0001:
        away_direction = Vector3.FORWARD

    var direction := away_direction.normalized()
    if horizontal_velocity.length_squared() > 0.0001:
        direction = (direction * 0.65 + horizontal_velocity.normalized() * 0.35).normalized()

    var launch_speed := clampf(impact_speed * impulse_scale, 2.0, 12.0)
    var upward_speed := clampf(impact_speed * upward_impulse_scale, 0.5, 2.2)
    apply_central_impulse(
        direction * mass * launch_speed
        + Vector3.UP * mass * upward_speed
    )

    var spin_axis := direction.cross(Vector3.UP).normalized()
    if spin_axis.length_squared() < 0.001:
        spin_axis = Vector3.RIGHT
    apply_torque_impulse(spin_axis * mass * clampf(impact_speed * 0.16, 1.0, 7.0))
