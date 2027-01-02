extends Node

var selected_vehicle_id: StringName = &"rx7_fd3s"
var race_started_from_menu: bool = false
var selected_track_scene_path: String = "res://GoldValleyRun/GoldValleyRaceTrack.tscn"


func _ready() -> void:
    _add_key_action("accelerate", [KEY_W, KEY_UP])
    _add_key_action("reverse", [KEY_S])
    _add_key_action("brake", [KEY_DOWN, KEY_CTRL])
    _add_key_action("steer_left", [KEY_A, KEY_LEFT])
    _add_key_action("steer_right", [KEY_D, KEY_RIGHT])
    _add_key_action("handbrake", [KEY_SPACE])
    _add_key_action("gear_up", [KEY_E])
    _add_key_action("gear_down", [KEY_Q])
    _add_key_action("gear_neutral", [KEY_N])
    _add_key_action("pause", [KEY_ESCAPE])
    _add_key_action("reset_vehicle", [KEY_R])

    _add_joy_axis_action("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
    _add_joy_axis_action("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
    _add_joy_axis_action("steer_left", JOY_AXIS_LEFT_X, -1.0)
    _add_joy_axis_action("steer_right", JOY_AXIS_LEFT_X, 1.0)
    _add_joy_button_action("handbrake", JOY_BUTTON_A)
    _add_joy_button_action("pause", JOY_BUTTON_START)
    _add_joy_button_action("reset_vehicle", JOY_BUTTON_Y)


func _add_key_action(action_name: StringName, key_codes: Array) -> void:
    if not InputMap.has_action(action_name):
        InputMap.add_action(action_name, 0.2)
    for key_code in key_codes:
        var event := InputEventKey.new()
        event.physical_keycode = int(key_code)
        if not InputMap.action_has_event(action_name, event):
            InputMap.action_add_event(action_name, event)


func _add_joy_axis_action(action_name: StringName, axis: int, axis_value: float) -> void:
    if not InputMap.has_action(action_name):
        InputMap.add_action(action_name, 0.2)
    var event := InputEventJoypadMotion.new()
    event.axis = axis
    event.axis_value = axis_value
    if not InputMap.action_has_event(action_name, event):
        InputMap.action_add_event(action_name, event)


func _add_joy_button_action(action_name: StringName, button_index: int) -> void:
    if not InputMap.has_action(action_name):
        InputMap.add_action(action_name, 0.2)
    var event := InputEventJoypadButton.new()
    event.button_index = button_index
    event.pressed = true
    if not InputMap.action_has_event(action_name, event):
        InputMap.action_add_event(action_name, event)
