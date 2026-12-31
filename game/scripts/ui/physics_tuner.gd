extends CanvasLayer

const PROFILE_PATH := "user://physics_tuner_profiles.cfg"

var _vehicle: VehicleController
var _panel: PanelContainer
var _profile_selector: OptionButton
var _profile_name: LineEdit
var _controls_by_key: Dictionary = {}
var _diagnostic_label: Label
var _recording_status_label: Label
var _recording_file: FileAccess
var _recording_started_usec: int = 0
var _recording_sample_index: int = 0
var _recording_path: String = ""
var _record_start_button: Button
var _record_stop_button: Button
var _previous_mouse_mode: int = Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    layer = 30


func bind_vehicle(vehicle: VehicleController) -> void:
    _vehicle = vehicle
    if not _vehicle.telemetry_updated.is_connected(_on_vehicle_telemetry_updated):
        _vehicle.telemetry_updated.connect(_on_vehicle_telemetry_updated)
    _build_interface()
    _refresh_profile_list()


func toggle_panel() -> void:
    if _panel != null:
        set_panel_open(not _panel.visible)


func set_panel_open(open: bool) -> void:
    if _panel == null:
        return
    _panel.visible = open
    if open:
        _previous_mouse_mode = Input.mouse_mode
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    else:
        Input.mouse_mode = _previous_mouse_mode


