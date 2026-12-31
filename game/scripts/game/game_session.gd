extends Node

var selected_vehicle_id: StringName = &"rx7_fd3s"
var race_started_from_menu: bool = false
var selected_track_scene_path: String = "res://GoldValleyRun/GoldValleyRaceTrack.tscn"


func _ready() -> void:
    _add_key_action("accelerate", [KEY_W, KEY_UP])
    _add_key_action("brake", [KEY_S, KEY_DOWN])
    _add_key_action("steer_left", [KEY_A, KEY_LEFT])
    _add_key_action("steer_right", [KEY_D, KEY_RIGHT])
    _add_key_action("handbrake", [KEY_SPACE])
    _add_key_action("pause", [KEY_ESCAPE])
    _add_key_action("reset_vehicle", [KEY_R])

    _add_joy_axis_action("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
    _add_joy_axis_action("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
    _add_joy_axis_action("steer_left", JOY_AXIS_LEFT_X, -1.0)
    _add_joy_axis_action("steer_right", JOY_AXIS_LEFT_X, 1.0)
    _add_joy_button_action("handbrake", JOY_BUTTON_A)
    _add_joy_button_action("pause", JOY_BUTTON_START)
    _add_joy_button_action("reset_vehicle", JOY_BUTTON_Y)

    if OS.get_cmdline_user_args().has("--arcade-self-test"):
        call_deferred("_run_exported_game_self_test")


func _run_exported_game_self_test() -> void:
    var failures: Array[String] = []
    var cases := [
        {"id": &"rx7_fd3s", "menu_index": 0, "name": "RX-7"},
        {"id": &"challenger_concept", "menu_index": 1, "name": "Challenger"},
    ]

    await get_tree().process_frame
    await get_tree().process_frame

    for vehicle_case in cases:
        if get_tree().current_scene == null or get_tree().current_scene.scene_file_path != "res://game/scenes/main_menu.tscn":
            var menu_error := get_tree().change_scene_to_file("res://game/scenes/main_menu.tscn")
            if menu_error != OK:
                failures.append("Could not load main menu before " + String(vehicle_case["name"]) + " test.")
                break
            await get_tree().process_frame
            await get_tree().process_frame

        var menu := get_tree().current_scene
        var vehicle_select := menu.find_child("VehicleSelect", true, false) as OptionButton
        var start_button := menu.find_child("StartButton", true, false) as Button
        if vehicle_select == null or start_button == null:
            failures.append("Main menu vehicle selector or Start button is missing.")
            break

        vehicle_select.select(int(vehicle_case["menu_index"]))
        start_button.pressed.emit()

        await get_tree().process_frame
        await get_tree().process_frame
        for _frame in range(240):
            await get_tree().physics_frame

        var race := get_tree().current_scene as Node3D
        var vehicle := race.get_node_or_null(String(vehicle_case["id"])) if race != null else null
        var track := race.get_node_or_null("GoldValleyRun") if race != null else null
        if track == null and race != null:
            track = race.get_node_or_null("CTTOUGED_Canyon")
        var start_marker := track.get_node_or_null("Route_Markers/RaceStart") as Marker3D if track != null else null
        var camera_rig := race.get_node_or_null("PlayerChaseCamera") as Node3D if race != null else null
        var chase_camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D if camera_rig != null else null
        var hud := race.get_node_or_null("RaceHUD") as CanvasLayer if race != null else null
        var camera_target_bound: bool = camera_rig != null and camera_rig.get("target") == vehicle
        var hud_bound: bool = hud != null and hud.get("_vehicle") == vehicle
        var vehicle_model_exists: bool = vehicle != null and vehicle.get_node_or_null("VehicleModel") != null
        var wheel_visuals_found: int = int(vehicle.wheel_visuals_found) if vehicle != null else 0

        var telemetry: Dictionary = vehicle.call("get_telemetry") if vehicle != null else {}
        var vehicle_body := vehicle as VehicleController
        var velocity: Vector3 = vehicle_body.linear_velocity if vehicle_body != null else Vector3.ZERO
        var road_body := track.find_child("RoadSurface_StaticBody", true, false) as StaticBody3D if track != null else null
        var road_shape := road_body.find_child("CollisionShape", true, false) as CollisionShape3D if road_body != null else null
        var road_backface_collision := false
        if road_shape != null and road_shape.shape is ConcavePolygonShape3D:
            road_backface_collision = (road_shape.shape as ConcavePolygonShape3D).backface_collision

        var height_error := absf(vehicle.global_position.y - start_marker.global_position.y) if vehicle != null and start_marker != null else INF
        var settled_grounded := bool(telemetry.get("grounded", false))
        var settled_vertical_speed := absf(velocity.y)

        var movement_speed_kmh := 0.0
        if vehicle != null:
            vehicle.input_enabled = false
            vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
            for _frame in range(240):
                await get_tree().physics_frame
            telemetry = vehicle.get_telemetry()
            movement_speed_kmh = float(telemetry.get("speed_kmh", 0.0))
            vehicle.set_controls(0.0, 1.0, 0.0, 1.0)

        var report := {
            "vehicle": vehicle_case["name"],
            "race_scene": race.scene_file_path if race != null else "",
            "track_loaded": track != null,
            "vehicle_spawned": vehicle != null,
            "vehicle_model_exists": vehicle_model_exists,
            "wheel_visuals_found": wheel_visuals_found,
            "camera_exists": chase_camera != null,
            "camera_current": chase_camera != null and chase_camera.current,
            "camera_target_bound": camera_target_bound,
            "hud_exists": hud != null,
            "hud_bound": hud_bound,
            "race_start_y": start_marker.global_position.y if start_marker != null else 0.0,
            "vehicle_y": vehicle.global_position.y if vehicle != null else 0.0,
            "spawn_height_error_m": height_error,
            "vertical_speed_mps": settled_vertical_speed,
            "grounded": settled_grounded,
            "movement_speed_kmh_after_2s": movement_speed_kmh,
            "wheel_contact_details": telemetry.get("wheel_contact_details", []),
            "road_body_found": road_body != null,
            "road_collision_layer": road_body.collision_layer if road_body != null else 0,
            "road_shape_type": road_shape.shape.get_class() if road_shape != null and road_shape.shape != null else "",
            "road_backface_collision": road_backface_collision,
        }
        print("ARCADE_RACING_EXPORTED_RUNTIME_SELF_TEST=" + JSON.stringify(report))

        if vehicle == null or track == null or start_marker == null:
            failures.append(String(vehicle_case["name"]) + " failed to load the actual race scene, track, vehicle, or start marker.")
        if not vehicle_model_exists or wheel_visuals_found != 4:
            failures.append(String(vehicle_case["name"]) + " failed to load its vehicle model or all four named wheel pivots.")
        if chase_camera == null or not chase_camera.current or not camera_target_bound:
            failures.append(String(vehicle_case["name"]) + " failed to create and activate the chase camera bound to the vehicle.")
        if hud == null or not hud_bound:
            failures.append(String(vehicle_case["name"]) + " failed to create the race HUD or bind it to the vehicle.")
        if road_body == null or road_shape == null:
            failures.append(String(vehicle_case["name"]) + " exported race scene is missing the road collision body or shape.")
        if not road_backface_collision:
            failures.append(String(vehicle_case["name"]) + " exported road collision does not have backface_collision enabled.")
        if height_error > 1.5 or not settled_grounded or settled_vertical_speed > 1.5:
            failures.append(String(vehicle_case["name"]) + " fell or failed to settle on the exported road collision.")
        if movement_speed_kmh < 1.0:
            failures.append(String(vehicle_case["name"]) + " did not move under throttle during the runtime test.")

    print("ARCADE_RACING_EXPORTED_RUNTIME_SELF_TEST_RESULT=" + ("FAIL" if not failures.is_empty() else "PASS"))
    for failure in failures:
        push_error(failure)
    get_tree().quit(1 if not failures.is_empty() else 0)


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
