extends Node


func _ready() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    var failures: Array[String] = []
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


func _run_vehicle_case(vehicle_id: StringName, label: String) -> Dictionary:
    GameSession.selected_vehicle_id = vehicle_id
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        return { "vehicle": label, "error": "Race scene failed to load." }

    var race := race_scene.instantiate() as Node3D
    add_child(race)
    await get_tree().process_frame

    var vehicle := race.get_node_or_null(String(vehicle_id)) as VehicleController
    var camera := race.get_node_or_null("PlayerChaseCamera/ChaseCamera") as Camera3D
    var hud := race.get_node_or_null("RaceHUD") as CanvasLayer
    var track := race.get_node_or_null("CTTOUGED_Canyon")
    var audio_player := race.get_node_or_null(
        String(vehicle_id) + "/VehicleAudio/ProceduralVehicleAudio"
    ) as AudioStreamPlayer3D

    if vehicle != null:
        vehicle.input_enabled = false
    for _frame in range(240):
        await get_tree().physics_frame
    var settled := vehicle.get_telemetry() if vehicle != null else {}
    if vehicle != null:
        vehicle.set_controls(0.4, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await get_tree().physics_frame
    var driving := vehicle.get_telemetry() if vehicle != null else {}

    var finish_marker := track.get_node_or_null("Route_Markers/RaceFinish") as Marker3D if track != null else null
    if vehicle != null and finish_marker != null:
        vehicle.input_enabled = true
        vehicle.linear_velocity = Vector3.ZERO
        vehicle.angular_velocity = Vector3.ZERO
        vehicle.global_position = finish_marker.global_position
        for _frame in range(4):
            await get_tree().physics_frame
    var finish_reached := bool(race.call("is_race_finished"))
    var finish_input_locked := vehicle != null and not vehicle.input_enabled
    var finish_hud_visible := false
    if hud != null:
        var finish_label := hud.find_child("FinishLabel", true, false) as Label
        finish_hud_visible = finish_label != null and finish_label.visible

    var report := {
        "vehicle": label,
        "track_loaded": track != null,
        "vehicle_spawned": vehicle != null,
        "wheel_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "camera_created": camera != null,
        "camera_current": camera.current if camera != null else false,
        "hud_created": hud != null,
        "audio_player_created": audio_player != null,
        "audio_playing": audio_player.playing if audio_player != null else false,
        "audio_playback_created": audio_player.get_stream_playback() != null if audio_player != null else false,
        "driving_speed_kmh": float(driving.get("speed_kmh", 0.0)),
        "finish_reached": finish_reached,
        "finish_input_locked": finish_input_locked,
        "finish_hud_visible": finish_hud_visible,
    }

    if not finish_reached:
        report["finish_error"] = "Vehicle did not trigger the finish zone."
    if not finish_input_locked:
        report["finish_input_error"] = "Vehicle controls remained enabled after finishing."
    if not finish_hud_visible:
        report["finish_hud_error"] = "Finish message was not shown on the HUD."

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
    if int(report["wheel_visuals_found"]) != 4:
        failures.append(label + ": not all four original wheel pivots were bound.")
    if not bool(report["camera_created"]) or not bool(report["camera_current"]):
        failures.append(label + ": third-person chase camera was not initialized.")
    if not bool(report["hud_created"]):
        failures.append(label + ": race HUD was not initialized.")
    if not bool(report["audio_player_created"]) or not bool(report["audio_playing"]) or not bool(report["audio_playback_created"]):
        failures.append(label + ": procedural vehicle audio did not start.")
    if float(report["driving_speed_kmh"]) < 5.0:
        failures.append(label + ": vehicle did not accelerate on the canyon route.")
    for key in ["finish_error", "finish_input_error", "finish_hud_error"]:
        if report.has(key):
            failures.append(label + ": " + String(report[key]))