func _build_interface() -> void:
    var root := Control.new()
    root.name = "PhysicsTunerRoot"
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(root)

    _panel = PanelContainer.new()
    _panel.name = "PhysicsTunerPanel"
    _panel.position = Vector2(24.0, 54.0)
    _panel.custom_minimum_size = Vector2(430.0, 610.0)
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
    column.add_theme_constant_override("separation", 7)
    _panel.add_child(column)

    var header := HBoxContainer.new()
    column.add_child(header)
    var title := Label.new()
    title.text = "PHYSICS TUNER"
    title.add_theme_font_size_override("font_size", 19)
    title.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0))
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(title)

    var live := Label.new()
    live.text = "LIVE"
    live.add_theme_color_override("font_color", Color(0.35, 0.9, 0.58))
    live.add_theme_font_size_override("font_size", 12)
    header.add_child(live)

    var vehicle_label := Label.new()
    vehicle_label.text = "АВТОМОБИЛЬ  •  " + _vehicle.config.display_name
    vehicle_label.add_theme_font_size_override("font_size", 11)
    vehicle_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.78))
    column.add_child(vehicle_label)

    var tabs := TabContainer.new()
    tabs.name = "ArcadePhysicsComponents"
    tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
    tabs.custom_minimum_size = Vector2(400.0, 390.0)
    column.add_child(tabs)

    var current := _vehicle.get_runtime_tuning()
    _add_component_tab(tabs, "Двигатель", [
        {"label": "Ускорение", "key": "acceleration_mps2", "min": 2.0, "max": 20.0, "step": 0.1, "unit": "м/с²"},
        {"label": "Максимальная скорость", "key": "max_speed_kmh", "min": 100.0, "max": 380.0, "step": 1.0, "unit": "км/ч"},
        {"label": "Мощность двигателя", "key": "engine_torque_multiplier", "min": 0.5, "max": 2.0, "step": 0.01, "unit": "×"},
        {"label": "Торможение", "key": "brake_deceleration_mps2", "min": 5.0, "max": 35.0, "step": 0.5, "unit": "м/с²"},
    ], current)
    _add_component_tab(tabs, "Шины", [
        {"label": "Сцепление", "key": "grip_strength", "min": 2.0, "max": 30.0, "step": 0.1, "unit": "×"},
        {"label": "Сцепление при заносе", "key": "drift_grip_strength", "min": 0.5, "max": 12.0, "step": 0.1, "unit": "×"},
    ], current)
    _add_component_tab(tabs, "Подвеска", [
        {"label": "Высота кузова над дорогой", "key": "ride_height_m", "min": 0.35, "max": 1.2, "step": 0.01, "unit": "м"},
        {"label": "Скорость следования дороге", "key": "suspension_height_follow_speed_mps", "min": 2.0, "max": 30.0, "step": 0.5, "unit": "м/с"},
        {"label": "Крен кузова", "key": "visual_roll_degrees", "min": 0.0, "max": 15.0, "step": 0.1, "unit": "°"},
        {"label": "Клевок кузова", "key": "visual_pitch_degrees", "min": 0.0, "max": 12.0, "step": 0.1, "unit": "°"},
        {"label": "Отклик подвески", "key": "visual_suspension_response", "min": 1.0, "max": 25.0, "step": 0.5, "unit": "×"},
    ], current)
    _add_component_tab(tabs, "Руль", [
        {"label": "Скорость поворота", "key": "max_yaw_rate_degrees", "min": 35.0, "max": 180.0, "step": 1.0, "unit": "°/с"},
        {"label": "Реакция на малой скорости", "key": "steering_low_speed_factor", "min": 0.2, "max": 1.2, "step": 0.01, "unit": "×"},
        {"label": "Реакция на высокой скорости", "key": "steering_high_speed_factor", "min": 0.2, "max": 1.2, "step": 0.01, "unit": "×"},
    ], current)
    _add_component_tab(tabs, "Поворот и занос", [
        {"label": "Угол заноса", "key": "drift_angle_degrees", "min": 5.0, "max": 45.0, "step": 0.5, "unit": "°"},
        {"label": "Скорость инициации", "key": "drift_initiation_speed_kmh", "min": 5.0, "max": 120.0, "step": 1.0, "unit": "км/ч"},
        {"label": "Нарастание заноса", "key": "drift_build_rate", "min": 0.5, "max": 15.0, "step": 0.1, "unit": "×"},
        {"label": "Восстановление сцепления", "key": "drift_recovery_rate", "min": 0.2, "max": 12.0, "step": 0.1, "unit": "×"},
    ], current)
    _add_component_tab(tabs, "Стабилизация", [
        {"label": "Устойчивость на дороге", "key": "stability_strength", "min": 1.0, "max": 30.0, "step": 0.1, "unit": "×"},
        {"label": "Устойчивость в заносе", "key": "drift_stability_strength", "min": 0.2, "max": 15.0, "step": 0.1, "unit": "×"},
    ], current)

    _diagnostic_label = Label.new()
    _diagnostic_label.text = "Ожидание телеметрии..."
    _diagnostic_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _diagnostic_label.add_theme_font_size_override("font_size", 11)
    column.add_child(_diagnostic_label)

    var recording_row := HBoxContainer.new()
    column.add_child(recording_row)
    _record_start_button = Button.new()
    _record_start_button.text = "Начать запись"
    _record_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _record_start_button.pressed.connect(_start_diagnostic_recording)
    recording_row.add_child(_record_start_button)
    _record_stop_button = Button.new()
    _record_stop_button.text = "Остановить запись"
    _record_stop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _record_stop_button.disabled = true
    _record_stop_button.pressed.connect(_stop_diagnostic_recording)
    recording_row.add_child(_record_stop_button)

    _recording_status_label = Label.new()
    _recording_status_label.text = "Запись не выполняется"
    _recording_status_label.add_theme_font_size_override("font_size", 10)
    column.add_child(_recording_status_label)

    var profile_row := HBoxContainer.new()
    column.add_child(profile_row)
    _profile_selector = OptionButton.new()
    _profile_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    profile_row.add_child(_profile_selector)
    _profile_name = LineEdit.new()
    _profile_name.placeholder_text = "Имя профиля"
    _profile_name.text = String(_vehicle.config.vehicle_id) + "_custom"
    _profile_name.custom_minimum_size.x = 130.0
    profile_row.add_child(_profile_name)

    var actions := HBoxContainer.new()
    column.add_child(actions)
    var save_button := Button.new()
    save_button.text = "Сохранить профиль"
    save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    save_button.pressed.connect(_save_profile)
    actions.add_child(save_button)
    var load_button := Button.new()
    load_button.text = "Загрузить"
    load_button.pressed.connect(_load_profile)
    actions.add_child(load_button)
    var reset_button := Button.new()
    reset_button.text = "Сбросить"
    reset_button.pressed.connect(_reset_vehicle)
    actions.add_child(reset_button)

    var close_button := Button.new()
    close_button.text = "Закрыть  F6"
    close_button.pressed.connect(func(): set_panel_open(false))
    column.add_child(close_button)


