extends RigidBody3D

@export var prop_kind: StringName = &"sign"
@export var minimum_impact_speed_mps: float = 2.4
@export var impulse_scale: float = 0.95
@export var upward_impulse_scale: float = 0.11

var _has_been_hit: bool = false
var _impact_sensor: Area3D


func configure_impact_sensor(sensor: Area3D) -> void:
    _impact_sensor = sensor
    _impact_sensor.body_shape_entered.connect(
        Callable(self, "_on_impact_sensor_body_shape_entered")
    )


func _on_impact_sensor_body_shape_entered(
    _body_rid: RID,
    body: Node3D,
    _body_shape_index: int,
    local_shape_index: int
) -> void:
    if _has_been_hit or not is_instance_valid(body) or not body is RigidBody3D:
        return
    if _impact_sensor == null:
        return

    var owner_id := _impact_sensor.shape_find_owner(local_shape_index)
    if owner_id < 0:
        return
    var shape_owner := _impact_sensor.shape_owner_get_owner(owner_id)
    var collision_shape := shape_owner as CollisionShape3D
    if collision_shape == null:
        return

    var impact_normal: Vector3 = collision_shape.get_meta("impact_normal", Vector3.ZERO)
    receive_vehicle_impact(body, impact_normal)


func receive_vehicle_impact(vehicle: Node, impact_normal: Vector3 = Vector3.ZERO) -> void:
    if _has_been_hit or not is_instance_valid(vehicle):
        return
    if not vehicle is RigidBody3D:
        return

    var vehicle_body := vehicle as RigidBody3D
    var relative_velocity := vehicle_body.linear_velocity - linear_velocity
    var normal := impact_normal.normalized()
    if normal.length_squared() < 0.5:
        normal = global_position - vehicle_body.global_position
        normal.y = 0.0
        normal = normal.normalized()
    if normal.length_squared() < 0.5:
        return

    # Only the velocity component directed into the contacted surface counts.
    # Tangential scraping must not make a sign or fence section disappear.
    var impact_speed := absf(relative_velocity.dot(normal))
    if impact_speed < minimum_impact_speed_mps:
        return

    _has_been_hit = true
    if _impact_sensor != null:
        _impact_sensor.monitoring = false
    freeze = false
    sleeping = false

    var horizontal_velocity := Vector3(relative_velocity.x, 0.0, relative_velocity.z)
    var away_direction := global_position - vehicle_body.global_position
    away_direction.y = 0.0

    var horizontal_normal := Vector3(normal.x, 0.0, normal.z)
    if horizontal_normal.length_squared() > 0.0001:
        if away_direction.length_squared() > 0.0001 and horizontal_normal.dot(away_direction) < 0.0:
            horizontal_normal = -horizontal_normal
        away_direction = horizontal_normal

    if away_direction.length_squared() < 0.0001:
        away_direction = -horizontal_velocity
    if away_direction.length_squared() < 0.0001:
        away_direction = Vector3.FORWARD

    var direction := away_direction.normalized()
    if horizontal_velocity.length_squared() > 0.0001:
        direction = (direction * 0.65 + horizontal_velocity.normalized() * 0.35).normalized()

    var launch_speed := clampf(impact_speed * impulse_scale, 2.5, 16.0)
    var upward_speed := clampf(impact_speed * upward_impulse_scale, 0.65, 3.0)
    linear_velocity = direction * launch_speed + Vector3.UP * upward_speed

    var spin_axis := direction.cross(Vector3.UP).normalized()
    if spin_axis.length_squared() < 0.001:
        spin_axis = Vector3.RIGHT
    angular_velocity = spin_axis * clampf(impact_speed * 0.26, 1.5, 9.0)
