extends Node

@export_file("*.tscn") var race_scene_path: String = "res://game/scenes/race.tscn"
@export var expected_track_node_name: String = "CTTOUGED_Canyon"
@export var validate_canyon_route_surface: bool = true


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    call_deferred("_run_test")


func _run_test() -> void:
    var failures: Array[String] = []
    _validate_input_actions(failures)
    if validate_canyon_route_surface:
        var route_report: Dictionary = await _validate_route_surface()
        print("ARCADE_RACING_ROUTE_SURFACE=" + JSON.stringify(route_report))
        if int(route_report.get("hit_count", 0)) != int(route_report.get("marker_count", -1)):
            failures.append("Not every ordered catseye marker has road collision beneath it.")
        if not bool(route_report.get("direction_matches_centerline_endpoints", false)):
            failures.append("RaceStart/RaceFinish do not match the reversed route centerline endpoints.")
    var reports: Array[Dictionary] = []
    var vehicle_cases := [
        { "id": &"rx7_fd3s", "name": "RX-7" },
        { "id": &"challenger_concept", "name": "Challenger" },
    ]

    for vehicle_case in vehicle_cases:
        var report: Dictionary = await _run_vehicle_case(
            vehicle_case["id"],
            String(vehicle_case["name"])
        )
        reports.append(report)
        _validate_vehicle_case(report, failures)

    print("ARCADE_RACING_GAMEPLAY_STARTUP=" + JSON.stringify(reports))
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        get_tree().quit(1)
    else:
        print("ARCADE_RACING_GAMEPLAY_STARTUP_PASS")
        get_tree().quit(0)


