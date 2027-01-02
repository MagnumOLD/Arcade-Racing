extends Node3D

@export_file("*.tscn") var track_scene_path: String = "res://CTTOUGED_candidate.tscn"

var _track: Node3D
var _vehicle: VehicleController
var _start_transform: Transform3D
var _finish_trigger: Area3D
var _hud: CanvasLayer
var _race_finished: bool = false
var _pause_layer: CanvasLayer
var _elapsed_race_seconds: float = 0.0
var _race_timer_running: bool = false
var _physics_tuner: CanvasLayer


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    if GameSession.race_started_from_menu and not GameSession.selected_track_scene_path.is_empty():
        track_scene_path = GameSession.selected_track_scene_path
    _build_world()
    PhysicsRuntimeConfig.bind_space(get_world_3d().space)
    # Let the newly instanced road StaticBody3D enter the physics space before vehicle spawn.
    await get_tree().physics_frame
    _spawn_player_vehicle()
    _create_finish_trigger()
    _create_camera_and_hud()
    _race_timer_running = _vehicle != null


func _process(delta: float) -> void:
    if not _race_timer_running or get_tree().paused:
        return
    _elapsed_race_seconds += delta
    if _hud != null:
        _hud.call("update_race_time", _elapsed_race_seconds)


func get_elapsed_race_seconds() -> float:
    return _elapsed_race_seconds


func _build_world() -> void:
    var track_scene := load(track_scene_path) as PackedScene
    if track_scene == null:
        push_error("Track scene is missing: " + track_scene_path)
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

    # Road collision must be double-sided: wheel suspension rays and vehicle
    # contact can approach reconstructed canyon surfaces from either side.
    var road_body := _track.find_child("RoadSurface_StaticBody", true, false) as StaticBody3D
    var road_collision := road_body.find_child("CollisionShape", true, false) as CollisionShape3D if road_body != null else null
    if road_collision != null and road_collision.shape is ConcavePolygonShape3D:
        var double_sided_shape := (road_collision.shape as ConcavePolygonShape3D).duplicate() as ConcavePolygonShape3D
        double_sided_shape.backface_collision = true
        road_collision.shape = double_sided_shape
    elif road_collision == null:
        push_warning("Canyon road collision shape was not found; wheel contact may fail.")

    add_child(_track)

    var signs_root := _track.get_node_or_null("GoldValleyEnvironment/gvr_signs_07")
    var fence_root := _track.get_node_or_null("GoldValleyEnvironment/gvr_metal_fence_03")
    if signs_root != null and fence_root != null:
        var destructible_manager := Node.new()
        destructible_manager.name = "DestructibleEnvironment"
        destructible_manager.set_script(load("res://game/scripts/environment/destructible_environment.gd"))
        _track.add_child(destructible_manager)
        destructible_manager.call("build", _track)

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

    _vehicle = VehicleFactory.create_vehicle(GameSession.selected_vehicle_id, true)
    if _vehicle == null:
        return
    _start_transform = start_marker.global_transform
    _start_transform.origin += _start_transform.basis.y * _vehicle.get_spawn_height()
    _vehicle.process_mode = Node.PROCESS_MODE_PAUSABLE
    _vehicle.global_transform = _start_transform
    add_child(_vehicle)
    _vehicle.reset_physics_interpolation()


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
    _finish_trigger.collision_mask = 4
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
    _race_timer_running = false
    _vehicle.input_enabled = false
    _vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    if _hud != null:
        _hud.call("update_race_time", _elapsed_race_seconds)
        _hud.call("show_finish")


func is_race_finished() -> bool:
    return _race_finished


func _create_camera_and_hud() -> void:
    if _vehicle == null:
        _create_missing_vehicle_fallback()
        return

    var audio_node := Node3D.new()
    audio_node.name = "VehicleAudio"
    audio_node.process_mode = Node.PROCESS_MODE_PAUSABLE
    audio_node.set_script(load("res://game/scripts/audio/vehicle_audio.gd"))
    audio_node.set("vehicle", _vehicle)
    _vehicle.add_child(audio_node)

    var camera_rig := Node3D.new()
    camera_rig.name = "PlayerChaseCamera"
    camera_rig.process_mode = Node.PROCESS_MODE_PAUSABLE
    camera_rig.set_script(load("res://game/scripts/camera/chase_camera.gd"))
    add_child(camera_rig)
    camera_rig.set("target", _vehicle)
    camera_rig.global_position = _vehicle.global_position + Vector3(0.0, 2.5, 7.0)

    _hud = CanvasLayer.new()
    _hud.name = "RaceHUD"
    _hud.process_mode = Node.PROCESS_MODE_PAUSABLE
    _hud.set_script(load("res://game/scripts/ui/race_hud.gd"))
    add_child(_hud)
    _hud.call("bind_vehicle", _vehicle)

    _physics_tuner = CanvasLayer.new()
    _physics_tuner.name = "PhysicsTuner"
    _physics_tuner.set_script(load("res://game/scripts/ui/physics_tuner.gd"))
    add_child(_physics_tuner)
    _physics_tuner.call("bind_vehicle", _vehicle)


