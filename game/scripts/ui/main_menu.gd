extends Control

const BuildInfo = preload("res://game/scripts/build_info.gd")

func _ready() -> void:
    _build_menu()


func _build_menu() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP

    var background := ColorRect.new()
    background.color = Color(0.035, 0.045, 0.055, 1.0)
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(background)

    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(center)

    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(430.0, 480.0)
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.075, 0.09, 0.105, 0.96)
    panel_style.border_color = Color(0.22, 0.27, 0.31, 1.0)
    panel_style.set_border_width_all(1)
    panel_style.set_corner_radius_all(8)
    panel_style.content_margin_left = 34.0
    panel_style.content_margin_right = 34.0
    panel_style.content_margin_top = 30.0
    panel_style.content_margin_bottom = 30.0
    panel.add_theme_stylebox_override("panel", panel_style)
    center.add_child(panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 18)
    panel.add_child(column)

    var title := Label.new()
    title.text = "ARCADE RACING"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 34)
    title.add_theme_color_override("font_color", Color(0.94, 0.96, 0.98, 1.0))
    column.add_child(title)

    var subtitle := Label.new()
    subtitle.text = "CANYON RUN"
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    subtitle.add_theme_font_size_override("font_size", 13)
    subtitle.add_theme_color_override("font_color", Color(0.58, 0.66, 0.72, 1.0))
    column.add_child(subtitle)

    var spacer := Control.new()
    spacer.custom_minimum_size.y = 14.0
    column.add_child(spacer)

    var vehicle_label := Label.new()
    vehicle_label.text = "VEHICLE"
    vehicle_label.add_theme_font_size_override("font_size", 12)
    vehicle_label.add_theme_color_override("font_color", Color(0.68, 0.74, 0.79, 1.0))
    column.add_child(vehicle_label)

    var vehicle_select := OptionButton.new()
    vehicle_select.name = "VehicleSelect"
    vehicle_select.custom_minimum_size.y = 46.0
    vehicle_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    vehicle_select.add_item("Mazda RX-7 FD3S")
    vehicle_select.add_item("Dodge Challenger Concept")
    vehicle_select.select(0)
    column.add_child(vehicle_select)

    var track_label := Label.new()
    track_label.text = "TRACK"
    track_label.add_theme_font_size_override("font_size", 12)
    track_label.add_theme_color_override("font_color", Color(0.68, 0.74, 0.79, 1.0))
    column.add_child(track_label)

    var track_select := OptionButton.new()
    track_select.name = "TrackSelect"
    track_select.custom_minimum_size.y = 46.0
    track_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    track_select.add_item("Gold Valley Run")
    track_select.add_item("Canyon03 (legacy)")
    track_select.select(0)
    column.add_child(track_select)

    var start_button := Button.new()
    start_button.name = "StartButton"
    start_button.text = "START RACE"
    start_button.custom_minimum_size.y = 50.0
    start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    start_button.add_theme_font_size_override("font_size", 16)
    column.add_child(start_button)

    var quit_button := Button.new()
    quit_button.text = "QUIT"
    quit_button.custom_minimum_size.y = 42.0
    quit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    column.add_child(quit_button)

    var build_label := Label.new()
    var commit_sha: String = BuildInfo.COMMIT_SHA
    var short_sha := commit_sha.left(7) if commit_sha.length() >= 7 and commit_sha != "unknown" else "Unknown"
    build_label.text = "BUILD: " + short_sha
    build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    build_label.add_theme_font_size_override("font_size", 11)
    build_label.add_theme_color_override("font_color", Color(0.48, 0.55, 0.61, 1.0))
    column.add_child(build_label)

    start_button.pressed.connect(func() -> void:
        GameSession.selected_vehicle_id = &"rx7_fd3s" if vehicle_select.selected == 0 else &"challenger_concept"
        var selected_track_path := "res://GoldValleyRun/GoldValleyRaceTrack.tscn" if track_select.selected == 0 else "res://CTTOUGED_candidate.tscn"
        if not ResourceLoader.exists(selected_track_path):
            push_error("Selected race track is missing: " + selected_track_path)
            return
        GameSession.selected_track_scene_path = selected_track_path
        GameSession.race_started_from_menu = true
        get_tree().change_scene_to_file("res://game/scenes/race.tscn")
    )
    quit_button.pressed.connect(func() -> void:
        get_tree().quit()
    )
