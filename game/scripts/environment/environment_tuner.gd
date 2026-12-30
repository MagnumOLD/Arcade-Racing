extends Node3D

const SETTINGS_DIRECTORY := "user://environment_tuner"
const DEFAULT_SETTINGS := {
    "preset": "День",
    "sun_azimuth": 28.0,
    "sun_elevation": 38.0,
    "sun_energy": 1.25,
    "sun_size": 1.2,
    "moon_enabled": false,
    "moon_azimuth": -130.0,
    "moon_elevation": 32.0,
    "moon_energy": 0.25,
    "moon_size": 1.0,
    "ambient_energy": 0.62,
    "fog_enabled": true,
    "fog_density": 0.0007,
    "stars_enabled": false,
    "star_density": 0.55,
    "star_brightness": 1.4,
    "sky_top_color": Color(0.18, 0.29, 0.43, 1.0),
    "sky_horizon_color": Color(0.72, 0.76, 0.78, 1.0),
    "ground_color": Color(0.12, 0.11, 0.10, 1.0),
    "sun_color": Color(1.0, 0.94, 0.84, 1.0),
    "moon_color": Color(0.65, 0.75, 1.0, 1.0),
    "fog_color": Color(0.62, 0.65, 0.66, 1.0)
}

var _track_scene_path: String = ""
var _settings: Dictionary = {}
var _environment: Environment
var _sky_material: ShaderMaterial
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _panel: PanelContainer
var _preset_selector: OptionButton
var _numeric_controls: Dictionary = {}
var _toggle_controls: Dictionary = {}
var _color_controls: Dictionary = {}
var _save_timer: Timer
var _previous_mouse_mode: int = Input.MOUSE_MODE_VISIBLE
var _initialized: bool = false


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS


func setup(track_scene_path: String) -> void:
    _track_scene_path = track_scene_path
    _settings = DEFAULT_SETTINGS.duplicate(true)
    _create_world_environment()
    _load_settings()
    _apply_settings()
    _create_save_timer()
    _build_interface()
    _initialized = true


func _create_world_environment() -> void:
    var world_environment := WorldEnvironment.new()
    world_environment.name = "RaceWorldEnvironment"
    _environment = Environment.new()
    _environment.background_mode = Environment.BG_SKY
    _environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    _environment.fog_enabled = true

    var sky := Sky.new()
    _sky_material = ShaderMaterial.new()
    _sky_material.shader = load("res://game/shaders/atmosphere_sky.gdshader") as Shader
    sky.sky_material = _sky_material
    _environment.sky = sky
    world_environment.environment = _environment
    add_child(world_environment)

    _sun = DirectionalLight3D.new()
    _sun.name = "RaceSun"
    _sun.shadow_enabled = true
    _sun.directional_shadow_max_distance = 350.0
    add_child(_sun)

    _moon = DirectionalLight3D.new()
    _moon.name = "RaceMoon"
    _moon.shadow_enabled = false
    add_child(_moon)


func _create_save_timer() -> void:
    _save_timer = Timer.new()
    _save_timer.one_shot = true
    _save_timer.wait_time = 0.45
    _save_timer.timeout.connect(_save_settings)
    add_child(_save_timer)


func _settings_path() -> String:
    var map_key := _track_scene_path.sha256_text().substr(0, 20)
    return SETTINGS_DIRECTORY + "/" + map_key + ".cfg"


func _load_settings() -> void:
    var file := ConfigFile.new()
    var error := file.load(_settings_path())
    if error == ERR_FILE_NOT_FOUND:
        return
    if error != OK:
        push_warning("Environment settings could not be read for " + _track_scene_path)
        return
    for key in DEFAULT_SETTINGS:
        _settings[key] = file.get_value("atmosphere", key, DEFAULT_SETTINGS[key])