func _create_missing_vehicle_fallback() -> void:
    var start_marker := _track.get_node_or_null("Route_Markers/RaceStart") as Marker3D if _track != null else null
    var camera := Camera3D.new()
    camera.name = "StartupFallbackCamera"
    camera.fov = 75.0
    add_child(camera)
    if start_marker != null:
        camera.global_position = start_marker.global_position + start_marker.global_transform.basis.z * 14.0 + Vector3.UP * 6.0
        camera.look_at(start_marker.global_position + Vector3.UP, Vector3.UP)
    else:
        camera.position = Vector3(0.0, 20.0, 20.0)
        camera.look_at(Vector3.ZERO, Vector3.UP)
    camera.current = true

    var overlay := CanvasLayer.new()
    overlay.name = "StartupDiagnosticOverlay"
    overlay.layer = 100
    add_child(overlay)

    var panel := PanelContainer.new()
    panel.position = Vector2(24.0, 24.0)
    panel.custom_minimum_size = Vector2(620.0, 0.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.025, 0.03, 0.04, 0.92)
    panel_style.set_content_margin_all(18.0)
    panel.add_theme_stylebox_override("panel", panel_style)
    overlay.add_child(panel)

    var label := Label.new()
    label.text = "VEHICLE MODEL FAILED TO LOAD\n" + VehicleFactory.vehicle_model_path(GameSession.selected_vehicle_id)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.add_theme_font_size_override("font_size", 18)
    label.add_theme_color_override("font_color", Color(1.0, 0.68, 0.48))
    panel.add_child(label)


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
        if _physics_tuner != null:
            _physics_tuner.call("toggle_panel")
        get_viewport().set_input_as_handled()
        return
    if event.is_action_pressed("pause"):
        if get_tree().paused:
            _resume_race()
        else:
            _pause_race()
        get_viewport().set_input_as_handled()
    elif event.is_action_pressed("reset_vehicle") and not get_tree().paused:
        _reset_vehicle()
        get_viewport().set_input_as_handled()


func _pause_race() -> void:
    if _pause_layer != null:
        return
    get_tree().paused = true

    _pause_layer = CanvasLayer.new()
    _pause_layer.name = "PauseOverlay"
    _pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(_pause_layer)

    var root := Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _pause_layer.add_child(root)

    var dim := ColorRect.new()
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    dim.color = Color(0.0, 0.0, 0.0, 0.72)
    dim.mouse_filter = Control.MOUSE_FILTER_STOP
    root.add_child(dim)

    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.add_child(center)

    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(360.0, 0.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.055, 0.065, 0.08, 0.97)
    panel_style.set_corner_radius_all(10)
    panel_style.set_content_margin_all(24.0)
    panel.add_theme_stylebox_override("panel", panel_style)
    center.add_child(panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 14)
    panel.add_child(column)

    var title := Label.new()
    title.text = "PAUSED"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 28)
    column.add_child(title)

    var resume_button := Button.new()
    resume_button.name = "ResumeButton"
    resume_button.text = "Resume"
    resume_button.custom_minimum_size = Vector2(300.0, 46.0)
    resume_button.pressed.connect(_resume_race)
    column.add_child(resume_button)

    var restart_button := Button.new()
    restart_button.name = "RestartButton"
    restart_button.text = "Restart Race"
    restart_button.custom_minimum_size = Vector2(300.0, 46.0)
    restart_button.pressed.connect(_restart_race)
    column.add_child(restart_button)

    var menu_button := Button.new()
    menu_button.name = "MenuButton"
    menu_button.text = "Main Menu"
    menu_button.custom_minimum_size = Vector2(300.0, 46.0)
    menu_button.pressed.connect(_return_to_menu)
    column.add_child(menu_button)

    resume_button.grab_focus()


func _resume_race() -> void:
    get_tree().paused = false
    _clear_pause_overlay()


func _restart_race() -> void:
    get_tree().paused = false
    _clear_pause_overlay()
    get_tree().reload_current_scene()


func _return_to_menu() -> void:
    get_tree().paused = false
    _clear_pause_overlay()
    get_tree().change_scene_to_file("res://game/scenes/main_menu.tscn")


func _clear_pause_overlay() -> void:
    if _pause_layer != null:
        _pause_layer.queue_free()
        _pause_layer = null


func _reset_vehicle() -> void:
    if _vehicle == null:
        return
    _race_finished = false
    _elapsed_race_seconds = 0.0
    _race_timer_running = true
    _vehicle.input_enabled = true
    if _hud != null:
        _hud.call("update_race_time", _elapsed_race_seconds)
        _hud.call("hide_finish")
    _vehicle.freeze = true
    _vehicle.global_transform = _start_transform
    _vehicle.linear_velocity = Vector3.ZERO
    _vehicle.angular_velocity = Vector3.ZERO
    _vehicle.sleeping = false
    _vehicle.freeze = false
    _vehicle.reset_physics_interpolation()


func _exit_tree() -> void:
    PhysicsRuntimeConfig.release_space()
