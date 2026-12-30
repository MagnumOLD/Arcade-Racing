class_name VehiclePhysicsBody
extends RigidBody3D

var controller: Node


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if is_instance_valid(controller):
        controller.call("_integrate_forces", state)