func _save_settings() -> void:
    if not _initialized and _track_scene_path.is_empty():
        return
    var absolute_directory := ProjectSettings.globalize_path(SETTINGS_DIRECTORY)
    var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
    if directory_error != OK:
        push_warning("Environment settings directory could not be created: " + error_string(directory_error))
        return
    var file := ConfigFile.new()
    for key in DEFAULT_SETTINGS:
        file.set_value("atmosphere", key, _settings.get(key, DEFAULT_SETTINGS[key]))
    var error := file.save(_settings_path())
    if error != OK:
        push_warning("Environment settings could not be saved: " + error_string(error))


func _schedule_save() -> void:
    if _save_timer != null:
        _save_timer.start()


func _apply_settings() -> void:
    if _environment == null or _sky_material == null or _sun == null or _moon == null:
        return

    _sun.rotation_degrees = Vector3(
        -float(_settings.sun_elevation),
        float(_settings.sun_azimuth),
        0.0
    )
    _sun.light_color = _settings.sun_color
    _sun.light_energy = float(_settings.sun_energy)
    _sun.visible = float(_settings.sun_energy) > 0.001

    _moon.rotation_degrees = Vector3(
        -float(_settings.moon_elevation),
        float(_settings.moon_azimuth),
        0.0
    )
    _moon.light_color = _settings.moon_color
    _moon.light_energy = float(_settings.moon_energy) if bool(_settings.moon_enabled) else 0.0
    _moon.visible = bool(_settings.moon_enabled) and float(_settings.moon_energy) > 0.001

    _environment.ambient_light_energy = float(_settings.ambient_energy)
    _environment.fog_enabled = bool(_settings.fog_enabled)
    _environment.fog_light_color = _settings.fog_color
    _environment.fog_density = float(_settings.fog_density)

    _sky_material.set_shader_parameter("sky_top_color", _settings.sky_top_color)
    _sky_material.set_shader_parameter("sky_horizon_color", _settings.sky_horizon_color)
    _sky_material.set_shader_parameter("ground_color", _settings.ground_color)
    _sky_material.set_shader_parameter("sun_direction", _sun.global_basis.z.normalized())
    _sky_material.set_shader_parameter("moon_direction", _moon.global_basis.z.normalized())
    _sky_material.set_shader_parameter("sun_color", _settings.sun_color)
    _sky_material.set_shader_parameter("moon_color", _settings.moon_color)
    _sky_material.set_shader_parameter("sun_size_degrees", float(_settings.sun_size))
    _sky_material.set_shader_parameter("moon_size_degrees", float(_settings.moon_size))
    _sky_material.set_shader_parameter("sun_intensity", float(_settings.sun_energy))
    _sky_material.set_shader_parameter(
        "moon_intensity",
        float(_settings.moon_energy) if bool(_settings.moon_enabled) else 0.0
    )
    _sky_material.set_shader_parameter(
        "star_density",
        float(_settings.star_density) if bool(_settings.stars_enabled) else 0.0
    )
    _sky_material.set_shader_parameter("star_brightness", float(_settings.star_brightness))
    _sky_material.set_shader_parameter("star_visibility", 1.0 if bool(_settings.stars_enabled) else 0.0)


