extends Node3D

var _track: Node3D
var _vehicle: VehicleController
var _start_transform: Transform3D
var _finish_trigger: Area3D
var _hud: CanvasLayer
var _race_finished: bool = false


func _ready() -> void:
    _build_world()
    _spawn_player_vehicle()
    _create_finish_trigger()
    _create_camera_and_hud()


func _build_world() -> void:
    var track_scene := load("res://CTTOUGED_candidate.tscn") as PackedScene
    if track_scene == null:
        push_error("CTTOUGED candidate scene is missing. Build the canyon asset package first.")
        return

    _track = track_scene.instantiate() as Node3D
    if _track == null:
        push_error("CTTOUGED candidate scene root is not Node3D.")
        return

    for preview_name in ["Preview_Camera", "Preview_Sun", "Preview_Environment"]:
        var preview_node := _track.get_node_or_null(preview_name)
        if preview_node != null:
            _track.remove_child(preview_node)
            preview_node.free()
    add_child(_track)

    var environment_node := WorldEnvironment.new()
    environment_node.name = "RaceWorldEnvironment"
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.18, 0.29, 0.43, 1.0)
    sky_material.sky_horizon_color = Color(0.72, 0.76, 0.78, 1.0)
    sky_material.ground_bottom_color = Color(0.12, 0.11, 0.10, 1.0)
    sky_material.ground_horizon_color = Color(0.52, 0.48, 0.42, 1.0)
    sky.sky_material = sky_material
    environment.sky = sky
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    environment.ambient_light_energy = 0.62
    environment.fog_enabled = true
    environment.fog_light_color = Color(0.62, 0.65, 0.66, 1.0)
    environment.fog_density = 0.0007
    environment_node.environment = environment
    add_child(environment_node)

    var sun := DirectionalLight3D.new()
    sun.name = "RaceSun"
    sun.rotation_degrees = Vector3(-38.0, 28.0, 0.0)
    sun.light_color = Color(1.0, 0.94, 0.84, 1.0)
    sun.light_energy = 1.25
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 350.0
    add_child(sun)


func _spawn_player_vehicle() -> void:
    if _track == null:
        return
    var start_marker := _track.get_node_or_null("Route_Markers/RaceStart") as Marker3D
    if start_marker == null:
        push_error("RaceStart marker is missing from the canyon scene.")
        return

    _start_transform = start_marker.global_transform
    _vehicle = VehicleFactory.create_vehicle(GameSession.selected_vehicle_id, true)
    if _vehicle == null:
        return
    _vehicle.global_transform = _start_transform
    add_child(_vehicle)


func _create_finish_trigger() -> void:
    if _track == null:
        return
    var finish_marker := _track.get_node_or_null("Route_Markers/RaceFinish") as Marker3D
    if finish_marker == null:
        push_error("RaceFinish marker is missing from the canyon scene.")
        return

    _finish_trigger = Area3D.new()
    _finish_trigger.name = "RaceFinishTrigger"
    _finish_trigger.collision_layer = 0
    _finish_trigger.collision_mask = 1
    _finish_trigger.monitoring = true
    var collision := CollisionShape3D.new()
    collision.name = "FinishShape"
    var shape := SphereShape3D.new()
    shape.radius = 9.0
    collision.shape = shape
    _finish_trigger.add_child(collision)
    add_child(_finish_trigger)
    _finish_trigger.global_position = finish_marker.global_position
    _finish_trigger.body_entered.connect(_on_finish_body_entered)


func _on_finish_body_entered(body: Node3D) -> void:
    if _race_finished or body != _vehicle:
        return
    _race_finished = true
    _vehicle.input_enabled = false
    _vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    if _hud != null:
        _hud.call("show_finish")


func is_race_finished() -> bool:
    return _race_finished


func _create_camera_and_hud() -> void:
    if _vehicle == null:
        return

    var audio_node := Node3D.new()
    audio_node.name = "VehicleAudio"
    audio_node.set_script(load("res://game/scripts/audio/vehicle_audio.gd"))
    audio_node.set("vehicle", _vehicle)
    _vehicle.add_child(audio_node)

    var camera_rig := Node3D.new()
    camera_rig.name = "PlayerChaseCamera"
    camera_rig.set_script(load("res://game/scripts/camera/chase_camera.gd"))
    add_child(camera_rig)
    camera_rig.set("target", _vehicle)
    camera_rig.global_position = _vehicle.global_position + Vector3(0.0, 2.5, 7.0)

    _hud = CanvasLayer.new()
    _hud.name = "RaceHUD"
    _hud.set_script(load("res://game/scripts/ui/race_hud.gd"))
    add_child(_hud)
    _hud.call("bind_vehicle", _vehicle)


func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("pause"):
        get_tree().change_scene_to_file("res://game/scenes/main_menu.tscn")
    elif event.is_action_pressed("reset_vehicle"):
        _reset_vehicle()


func _reset_vehicle() -> void:
    if _vehicle == null:
        return
    _race_finished = false
    _vehicle.input_enabled = true
    if _hud != null:
        _hud.call("hide_finish")
    _vehicle.freeze = true
    _vehicle.global_transform = _start_transform
    _vehicle.linear_velocity = Vector3.ZERO
    _vehicle.angular_velocity = Vector3.ZERO
    _vehicle.sleeping = false
    _vehicle.freeze = false
