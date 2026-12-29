extends RigidBody3D

@export var prop_kind: StringName = &"sign"


func _integrate_forces(_state: PhysicsDirectBodyState3D) -> void:
    # A sleeping dynamic body is kept in place without gravity.
    # The physics engine wakes it on collision; gravity resumes on that step.
    if is_zero_approx(gravity_scale) and not sleeping:
        gravity_scale = 1.0