func _add_component_tab(
    tabs: TabContainer,
    tab_name: String,
    items: Array,
    current: Dictionary
) -> void:
    var scroll := ScrollContainer.new()
    scroll.name = tab_name
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    tabs.add_child(scroll)

    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation", 8)
    scroll.add_child(content)

    for item in items:
        _add_parameter(content, item, float(current.get(String(item["key"]), 0.0)))


func _add_parameter(parent: VBoxContainer, item: Dictionary, initial_value: float) -> void:
    var group := VBoxContainer.new()
    group.add_theme_constant_override("separation", 2)
    parent.add_child(group)

    var heading := HBoxContainer.new()
    group.add_child(heading)
    var label := Label.new()
    label.text = String(item["label"])
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.add_theme_font_size_override("font_size", 12)
    heading.add_child(label)

    var value_label := Label.new()
    value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    value_label.custom_minimum_size.x = 84.0
    value_label.add_theme_font_size_override("font_size", 11)
    heading.add_child(value_label)

    var controls := HBoxContainer.new()
    group.add_child(controls)
    var slider := HSlider.new()
    slider.min_value = float(item["min"])
    slider.max_value = float(item["max"])
    slider.step = float(item["step"])
    slider.value = clampf(initial_value, slider.min_value, slider.max_value)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    controls.add_child(slider)

    var spin := SpinBox.new()
    spin.min_value = slider.min_value
    spin.max_value = slider.max_value
    spin.step = slider.step
    spin.value = slider.value
    spin.custom_minimum_size.x = 90.0
    controls.add_child(spin)

    var key := String(item["key"])
    var unit := String(item["unit"])
    var step := float(item["step"])
    _controls_by_key[key] = {"slider": slider, "spin": spin, "label": value_label, "unit": unit, "step": step}
    _set_control_label(key, slider.value)
    slider.value_changed.connect(_on_parameter_changed.bind(key))
    spin.value_changed.connect(_on_parameter_changed.bind(key))


func _on_parameter_changed(value: float, key: String) -> void:
    if not _controls_by_key.has(key) or _vehicle == null:
        return
    var row: Dictionary = _controls_by_key[key]
    (row["slider"] as HSlider).set_value_no_signal(value)
    (row["spin"] as SpinBox).set_value_no_signal(value)
    _set_control_label(key, value)
    _vehicle.apply_runtime_tuning({key: value})


func _set_control_label(key: String, value: float) -> void:
    if not _controls_by_key.has(key):
        return
    var row: Dictionary = _controls_by_key[key]
    var step := float(row["step"])
    var digits := 0 if step >= 1.0 else (1 if step >= 0.1 else 2)
    (row["label"] as Label).text = String.num(value, digits) + " " + String(row["unit"])


func _sync_controls() -> void:
    if _vehicle == null:
        return
    var values := _vehicle.get_runtime_tuning()
    for key in _controls_by_key:
        if values.has(key):
            var row: Dictionary = _controls_by_key[key]
            var value := float(values[key])
            (row["slider"] as HSlider).set_value_no_signal(value)
            (row["spin"] as SpinBox).set_value_no_signal(value)
            _set_control_label(key, value)


func _reset_vehicle() -> void:
    if _vehicle == null:
        return
    _vehicle.reset_runtime_tuning()
    _sync_controls()


func _save_profile() -> void:
    var name := _profile_name.text.strip_edges()
    if name.is_empty():
        name = String(_vehicle.config.vehicle_id) + "_custom"
    name = name.replace("/", "_").replace("\\", "_")
    var file := ConfigFile.new()
    var error := file.load(PROFILE_PATH)
    if error != OK and error != ERR_FILE_NOT_FOUND:
        push_warning("Physics profile file could not be read.")
        return
    var section := "profiles/" + name
    file.set_value(section, "vehicle_id", String(_vehicle.config.vehicle_id))
    file.set_value(section, "vehicle", _vehicle.get_runtime_tuning())
    var save_error := file.save(PROFILE_PATH)
    if save_error != OK:
        push_warning("Physics profile could not be saved: " + error_string(save_error))
        return
    _refresh_profile_list(name)