func _validate_route_surface() -> Dictionary:
    var audit_text := FileAccess.get_file_as_string("res://reports/canyon-route-json-audit.json")
    var audit = JSON.parse_string(audit_text)
    if not audit is Dictionary:
        return { "error": "Canyon route audit JSON could not be loaded." }

    var placements: Array = audit.get("route_placements", [])
    var catseye_markers: Array[Dictionary] = []
    for placement in placements:
        if placement is Dictionary and String(placement.get("shapeName", "")).to_upper().contains("CATSEYEORANGE"):
            catseye_markers.append(placement)
    var path_order: Array = audit.get("route_spawn_points", {}).get("catseye_path_order", [])
    if catseye_markers.is_empty() or path_order.size() != catseye_markers.size():
        return { "error": "Ordered catseye marker chain is incomplete." }

    var track_scene := load("res://CTTOUGED_candidate.tscn") as PackedScene
    if track_scene == null:
        return { "error": "Canyon candidate scene could not be loaded." }
    var track := track_scene.instantiate() as Node3D
    for preview_name in ["Preview_Camera", "Preview_Sun", "Preview_Environment"]:
        var preview_node := track.get_node_or_null(preview_name)
        if preview_node != null:
            track.remove_child(preview_node)
            preview_node.free()
    add_child(track)
    await get_tree().process_frame
    await get_tree().physics_frame

    var route_spawn_points: Dictionary = audit.get("route_spawn_points", {})
    var start_data: Dictionary = route_spawn_points.get("start", {})
    var finish_data: Dictionary = route_spawn_points.get("finish", {})
    var start_marker := track.get_node_or_null("Route_Markers/RaceStart") as Marker3D
    var finish_marker := track.get_node_or_null("Route_Markers/RaceFinish") as Marker3D
    var direction_matches_centerline_endpoints := false
    var route_endpoint_order_matches := false
    var start_alignment_m := INF
    var finish_alignment_m := INF
    var expected_start: Array = start_data.get("godot_position", [])
    var expected_finish: Array = finish_data.get("godot_position", [])
    if expected_start.size() == 3 and expected_finish.size() == 3 and start_marker != null and finish_marker != null:
        var expected_start_position := Vector3(float(expected_start[0]), float(expected_start[1]), float(expected_start[2]))
        var expected_finish_position := Vector3(float(expected_finish[0]), float(expected_finish[1]), float(expected_finish[2]))
        start_alignment_m = start_marker.global_position.distance_to(expected_start_position)
        finish_alignment_m = finish_marker.global_position.distance_to(expected_finish_position)
        if path_order.size() == catseye_markers.size():
            var first_marker_index := int(path_order.front())
            var last_marker_index := int(path_order.back())
            var start_anchor: Array = start_data.get("anchor_catseye_source", [])
            var finish_anchor: Array = finish_data.get("anchor_catseye_source", [])
            if first_marker_index >= 0 and first_marker_index < catseye_markers.size() and last_marker_index >= 0 and last_marker_index < catseye_markers.size() and start_anchor.size() == 3 and finish_anchor.size() == 3:
                var first_source: Array = catseye_markers[first_marker_index].get("position", [])
                var last_source: Array = catseye_markers[last_marker_index].get("position", [])
                if first_source.size() == 3 and last_source.size() == 3:
                    route_endpoint_order_matches = (
                        Vector3(float(first_source[0]), float(first_source[1]), float(first_source[2])).distance_to(Vector3(float(start_anchor[0]), float(start_anchor[1]), float(start_anchor[2]))) <= 0.01
                        and Vector3(float(last_source[0]), float(last_source[1]), float(last_source[2])).distance_to(Vector3(float(finish_anchor[0]), float(finish_anchor[1]), float(finish_anchor[2]))) <= 0.01
                    )
        direction_matches_centerline_endpoints = start_alignment_m <= 0.01 and finish_alignment_m <= 0.01 and route_endpoint_order_matches
    var space := track.get_world_3d().direct_space_state
    var hit_count := 0
    var misses: Array[int] = []
    var maximum_spacing := 0.0
    var previous_position := Vector3.ZERO
    for order_index in range(path_order.size()):
        var marker_index := int(path_order[order_index])
        if marker_index < 0 or marker_index >= catseye_markers.size():
            misses.append(order_index)
            continue
        var source_position: Array = catseye_markers[marker_index].get("position", [])
        if source_position.size() != 3:
            misses.append(order_index)
            continue
        var point := Vector3(float(source_position[0]), float(source_position[2]), -float(source_position[1]))
        if order_index > 0:
            maximum_spacing = maxf(maximum_spacing, previous_position.distance_to(point))
        previous_position = point

        var found_surface := false
        for offset in [Vector3.ZERO, Vector3(3.0, 0.0, 0.0), Vector3(-3.0, 0.0, 0.0), Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, -3.0)]:
            var query := PhysicsRayQueryParameters3D.create(
                point + offset + Vector3.UP * 15.0,
                point + offset - Vector3.UP * 15.0,
                1
            )
            query.hit_back_faces = true
            var hit := space.intersect_ray(query)
            if not hit.is_empty() and absf((hit["position"] as Vector3).y - point.y) <= 12.0:
                found_surface = true
                break
        if found_surface:
            hit_count += 1
        else:
            misses.append(order_index)

    track.queue_free()
    await get_tree().process_frame
    return {
        "marker_count": path_order.size(),
        "direction_matches_centerline_endpoints": direction_matches_centerline_endpoints,
        "route_endpoint_order_matches": route_endpoint_order_matches,
        "start_alignment_m": start_alignment_m,
        "finish_alignment_m": finish_alignment_m,
        "hit_count": hit_count,
        "miss_count": misses.size(),
        "missed_order_indices": misses,
        "maximum_ordered_marker_spacing_m": maximum_spacing,
    }


