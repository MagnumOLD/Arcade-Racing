extends RigidBody3D

@export var prop_kind: StringName = &"sign"


func on_vehicle_collision() -> void:
    # Let the native solver handle the impact; only restore gravity for the fall.
    gravity_scale = 1.0
    sleeping = false
