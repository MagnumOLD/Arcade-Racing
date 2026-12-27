extends Node


func _ready() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    GameSession.selected_vehicle_id = &"rx7_fd3s"
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        push_error("Race scene failed to load.")
        get_tree().quit(2)
        return

    var race := race_scene.instantiate() as Node3D
    add_child(race)
    await get_tree().process_frame

    var vehicle := race.get_node_or_null("rx7_fd3s") as VehicleController
    var camera := race.get_node_or_null("PlayerChaseCamera/ChaseCamera") as Camera3D
    var hud := race.get_node_or_null("RaceHUD") as CanvasLayer
    var track := race.get_node_or_null("CTTOUGED_Canyon")
    var audio_player := race.get_node_or_null("rx7_fd3s/VehicleAudio/ProceduralVehicleAudio") as AudioStreamPlayer3D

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

    var report := {
        "track_loaded": track != null,
        "vehicle_spawned": vehicle != null,
        "wheel_contacts": int(settled.get("wheel_contacts", 0)),
        "camera_created": camera != null,
        "camera_current": camera.current if camera != null else false,
        "hud_created": hud != null,
        "audio_player_created": audio_player != null,
        "audio_playing": audio_player.playing if audio_player != null else false,
        "audio_playback_created": audio_player.get_stream_playback() != null if audio_player != null else false,
        "driving_speed_kmh": float(driving.get("speed_kmh", 0.0)),
    }
    print("ARCADE_RACING_GAMEPLAY_STARTUP=" + JSON.stringify(report))

    var failures: Array[String] = []
    if not bool(report["track_loaded"]):
        failures.append("Canyon track did not load in the race scene.")
    if not bool(report["vehicle_spawned"]):
        failures.append("Selected RX-7 did not spawn.")
    if int(report["wheel_contacts"]) < 3:
        failures.append("Race vehicle did not contact the canyon road.")
    if not bool(report["camera_created"]) or not bool(report["camera_current"]):
        failures.append("Third-person chase camera was not initialized.")
    if not bool(report["hud_created"]):
        failures.append("Race HUD was not initialized.")
    if not bool(report["audio_player_created"]) or not bool(report["audio_playing"]) or not bool(report["audio_playback_created"]):
        failures.append("Procedural vehicle audio did not start.")
    if float(report["driving_speed_kmh"]) < 5.0:
        failures.append("Race vehicle did not accelerate on the canyon route.")

    race.queue_free()
    await get_tree().process_frame
    await get_tree().process_frame
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        get_tree().quit(1)
    else:
        print("ARCADE_RACING_GAMEPLAY_STARTUP_PASS")
        get_tree().quit(0)
