extends RigidBody3D

@export var prop_kind: StringName = &"sign"


func on_vehicle_collision() -> void:
    # The prop is not grounded until the vehicle hits it, avoiding embedded support geometry.
    collision_mask = 5
    gravity_scale = 1.0
    sleeping = false