func _build_interface() -> void:
    var layer := CanvasLayer.new()
    layer.name = "EnvironmentTunerCanvas"
    layer.layer = 31
    layer.process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(layer)

    var root := Control.new()
    root.name = "EnvironmentTunerRoot"
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(root)

    _panel = PanelContainer.new()
    _panel.name = "EnvironmentTunerPanel"
    _panel.position = Vector2(24.0, 64.0)
    _panel.custom_minimum_size = Vector2(410.0, 610.0)
    _panel.visible = false
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.035, 0.045, 0.06, 0.96)
    panel_style.border_color = Color(0.18, 0.24, 0.31, 1.0)
    panel_style.set_border_width_all(1)
    panel_style.set_corner_radius_all(8)
    panel_style.set_content_margin_all(12.0)
    _panel.add_theme_stylebox_override("panel", panel_style)
    root.add_child(_panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 8)
    _panel.add_child(column)

    var header := HBoxContainer.new()
    column.add_child(header)
    var title := Label.new()
    title.text = "ENVIRONMENT TUNER"
    title.add_theme_font_size_override("font_size", 19)
    title.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0))
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(title)

    var live := Label.new()
    live.text = "LIVE"
    live.add_theme_color_override("font_color", Color(0.35, 0.9, 0.58))
    live.add_theme_font_size_override("font_size", 12)
    header.add_child(live)

    var map_label := Label.new()
    map_label.text = "КАРТА  •  " + _track_scene_path.get_file().get_basename()
    map_label.add_theme_font_size_override("font_size", 11)
    map_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.78))
    column.add_child(map_label)

    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.custom_minimum_size = Vector2(380.0, 470.0)
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    column.add_child(scroll)

    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation", 7)
    scroll.add_child(content)

    _add_section_title(content, "ПРЕСЕТ АТМОСФЕРЫ")
    _preset_selector = OptionButton.new()
    for preset_name in ["День", "Закат", "Ночь", "Пользовательский"]:
        _preset_selector.add_item(preset_name)
    _preset_selector.select(_preset_index(String(_settings.preset)))
    _preset_selector.item_selected.connect(_on_preset_selected)
    content.add_child(_preset_selector)

    _add_section_title(content, "СОЛНЦЕ")
    _add_numeric_parameter(content, "Азимут", "sun_azimuth", -180.0, 180.0, 1.0, "°")
    _add_numeric_parameter(content, "Высота", "sun_elevation", -10.0, 90.0, 1.0, "°")
    _add_numeric_parameter(content, "Яркость", "sun_energy", 0.0, 4.0, 0.01, "×")
    _add_numeric_parameter(content, "Размер диска", "sun_size", 0.1, 8.0, 0.1, "°")
    _add_color_parameter(content, "Цвет солнца", "sun_color")

    _add_section_title(content, "ЛУНА")
    _add_toggle_parameter(content, "Показывать луну", "moon_enabled")
    _add_numeric_parameter(content, "Азимут", "moon_azimuth", -180.0, 180.0, 1.0, "°")
    _add_numeric_parameter(content, "Высота", "moon_elevation", -10.0, 90.0, 1.0, "°")
    _add_numeric_parameter(content, "Яркость", "moon_energy", 0.0, 2.0, 0.01, "×")
    _add_numeric_parameter(content, "Размер диска", "moon_size", 0.1, 8.0, 0.1, "°")
    _add_color_parameter(content, "Цвет луны", "moon_color")

    _add_section_title(content, "НЕБО И ЗВЁЗДЫ")
    _add_color_parameter(content, "Цвет зенита", "sky_top_color")
    _add_color_parameter(content, "Цвет горизонта", "sky_horizon_color")
    _add_color_parameter(content, "Цвет земли", "ground_color")
    _add_toggle_parameter(content, "Показывать звёзды", "stars_enabled")
    _add_numeric_parameter(content, "Количество звёзд", "star_density", 0.0, 1.0, 0.01, "")
    _add_numeric_parameter(content, "Яркость звёзд", "star_brightness", 0.0, 5.0, 0.01, "×")

    _add_section_title(content, "ОКРУЖЕНИЕ")
    _add_numeric_parameter(content, "Общая освещённость", "ambient_energy", 0.0, 2.0, 0.01, "×")
    _add_toggle_parameter(content, "Включить туман", "fog_enabled")
    _add_numeric_parameter(content, "Плотность тумана", "fog_density", 0.0, 0.01, 0.0001, "")
    _add_color_parameter(content, "Цвет тумана", "fog_color")

    var footer := HBoxContainer.new()
    column.add_child(footer)
    var reset_button := Button.new()
    reset_button.text = "Сбросить карту"
    reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    reset_button.pressed.connect(_reset_current_map)
    footer.add_child(reset_button)
    var close_button := Button.new()
    close_button.text = "Закрыть  F7"
    close_button.pressed.connect(func(): set_panel_open(false))
    footer.add_child(close_button)


