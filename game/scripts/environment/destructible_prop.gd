extends RigidBody3D

@export var prop_kind: StringName = &"sign"


func _ready() -> void:
    contact_monitor = true
    max_contacts_reported = 4
    body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
    if not body is CollisionObject3D:
        return
    if ((body as CollisionObject3D).collision_layer & 4) == 0:
        return

    # Restore gravity after the vehicle's real collision wakes this dynamic body.
    gravity_scale = 1.0