func _run_vehicle_case(vehicle_id: StringName, label: String) -> Dictionary:
    GameSession.selected_vehicle_id = vehicle_id
    var race_scene := load(race_scene_path) as PackedScene
    if race_scene == null:
        return { "vehicle": label, "error": "Race scene failed to load." }

    var race := race_scene.instantiate() as Node3D
    add_child(race)
    await get_tree().process_frame

    var vehicle := race.get_node_or_null(String(vehicle_id)) as VehicleController
    var camera := race.get_node_or_null("PlayerChaseCamera/ChaseCamera") as Camera3D
    var hud := race.get_node_or_null("RaceHUD") as CanvasLayer
    var track := race.get_node_or_null(expected_track_node_name)
    var audio_player := race.get_node_or_null(
        String(vehicle_id) + "/PhysicsBody/VehicleAudio/ProceduralVehicleAudio"
    ) as AudioStreamPlayer3D

    race.call("_pause_race")
    var pause_layer := race.get_node_or_null("PauseOverlay") as CanvasLayer
    var pause_overlay_created := pause_layer != null
    var pause_tree_paused := get_tree().paused
    var pause_resume_button := pause_layer != null and pause_layer.find_child("ResumeButton", true, false) != null
    var pause_restart_button := pause_layer != null and pause_layer.find_child("RestartButton", true, false) != null
    var pause_menu_button := pause_layer != null and pause_layer.find_child("MenuButton", true, false) != null
    race.call("_resume_race")
    await get_tree().process_frame
    var pause_resumed := not get_tree().paused and race.get_node_or_null("PauseOverlay") == null

    if vehicle != null:
        vehicle.input_enabled = false
    for _frame in range(240):
        await get_tree().physics_frame
    var settled := vehicle.get_telemetry() if vehicle != null else {}
    var start_marker := track.get_node_or_null("Route_Markers/RaceStart") as Marker3D if track != null else null
    var settled_velocity: Vector3 = settled.get("linear_velocity", Vector3.ZERO)
    var spawn_height_error := absf(vehicle.physics_body.global_position.y - start_marker.global_position.y) if vehicle != null and start_marker != null else INF
    var settled_vertical_speed := absf(settled_velocity.y)
    if vehicle != null:
        vehicle.set_controls(0.4, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await get_tree().physics_frame
    var driving := vehicle.get_telemetry() if vehicle != null else {}
    var camera_distance_m := camera.global_position.distance_to(vehicle.physics_body.global_position) if camera != null and vehicle != null else INF

    var finish_marker := track.get_node_or_null("Route_Markers/RaceFinish") as Marker3D if track != null else null
    if vehicle != null and finish_marker != null:
        vehicle.input_enabled = true
        vehicle.physics_body.linear_velocity = Vector3.ZERO
        vehicle.physics_body.angular_velocity = Vector3.ZERO
        vehicle.physics_body.global_position = finish_marker.global_position
        vehicle.physics_body.reset_physics_interpolation()
        for _frame in range(4):
            await get_tree().physics_frame
    var finish_reached := bool(race.call("is_race_finished"))
    var finish_time_seconds := float(race.call("get_elapsed_race_seconds"))
    await get_tree().process_frame
    await get_tree().process_frame
    var finish_time_after_wait_seconds := float(race.call("get_elapsed_race_seconds"))
    var finish_timer_stopped := is_equal_approx(finish_time_seconds, finish_time_after_wait_seconds)
    var finish_input_locked := vehicle != null and not vehicle.input_enabled
    var finish_hud_visible := false
    if hud != null:
        var finish_label := hud.find_child("FinishLabel", true, false) as Label
        finish_hud_visible = finish_label != null and finish_label.visible
    race.call("_reset_vehicle")
    var timer_reset_seconds := float(race.call("get_elapsed_race_seconds"))
    var timer_restarted := bool(race.get("_race_timer_running"))

    var report := {
        "vehicle": label,
        "track_loaded": track != null,
        "vehicle_spawned": vehicle != null,
        "wheel_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "spawn_height_error_m": spawn_height_error,
        "settled_vertical_speed_mps": settled_vertical_speed,
        "camera_created": camera != null,
        "camera_current": camera.current if camera != null else false,
        "camera_fov": camera.fov if camera != null else 0.0,
        "camera_distance_m": camera_distance_m,
        "hud_created": hud != null,
        "audio_player_created": audio_player != null,
        "audio_playing": audio_player.playing if audio_player != null else false,
        "audio_playback_created": audio_player.get_stream_playback() != null if audio_player != null else false,
        "pause_overlay_created": pause_overlay_created,
        "pause_tree_paused": pause_tree_paused,
        "pause_resume_button": pause_resume_button,
        "pause_restart_button": pause_restart_button,
        "pause_menu_button": pause_menu_button,
        "pause_resumed": pause_resumed,
        "driving_speed_kmh": float(driving.get("speed_kmh", 0.0)),
        "finish_reached": finish_reached,
        "finish_time_seconds": finish_time_seconds,
        "finish_timer_stopped": finish_timer_stopped,
        "timer_reset_seconds": timer_reset_seconds,
        "timer_restarted": timer_restarted,
        "finish_input_locked": finish_input_locked,
        "finish_hud_visible": finish_hud_visible,
    }

    if not finish_reached:
        report["finish_error"] = "Vehicle did not trigger the finish zone."
    if not finish_input_locked:
        report["finish_input_error"] = "Vehicle controls remained enabled after finishing."
    if not finish_hud_visible:
        report["finish_hud_error"] = "Finish message was not shown on the HUD."
    if finish_time_seconds <= 0.0 or not finish_timer_stopped:
        report["finish_timer_error"] = "Race timer did not advance and stop at the finish."
    if not is_zero_approx(timer_reset_seconds) or not timer_restarted:
        report["timer_reset_error"] = "Race timer did not reset and restart with the vehicle reset."

    race.queue_free()
    await get_tree().process_frame
    await get_tree().process_frame
    return report


func _validate_vehicle_case(report: Dictionary, failures: Array[String]) -> void:
    var label := String(report.get("vehicle", "Unknown vehicle"))
    if report.has("error"):
        failures.append(label + ": " + String(report["error"]))
        return
    if not bool(report["track_loaded"]):
        failures.append(label + ": canyon track did not load in the race scene.")
    if not bool(report["vehicle_spawned"]):
        failures.append(label + ": selected vehicle did not spawn.")
    if int(report["wheel_contacts"]) < 3:
        failures.append(label + ": fewer than three wheels contacted the canyon road.")
    if float(report["spawn_height_error_m"]) > 1.5:
        failures.append(label + ": vehicle did not remain at the RaceStart road surface after settling.")
    if float(report["settled_vertical_speed_mps"]) > 1.5:
        failures.append(label + ": vehicle is still falling or bouncing vertically at the spawn point.")
    if int(report["wheel_visuals_found"]) != 4:
        failures.append(label + ": not all four original wheel pivots were bound.")
    if not bool(report["camera_created"]) or not bool(report["camera_current"]):
        failures.append(label + ": third-person chase camera was not initialized.")
    if float(report["camera_fov"]) > 77.0:
        failures.append(label + ": chase camera FOV expands beyond the intended NFS Carbon-style limit.")
    if float(report["camera_distance_m"]) > 8.5:
        failures.append(label + ": chase camera remains too far from the vehicle.")
    if not bool(report["hud_created"]):
        failures.append(label + ": race HUD was not initialized.")
    if not bool(report["audio_player_created"]) or not bool(report["audio_playing"]) or not bool(report["audio_playback_created"]):
        failures.append(label + ": procedural vehicle audio did not start.")
    if not bool(report["pause_overlay_created"]) or not bool(report["pause_tree_paused"]):
        failures.append(label + ": pause overlay did not pause the race tree.")
    if not bool(report["pause_resume_button"]) or not bool(report["pause_restart_button"]) or not bool(report["pause_menu_button"]):
        failures.append(label + ": pause overlay is missing one or more actions.")
    if not bool(report["pause_resumed"]):
        failures.append(label + ": race did not resume cleanly after closing the pause overlay.")
    if float(report["driving_speed_kmh"]) < 5.0:
        failures.append(label + ": vehicle did not accelerate on the canyon route.")
    for key in ["finish_error", "finish_input_error", "finish_hud_error", "finish_timer_error", "timer_reset_error"]:
        if report.has(key):
            failures.append(label + ": " + String(report[key]))


func _validate_input_actions(failures: Array[String]) -> void:
    var required_actions := ["accelerate", "brake", "steer_left", "steer_right", "handbrake", "pause", "reset_vehicle"]
    for action_name in required_actions:
        if not InputMap.has_action(action_name):
            failures.append("Missing input action: " + action_name)

    var gamepad_checks := [
        {"action": "accelerate", "axis": JOY_AXIS_TRIGGER_RIGHT, "value": 1.0},
        {"action": "brake", "axis": JOY_AXIS_TRIGGER_LEFT, "value": 1.0},
        {"action": "steer_left", "axis": JOY_AXIS_LEFT_X, "value": -1.0},
        {"action": "steer_right", "axis": JOY_AXIS_LEFT_X, "value": 1.0},
    ]
    for check in gamepad_checks:
        if not _has_joy_axis_mapping(StringName(check["action"]), int(check["axis"]), float(check["value"])):
            failures.append("Missing gamepad axis mapping for " + String(check["action"]) + ".")

    var button_checks := [
        {"action": "handbrake", "button": JOY_BUTTON_A},
        {"action": "pause", "button": JOY_BUTTON_START},
        {"action": "reset_vehicle", "button": JOY_BUTTON_Y},
    ]
    for check in button_checks:
        if not _has_joy_button_mapping(StringName(check["action"]), int(check["button"])):
            failures.append("Missing gamepad button mapping for " + String(check["action"]) + ".")


func _has_joy_axis_mapping(action_name: StringName, axis: int, axis_value: float) -> bool:
    for event in InputMap.action_get_events(action_name):
        if event is InputEventJoypadMotion and event.axis == axis and is_equal_approx(event.axis_value, axis_value):
            return true
    return false


func _has_joy_button_mapping(action_name: StringName, button_index: int) -> bool:
    for event in InputMap.action_get_events(action_name):
        if event is InputEventJoypadButton and event.button_index == button_index and event.pressed:
            return true
    return false
