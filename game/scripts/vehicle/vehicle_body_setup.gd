class_name VehicleBodySetup
extends RefCounted


static func create_chassis_collision(body: RigidBody3D, config: VehicleConfig) -> void:
    var collision := CollisionShape3D.new()
    collision.name = "ChassisCollision"
    var shape := BoxShape3D.new()
    shape.size = config.collision_size
    collision.shape = shape
    collision.position = config.collision_offset
    body.add_child(collision)


static func apply_config(body: RigidBody3D, config: VehicleConfig) -> void:
    if config == null:
        return
    body.mass = config.mass_kg
    body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    body.center_of_mass = config.center_of_mass_offset
    body.linear_damp = config.linear_damp
    body.angular_damp = config.angular_damp
    var chassis := body.get_node_or_null("ChassisCollision") as CollisionShape3D
    if chassis != null and chassis.shape is BoxShape3D:
        var box := (chassis.shape as BoxShape3D).duplicate() as BoxShape3D
        box.size = config.collision_size
        chassis.shape = box
        chassis.position = config.collision_offset
