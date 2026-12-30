class_name VehiclePlayerInput
extends RefCounted


static func read_controls() -> Dictionary:
    return {
        "throttle": Input.get_action_strength("accelerate"),
        "brake": Input.get_action_strength("brake"),
        "steering": Input.get_axis("steer_left", "steer_right"),
        "handbrake": Input.get_action_strength("handbrake"),
    }
