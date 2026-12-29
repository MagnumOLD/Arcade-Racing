extends RigidBody3D

@export var prop_kind: StringName = &"sign"
@export var minimum_impact_speed_mps: float = 2.4
@export var impulse_scale: float = 0.95
@export var upward_impulse_scale: float = 0.11

var _has_been_hit: bool = false
var impact_callback_count: int = 0
var last_impact_speed_mps: float = 0.0
var last_impact_normal: Vector3 = Vector3.ZERO
var last_impact_velocity: Vector3 = Vector3.ZERO


func receive_vehicle_impact(
    vehicle: Node,
    impact_normal: Vector3 = Vector3.ZERO,
    incoming_velocity: Vector3 = Vector3.ZERO
) -> void:
    if _has_been_hit or not is_instance_valid(vehicle):
        return
    if not vehicle is RigidBody3D:
        return

    impact_callback_count += 1
    var vehicle_body := vehicle as RigidBody3D
    var toward_prop := global_position - vehicle_body.global_position
    toward_prop.y = 0.0
    var normal := impact_normal.normalized()
    if normal.length_squared() < 0.5:
        normal = _nearest_collision_normal(vehicle_body)
    normal.y = 0.0
    if normal.length_squared() < 0.5:
        normal = toward_prop.normalized()
    if normal.length_squared() < 0.5:
        return
    normal = normal.normalized()
    if toward_prop.length_squared() > 0.0001 and normal.dot(toward_prop) < 0.0:
        normal = -normal

    # A frozen prop can reduce the car's velocity to almost zero before
    # body_entered is delivered; retain the last meaningful incoming speed.
    var impact_velocity := incoming_velocity
    if impact_velocity.length_squared() < 0.0001:
        impact_velocity = vehicle_body.linear_velocity
    var relative_velocity := impact_velocity - linear_velocity
    var impact_speed := absf(relative_velocity.dot(normal))
    last_impact_speed_mps = impact_speed
    last_impact_normal = normal
    last_impact_velocity = impact_velocity
    if impact_speed < minimum_impact_speed_mps:
        return

    _has_been_hit = true
    freeze = false
    sleeping = false

    # Preserve arcade momentum: only ten percent of the incoming normal
    # velocity is lost when the car breaks through the object.
    if impact_velocity.length_squared() > 0.0001:
        var normal_speed := impact_velocity.dot(normal)
        vehicle_body.linear_velocity = impact_velocity - normal * normal_speed * 0.1

    var horizontal_velocity := Vector3(relative_velocity.x, 0.0, relative_velocity.z)
    var away_direction := toward_prop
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


func _nearest_collision_normal(vehicle_body: RigidBody3D) -> Vector3:
    var nearest_normal := Vector3.ZERO
    var nearest_distance_squared := INF
    for child in get_children():
        if not child is CollisionShape3D:
            continue
        var collision_shape := child as CollisionShape3D
        if collision_shape.disabled or not collision_shape.shape is ConvexPolygonShape3D:
            continue
        var points := (collision_shape.shape as ConvexPolygonShape3D).get_points()
        if points.is_empty():
            continue

        var local_center := Vector3.ZERO
        for point in points:
            local_center += point
        local_center /= float(points.size())
        var world_center := global_transform * (collision_shape.position + local_center)
        var distance_squared := world_center.distance_squared_to(vehicle_body.global_position)
        if distance_squared < nearest_distance_squared:
            nearest_distance_squared = distance_squared
            nearest_normal = collision_shape.get_meta("impact_normal", Vector3.ZERO)
    return nearest_normal

