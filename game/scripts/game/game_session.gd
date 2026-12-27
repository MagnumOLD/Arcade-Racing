extends Node

var selected_vehicle_id: StringName = &"rx7_fd3s"
var race_started_from_menu: bool = false

func _ready() -> void:
    _add_key_action("accelerate", [KEY_W, KEY_UP])
    _add_key_action("brake", [KEY_S, KEY_DOWN])
    _add_key_action("steer_left", [KEY_A, KEY_LEFT])
    _add_key_action("steer_right", [KEY_D, KEY_RIGHT])
    _add_key_action("handbrake", [KEY_SPACE])
    _add_key_action("pause", [KEY_ESCAPE])
    _add_key_action("reset_vehicle", [KEY_R])


func _add_key_action(action_name: StringName, key_codes: Array) -> void:
    if not InputMap.has_action(action_name):
        InputMap.add_action(action_name, 0.2)
    for key_code in key_codes:
        var event := InputEventKey.new()
        event.physical_keycode = int(key_code)
        if not InputMap.action_has_event(action_name, event):
            InputMap.action_add_event(action_name, event)
