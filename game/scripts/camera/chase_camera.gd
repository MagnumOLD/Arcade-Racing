extends Node3D

@export var follow_distance: float = 5.8
@export var follow_height: float = 2.2
@export var look_ahead_distance: float = 4.0
@export var follow_smoothing: float = 8.0
@export var base_fov: float = 70.0
@export var maximum_fov: float = 76.0

var target: VehicleController
var camera: Camera3D


func _ready() -> void:
    camera = Camera3D.new()
    camera.name = "ChaseCamera"
    camera.current = true
    camera.fov = base_fov
    camera.near = 0.08
    camera.far = 1800.0
    add_child(camera)


func _process(delta: float) -> void:
    if target == null or not is_instance_valid(target) or camera == null:
        return

    var target_basis := target.global_transform.basis.orthonormalized()
    var forward := -target_basis.z.normalized()
    var desired_position := target.global_position - forward * follow_distance + Vector3.UP * follow_height
    var look_position := target.global_position + Vector3.UP * 0.85 + forward * look_ahead_distance

    var weight: float = 1.0 - exp(-follow_smoothing * delta)
    global_position = global_position.lerp(desired_position, weight)
    camera.look_at(look_position, Vector3.UP)

    var speed_factor: float = clampf(absf(target.speed_mps) / 75.0, 0.0, 1.0)
    camera.fov = lerpf(base_fov, maximum_fov, speed_factor)

    var space := get_world_3d().direct_space_state
    var query := PhysicsRayQueryParameters3D.create(
        target.global_position + Vector3.UP * 0.9,
        global_position,
        3,
        [target.get_rid()]
    )
    var hit := space.intersect_ray(query)
    if not hit.is_empty():
        var hit_position: Vector3 = hit["position"]
        var hit_normal: Vector3 = hit["normal"]
        global_position = hit_position + hit_normal * 0.25