func _preset_index(preset_name: String) -> int:
    match preset_name:
        "День":
            return 0
        "Закат":
            return 1
        "Ночь":
            return 2
        _:
            return 3


func _on_preset_selected(index: int) -> void:
    var preset_name := _preset_selector.get_item_text(index)
    if preset_name == "Пользовательский":
        _settings.preset = preset_name
        _schedule_save()
        return

    var values := DEFAULT_SETTINGS.duplicate(true)
    if preset_name == "Закат":
        values.merge({
            "preset": preset_name,
            "sun_azimuth": 285.0,
            "sun_elevation": 8.0,
            "sun_energy": 1.15,
            "ambient_energy": 0.55,
            "sky_top_color": Color(0.10, 0.13, 0.27, 1.0),
            "sky_horizon_color": Color(0.95, 0.43, 0.24, 1.0),
            "ground_color": Color(0.20, 0.12, 0.13, 1.0),
            "sun_color": Color(1.0, 0.55, 0.28, 1.0),
            "fog_color": Color(0.55, 0.31, 0.28, 1.0),
            "fog_density": 0.0009,
            "moon_enabled": false,
            "stars_enabled": false
        }, true)
    elif preset_name == "Ночь":
        values.merge({
            "preset": preset_name,
            "sun_energy": 0.0,
            "moon_enabled": true,
            "moon_azimuth": -130.0,
            "moon_elevation": 32.0,
            "moon_energy": 0.28,
            "ambient_energy": 0.18,
            "sky_top_color": Color(0.008, 0.014, 0.035, 1.0),
            "sky_horizon_color": Color(0.055, 0.085, 0.15, 1.0),
            "ground_color": Color(0.012, 0.018, 0.03, 1.0),
            "moon_color": Color(0.62, 0.72, 1.0, 1.0),
            "fog_color": Color(0.045, 0.065, 0.11, 1.0),
            "fog_density": 0.0012,
            "stars_enabled": true,
            "star_density": 0.72,
            "star_brightness": 1.7
        }, true)
    values.preset = preset_name
    _settings = values
    _apply_settings()
    _sync_controls()
    _schedule_save()


func _add_section_title(parent: VBoxContainer, title_text: String) -> void:
    var label := Label.new()
    label.text = title_text
    label.add_theme_font_size_override("font_size", 11)
    label.add_theme_color_override("font_color", Color(0.48, 0.72, 0.9))
    parent.add_child(label)


func _add_numeric_parameter(
    parent: VBoxContainer,
    label_text: String,
    key: String,
    minimum: float,
    maximum: float,
    step: float,
    unit: String
) -> void:
    var group := VBoxContainer.new()
    group.add_theme_constant_override("separation", 2)
    parent.add_child(group)

    var heading := HBoxContainer.new()
    group.add_child(heading)
    var label := Label.new()
    label.text = label_text
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.add_theme_font_size_override("font_size", 12)
    heading.add_child(label)

    var value_label := Label.new()
    value_label.text = _format_value(float(_settings[key]), step, unit)
    value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    value_label.custom_minimum_size.x = 78.0
    value_label.add_theme_font_size_override("font_size", 11)
    value_label.add_theme_color_override("font_color", Color(0.78, 0.86, 0.94))
    heading.add_child(value_label)

    var controls := HBoxContainer.new()
    controls.add_theme_constant_override("separation", 8)
    group.add_child(controls)
    var slider := HSlider.new()
    slider.min_value = minimum
    slider.max_value = maximum
    slider.step = step
    slider.value = clampf(float(_settings[key]), minimum, maximum)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.custom_minimum_size.x = 145.0
    controls.add_child(slider)

    var spin := SpinBox.new()
    spin.min_value = minimum
    spin.max_value = maximum
    spin.step = step
    spin.value = slider.value
    spin.custom_minimum_size.x = 92.0
    controls.add_child(spin)

    _numeric_controls[key] = {
        "slider": slider,
        "spin": spin,
        "label": value_label,
        "unit": unit,
        "step": step
    }
    slider.value_changed.connect(_on_numeric_changed.bind(key))
    spin.value_changed.connect(_on_numeric_changed.bind(key))