func _refresh_profile_list(select_name: String = "") -> void:
    if _profile_selector == null:
        return
    _profile_selector.clear()
    var file := ConfigFile.new()
    if file.load(PROFILE_PATH) != OK:
        _profile_selector.add_item("Нет профилей")
        _profile_selector.set_item_disabled(0, true)
        return
    var names: Array[String] = []
    for section in file.get_sections():
        if section.begins_with("profiles/"):
            names.append(section.trim_prefix("profiles/"))
    names.sort()
    if names.is_empty():
        _profile_selector.add_item("Нет профилей")
        _profile_selector.set_item_disabled(0, true)
        return
    for name in names:
        _profile_selector.add_item(name)
    if not select_name.is_empty():
        var index := names.find(select_name)
        if index >= 0:
            _profile_selector.select(index)


func _load_profile() -> void:
    if _profile_selector == null or _profile_selector.item_count == 0 or _profile_selector.selected < 0:
        return
    var name := _profile_selector.get_item_text(_profile_selector.selected)
    if name == "Нет профилей":
        return
    var file := ConfigFile.new()
    if file.load(PROFILE_PATH) != OK:
        return
    var section := "profiles/" + name
    if String(file.get_value(section, "vehicle_id", "")) != String(_vehicle.config.vehicle_id):
        push_warning("Профиль сохранён для другого автомобиля.")
        return
    _vehicle.apply_runtime_tuning(file.get_value(section, "vehicle", {}))
    _sync_controls()


func _process(_delta: float) -> void:
    if _vehicle == null or _diagnostic_label == null:
        return
    var data := _vehicle.get_telemetry()
    if data.is_empty():
        return
    _diagnostic_label.text = "Скорость: %.0f км/ч  |  Обороты: %.0f  |  Снос: %.1f°  |  Занос: %.0f%%" % [
        float(data.get("speed_kmh", 0.0)),
        float(data.get("engine_rpm", 0.0)),
        float(data.get("slip_angle_deg", 0.0)),
        float(data.get("drift_amount", 0.0)) * 100.0,
    ]


func _start_diagnostic_recording() -> void:
    if _recording_file != null or _vehicle == null:
        return
    var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
    _recording_path = "user://arcade_vehicle_%s.csv" % stamp
    _recording_file = FileAccess.open(_recording_path, FileAccess.WRITE)
    if _recording_file == null:
        _recording_status_label.text = "Не удалось создать CSV: " + error_string(FileAccess.get_open_error())
        return
    _recording_started_usec = Time.get_ticks_usec()
    _recording_sample_index = 0
    _recording_file.store_line("sample,elapsed_s,speed_kmh,engine_rpm,gear,throttle,brake,handbrake,steering,slip_angle_deg,drift_amount,yaw_rate_rad_s,grounded")
    _record_start_button.disabled = true
    _record_stop_button.disabled = false
    _recording_status_label.text = "Идёт запись: " + _recording_path


func _stop_diagnostic_recording() -> void:
    if _recording_file == null:
        return
    _recording_file.flush()
    _recording_file.close()
    _recording_file = null
    _record_start_button.disabled = false
    _record_stop_button.disabled = true
    _recording_status_label.text = "Сохранено: " + ProjectSettings.globalize_path(_recording_path) + " · строк: %d" % _recording_sample_index


func _on_vehicle_telemetry_updated(data: Dictionary) -> void:
    if _recording_file == null:
        return
    var elapsed := float(Time.get_ticks_usec() - _recording_started_usec) / 1000000.0
    _recording_file.store_line(",".join(PackedStringArray([
        str(_recording_sample_index),
        "%.6f" % elapsed,
        "%.4f" % float(data.get("speed_kmh", 0.0)),
        "%.2f" % float(data.get("engine_rpm", 0.0)),
        String(data.get("gear", "1")),
        "%.4f" % float(data.get("throttle", 0.0)),
        "%.4f" % float(data.get("brake", 0.0)),
        "%.4f" % float(data.get("handbrake", 0.0)),
        "%.4f" % float(data.get("steering", 0.0)),
        "%.4f" % float(data.get("slip_angle_deg", 0.0)),
        "%.4f" % float(data.get("drift_amount", 0.0)),
        "%.4f" % float(data.get("yaw_rate_rad_s", 0.0)),
        "1" if bool(data.get("grounded", false)) else "0",
    ])))
    _recording_sample_index += 1
    if _recording_sample_index % 120 == 0:
        _recording_file.flush()


func _notification(what: int) -> void:
    if what == NOTIFICATION_PREDELETE:
        if _recording_file != null:
            _stop_diagnostic_recording()
        if _panel != null and _panel.visible:
            Input.mouse_mode = _previous_mouse_mode