func _add_toggle_parameter(parent: VBoxContainer, label_text: String, key: String) -> void:
    var toggle := CheckButton.new()
    toggle.text = label_text
    toggle.button_pressed = bool(_settings[key])
    toggle.add_theme_font_size_override("font_size", 12)
    toggle.toggled.connect(_on_toggle_changed.bind(key))
    parent.add_child(toggle)
    _toggle_controls[key] = toggle


func _add_color_parameter(parent: VBoxContainer, label_text: String, key: String) -> void:
    var row := HBoxContainer.new()
    parent.add_child(row)
    var label := Label.new()
    label.text = label_text
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.add_theme_font_size_override("font_size", 12)
    row.add_child(label)
    var picker := ColorPickerButton.new()
    picker.color = _settings[key]
    picker.custom_minimum_size = Vector2(92.0, 28.0)
    picker.color_changed.connect(_on_color_changed.bind(key))
    row.add_child(picker)
    _color_controls[key] = picker


func _format_value(value: float, step: float, unit: String) -> String:
    var digits := 0
    if step < 1.0:
        digits = 1 if step >= 0.1 else (2 if step >= 0.01 else 4)
    var formatted := String.num(value, digits)
    return formatted + (" " + unit if not unit.is_empty() else "")


func _on_numeric_changed(value: float, key: String) -> void:
    if not _numeric_controls.has(key):
        return
    var row: Dictionary = _numeric_controls[key]
    (row.slider as HSlider).set_value_no_signal(value)
    (row.spin as SpinBox).set_value_no_signal(value)
    (row.label as Label).text = _format_value(value, float(row.step), String(row.unit))
    _settings[key] = value
    _mark_custom_preset()
    _apply_settings()
    _schedule_save()


func _on_toggle_changed(value: bool, key: String) -> void:
    _settings[key] = value
    _mark_custom_preset()
    _apply_settings()
    _schedule_save()


func _on_color_changed(value: Color, key: String) -> void:
    _settings[key] = value
    _mark_custom_preset()
    _apply_settings()
    _schedule_save()


func _mark_custom_preset() -> void:
    _settings.preset = "Пользовательский"
    if _preset_selector != null:
        _preset_selector.select(3)


func _sync_controls() -> void:
    if _preset_selector != null:
        _preset_selector.select(_preset_index(String(_settings.preset)))
    for key in _numeric_controls:
        var row: Dictionary = _numeric_controls[key]
        var value := float(_settings[key])
        (row.slider as HSlider).set_value_no_signal(value)
        (row.spin as SpinBox).set_value_no_signal(value)
        (row.label as Label).text = _format_value(value, float(row.step), String(row.unit))
    for key in _toggle_controls:
        (_toggle_controls[key] as CheckButton).set_pressed_no_signal(bool(_settings[key]))
    for key in _color_controls:
        (_color_controls[key] as ColorPickerButton).color = _settings[key]


func _reset_current_map() -> void:
    _settings = DEFAULT_SETTINGS.duplicate(true)
    _apply_settings()
    _sync_controls()
    _schedule_save()


func toggle_panel() -> void:
    if _panel == null:
        return
    set_panel_open(not _panel.visible)


func set_panel_open(open: bool) -> void:
    if _panel == null:
        return
    _panel.visible = open
    if open:
        _previous_mouse_mode = Input.mouse_mode
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    else:
        _save_settings()
        Input.mouse_mode = _previous_mouse_mode


func _notification(what: int) -> void:
    if what == NOTIFICATION_PREDELETE and _initialized:
        _save_settings()
