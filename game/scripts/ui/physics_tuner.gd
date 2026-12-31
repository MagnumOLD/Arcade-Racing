extends CanvasLayer

const PROFILE_PATH := "user://physics_tuner_profiles.cfg"
const VEHICLE_SETTINGS_DIRECTORY := "user://physics_tuner_vehicles"

var _vehicle: VehicleController
var _panel: PanelContainer
var _profile_selector: OptionButton
var _profile_name: LineEdit
var _controls_by_key: Dictionary = {}
var _diagnostic_labels: Dictionary = {}
var _recording_file: FileAccess
var _recording_started_usec: int = 0
var _recording_sample_index: int = 0
var _recording_path: String = ""
var _recording_status_label: Label
var _record_start_button: Button
var _record_stop_button: Button
var _previous_mouse_mode: int = Input.MOUSE_MODE_VISIBLE
var _vehicle_save_timer: Timer

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    layer = 30

func bind_vehicle(vehicle: VehicleController) -> void:
    _vehicle = vehicle
    _load_vehicle_settings()
    _create_vehicle_save_timer()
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
    _panel.position = Vector2(24.0, 64.0)
    _panel.custom_minimum_size = Vector2(410.0, 600.0)
    _panel.visible = false
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.045, 0.06, 0.97)
    style.border_color = Color(0.18, 0.24, 0.31, 1.0)
    style.set_border_width_all(1)
    style.set_corner_radius_all(8)
    style.set_content_margin_all(12.0)
    _panel.add_theme_stylebox_override("panel", style)
    root.add_child(_panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 7)
    _panel.add_child(column)

    var header := HBoxContainer.new()
    column.add_child(header)
    var title := Label.new()
    title.text = "VEHICLE PHYSICS TUNER"
    title.add_theme_font_size_override("font_size", 18)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(title)
    var live := Label.new()
    live.text = "LIVE"
    live.add_theme_color_override("font_color", Color(0.35, 0.9, 0.58))
    header.add_child(live)

    var vehicle_label := Label.new()
    vehicle_label.text = "АВТОМОБИЛЬ • " + _vehicle.config.display_name
    vehicle_label.add_theme_font_size_override("font_size", 11)
    column.add_child(vehicle_label)

    var summary := Label.new()
    summary.text = "Ожидание телеметрии"
    summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    column.add_child(summary)
    _diagnostic_labels["summary"] = summary

    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    column.add_child(scroll)
    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation", 6)
    scroll.add_child(content)

    var values := _vehicle.get_runtime_tuning()
    _add_section_title(content, "КУЗОВ И ДВИЖЕНИЕ")
    _add_parameter(content, "Масса", "mass_kg", 700.0, 2600.0, 10.0, values.mass_kg, "кг")
    _add_parameter(content, "Центр масс X", "center_of_mass_x_m", -1.0, 1.0, 0.01, values.center_of_mass_x_m, "м")
    _add_parameter(content, "Центр масс Y", "center_of_mass_y_m", -1.0, 0.5, 0.01, values.center_of_mass_y_m, "м")
    _add_parameter(content, "Центр масс Z", "center_of_mass_z_m", -1.5, 1.5, 0.01, values.center_of_mass_z_m, "м")
    _add_parameter(content, "Линейное сопротивление", "linear_damp", 0.0, 2.0, 0.01, values.linear_damp, "")
    _add_parameter(content, "Угловое сопротивление", "angular_damp", 0.0, 3.0, 0.01, values.angular_damp, "")
    _add_parameter(content, "Сопротивление воздуха", "drag_coefficient", 0.1, 1.5, 0.01, values.drag_coefficient, "")
    _add_parameter(content, "Площадь кузова", "frontal_area_m2", 1.0, 4.0, 0.01, values.frontal_area_m2, "м²")
    _add_parameter(content, "Прижимная сила", "downforce_coefficient", 0.0, 2.5, 0.01, values.downforce_coefficient, "")

    _add_section_title(content, "КОНТАКТ С ДОРОГОЙ")
    _add_parameter(content, "Длина подвески", "suspension_rest_length_m", 0.2, 0.6, 0.01, values.suspension_rest_length_m, "м")
    _add_parameter(content, "Ход сжатия", "suspension_compression_travel_m", 0.04, 0.25, 0.01, values.suspension_compression_travel_m, "м")
    _add_parameter(content, "Ход отбоя", "suspension_rebound_travel_m", 0.03, 0.2, 0.01, values.suspension_rebound_travel_m, "м")
    _add_parameter(content, "Жёсткость опоры", "suspension_spring_stiffness_n_m", 10000.0, 80000.0, 500.0, values.suspension_spring_stiffness_n_m, "Н/м")
    _add_parameter(content, "Гашение колебаний", "suspension_damping_n_s_m", 500.0, 12000.0, 100.0, values.suspension_damping_n_s_m, "Н·с/м")
    _add_parameter(content, "Предел опорной силы", "suspension_force_limit_multiplier", 1.0, 4.0, 0.05, values.suspension_force_limit_multiplier, "×")

    _add_section_title(content, "ШИНЫ И СЦЕПЛЕНИЕ")
    _add_parameter(content, "Сцепление передних и задних шин", "tire_static_friction", 0.5, 2.0, 0.01, values.tire_static_friction, "μ")
    _add_parameter(content, "Сцепление при скольжении", "tire_sliding_friction", 0.3, 2.0, 0.01, values.tire_sliding_friction, "μ")
    _add_parameter(content, "Сцепление на большом угле", "tire_high_slip_lateral_grip_ratio", 0.3, 1.0, 0.01, values.tire_high_slip_lateral_grip_ratio, "×")
    _add_parameter(content, "Угол пикового сцепления", "tire_peak_slip_angle_rad", 0.03, 0.35, 0.005, values.tire_peak_slip_angle_rad, "рад")
    _add_parameter(content, "Угол развитого скольжения", "tire_slide_angle_rad", 0.08, 1.2, 0.01, values.tire_slide_angle_rad, "рад")
    _add_parameter(content, "Пиковое продольное скольжение", "tire_peak_slip_ratio", 0.01, 0.5, 0.005, values.tire_peak_slip_ratio, "×")
    _add_parameter(content, "Продольное скольжение после пика", "tire_slide_slip_ratio", 0.1, 2.0, 0.01, values.tire_slide_slip_ratio, "×")
    _add_parameter(content, "Чувствительность к нагрузке", "tire_load_sensitivity", 0.0, 0.3, 0.005, values.tire_load_sensitivity, "×")
    _add_parameter(content, "Сцепление передней оси", "front_tire_grip_multiplier", 0.5, 1.8, 0.01, values.front_tire_grip_multiplier, "×")
    _add_parameter(content, "Сцепление задней оси", "rear_tire_grip_multiplier", 0.5, 1.8, 0.01, values.rear_tire_grip_multiplier, "×")
    _add_parameter(content, "Ослабление задних шин ручником", "handbrake_grip_multiplier", 0.1, 1.0, 0.01, values.handbrake_grip_multiplier, "×")

    _add_section_title(content, "РУЛЕВОЕ УПРАВЛЕНИЕ")
    _add_parameter(content, "Максимальный угол руля", "max_steer_angle_rad", 0.1, 0.8, 0.01, values.max_steer_angle_rad, "рад")
    _add_parameter(content, "Ограничение на скорости", "high_speed_steer_factor", 0.1, 1.0, 0.01, values.high_speed_steer_factor, "×")
    _add_parameter(content, "Скорость поворота колёс", "steering_rate_deg_s", 30.0, 360.0, 1.0, values.steering_rate_deg_s, "°/с")
    _add_parameter(content, "Скорость полного ограничения руля", "steering_speed_reference_mps", 20.0, 120.0, 1.0, values.steering_speed_reference_mps, "м/с")

    _add_section_title(content, "ПРИВОД И ДИФФЕРЕНЦИАЛ")
    _add_parameter(content, "Блокировка заднего дифференциала", "rear_differential_locking_strength", 0.0, 1.0, 0.01, values.rear_differential_locking_strength, "×")
    _add_parameter(content, "Инерция колеса", "wheel_inertia_kg_m2", 0.2, 5.0, 0.05, values.wheel_inertia_kg_m2, "кг·м²")
    _add_parameter(content, "Скорость отклика оборотов", "engine_rpm_response", 1.0, 20.0, 0.1, values.engine_rpm_response, "×")
    _add_parameter(content, "Множитель момента", "engine_torque_multiplier", 0.5, 2.5, 0.01, values.engine_torque_multiplier, "×")
    _add_parameter(content, "Обороты холостого хода", "idle_rpm", 500.0, 2000.0, 50.0, values.idle_rpm, "об/мин")
    _add_parameter(content, "Предельные обороты", "redline_rpm", 3000.0, 15000.0, 100.0, values.redline_rpm, "об/мин")
    _add_parameter(content, "Обороты переключения вверх", "shift_up_rpm", 1000.0, 15000.0, 100.0, values.shift_up_rpm, "об/мин")
    _add_parameter(content, "Обороты переключения вниз", "shift_down_rpm", 500.0, 12000.0, 100.0, values.shift_down_rpm, "об/мин")
    _add_parameter(content, "Время переключения", "shift_time_s", 0.05, 1.5, 0.01, values.shift_time_s, "с")
    _add_parameter(content, "Сохранение тяги при переключении", "shift_torque_retention", 0.5, 1.0, 0.01, values.shift_torque_retention, "×")
    _add_parameter(content, "Главная пара", "final_drive_ratio", 1.0, 8.0, 0.01, values.final_drive_ratio, "×")
    _add_parameter(content, "Эффективность тяги", "drivetrain_efficiency", 0.5, 1.0, 0.01, values.drivetrain_efficiency, "×")
    for gear_index in range(_vehicle.config.gear_ratios.size()):
        var key := "gear_ratio_%d" % (gear_index + 1)
        _add_parameter(content, "Передача %d" % (gear_index + 1), key, 0.5, 5.0, 0.01, values[key], "×")
    for curve_index in range(_vehicle.config.torque_nm_points.size()):
        var key := "torque_curve_%d_nm" % (curve_index + 1)
        var rpm := _vehicle.config.torque_rpm_points[curve_index] if curve_index < _vehicle.config.torque_rpm_points.size() else 0.0
        _add_parameter(content, "Момент при %.0f об/мин" % rpm, key, 0.0, 600.0, 1.0, values[key], "Н·м")

    _add_section_title(content, "ТОРМОЗА")
    _add_parameter(content, "Распределение тормозов вперёд", "front_brake_bias", 0.4, 0.8, 0.01, values.front_brake_bias, "×")
    _add_parameter(content, "Момент рабочего тормоза", "max_brake_torque_nm", 1000.0, 10000.0, 50.0, values.max_brake_torque_nm, "Н·м")
    _add_parameter(content, "Момент ручного тормоза", "handbrake_torque_nm", 500.0, 8000.0, 50.0, values.handbrake_torque_nm, "Н·м")

    _add_section_title(content, "ДИАГНОСТИКА КОЛЁС")
    for index in range(4):
        var label := Label.new()
        label.text = "Колесо %d: ожидание" % (index + 1)
        label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        _diagnostic_labels["wheel_%d" % index] = label
        content.add_child(label)

    var footer := HBoxContainer.new()
    column.add_child(footer)
    var reset := Button.new()
    reset.text = "Сбросить"
    reset.pressed.connect(_reset_vehicle)
    footer.add_child(reset)
    var close := Button.new()
    close.text = "Закрыть  F6"
    close.pressed.connect(func(): set_panel_open(false))
    footer.add_child(close)

    var profile_row := HBoxContainer.new()
    column.add_child(profile_row)
    _profile_name = LineEdit.new()
    _profile_name.placeholder_text = "Имя профиля"
    _profile_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    profile_row.add_child(_profile_name)
    var save_profile := Button.new()
    save_profile.text = "Сохранить профиль"
    save_profile.pressed.connect(_save_profile)
    profile_row.add_child(save_profile)
    _profile_selector = OptionButton.new()
    column.add_child(_profile_selector)
    var load_profile := Button.new()
    load_profile.text = "Загрузить профиль"
    load_profile.pressed.connect(_load_profile)
    column.add_child(load_profile)

    var record_row := HBoxContainer.new()
    column.add_child(record_row)
    _record_start_button = Button.new()
    _record_start_button.text = "Запись CSV"
    _record_start_button.pressed.connect(_start_diagnostic_recording)
    record_row.add_child(_record_start_button)
    _record_stop_button = Button.new()
    _record_stop_button.text = "Остановить"
    _record_stop_button.disabled = true
    _record_stop_button.pressed.connect(_stop_diagnostic_recording)
    record_row.add_child(_record_stop_button)
    _recording_status_label = Label.new()
    _recording_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    column.add_child(_recording_status_label)

func _process(_delta: float) -> void:
    if _panel == null or not _panel.visible or _vehicle == null:
        return
    var data := _vehicle.get_telemetry()
    if data.is_empty():
        return
    var summary := _diagnostic_labels.get("summary") as Label
    if summary != null:
        summary.text = "Скорость: %.0f км/ч | Снос: %.1f° | Рыскание: %.2f рад/с | Передача: %s | Обороты: %.0f" % [
            float(data.get("speed_kmh", 0.0)),
            float(data.get("slip_angle_deg", 0.0)),
            float(data.get("yaw_rate_rad_s", 0.0)),
            String(data.get("gear", "1")),
            float(data.get("engine_rpm", 0.0))
        ]
    var details: Array = data.get("wheel_contact_details", [])
    for index in range(4):
        var label := _diagnostic_labels.get("wheel_%d" % index) as Label
        if label == null:
            continue
        if index >= details.size() or not details[index] is Dictionary:
            label.text = "Колесо %d: нет данных" % (index + 1)
            continue
        var wheel: Dictionary = details[index]
        label.text = "%s | сжатие %.1f см | опора %.0f Н | вращение %.1f рад/с | %s" % [
            String(wheel.get("name", "W%d" % (index + 1))),
            float(wheel.get("compression_m", 0.0)) * 100.0,
            float(wheel.get("normal_load_n", 0.0)),
            float(wheel.get("omega_rad_s", 0.0)),
            "контакт" if bool(wheel.get("contact", false)) else "нет контакта"
        ] + " | прод. %.0f Н | бок. %.0f Н | сцепл. %.0f%%" % [
            float(wheel.get("longitudinal_force_n", 0.0)),
            float(wheel.get("lateral_force_n", 0.0)),
            float(wheel.get("grip_usage", 0.0)) * 100.0
        ]

func _add_section_title(parent: VBoxContainer, title_text: String) -> void:
    var label := Label.new()
    label.text = title_text
    label.add_theme_font_size_override("font_size", 11)
    label.add_theme_color_override("font_color", Color(0.48, 0.72, 0.9))
    parent.add_child(label)

func _add_parameter(parent: VBoxContainer, label_text: String, key: String, minimum: float, maximum: float, step: float, initial_value: float, unit: String) -> void:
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
    value_label.text = _format_value(initial_value, step, unit)
    value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    value_label.custom_minimum_size.x = 82.0
    heading.add_child(value_label)
    var controls := HBoxContainer.new()
    group.add_child(controls)
    var slider := HSlider.new()
    slider.min_value = minimum
    slider.max_value = maximum
    slider.step = step
    slider.value = clampf(initial_value, minimum, maximum)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    controls.add_child(slider)
    var spin := SpinBox.new()
    spin.min_value = minimum
    spin.max_value = maximum
    spin.step = step
    spin.value = clampf(initial_value, minimum, maximum)
    spin.custom_minimum_size.x = 88.0
    controls.add_child(spin)
    _controls_by_key[key] = {"slider": slider, "spin": spin, "label": value_label, "unit": unit, "step": step}
    slider.value_changed.connect(_on_parameter_changed.bind(key))
    spin.value_changed.connect(_on_parameter_changed.bind(key))

func _format_value(value: float, step: float, unit: String) -> String:
    var digits := 0
    if step < 1.0:
        digits = 1 if step >= 0.1 else 2
    return String.num(value, digits) + (" " + unit if not unit.is_empty() else "")

func _on_parameter_changed(value: float, key: String) -> void:
    if not _controls_by_key.has(key):
        return
    var row: Dictionary = _controls_by_key[key]
    (row.slider as HSlider).set_value_no_signal(value)
    (row.spin as SpinBox).set_value_no_signal(value)
    (row.label as Label).text = _format_value(value, float(row.step), String(row.unit))
    if _vehicle != null:
        _vehicle.apply_runtime_tuning({key: value})
        _sync_vehicle_controls()
        _schedule_vehicle_save()

func _sync_vehicle_controls() -> void:
    if _vehicle == null:
        return
    var values := _vehicle.get_runtime_tuning()
    for key in _controls_by_key:
        if values.has(key):
            var row: Dictionary = _controls_by_key[key]
            var value := float(values[key])
            (row.slider as HSlider).set_value_no_signal(value)
            (row.spin as SpinBox).set_value_no_signal(value)
            (row.label as Label).text = _format_value(value, float(row.step), String(row.unit))

func _reset_vehicle() -> void:
    if _vehicle == null:
        return
    _vehicle.reset_runtime_tuning()
    _sync_vehicle_controls()
    _schedule_vehicle_save()

func _save_profile() -> void:
    var name := _profile_name.text.strip_edges()
    if name.is_empty():
        name = String(_vehicle.config.vehicle_id) + "_custom"
    name = name.replace("/", "_").replace("\\", "_")
    var section := "profiles/" + name
    var file := ConfigFile.new()
    var error := file.load(PROFILE_PATH)
    if error != OK and error != ERR_FILE_NOT_FOUND:
        push_warning("Physics profile file could not be read.")
        return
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
        _profile_selector.add_item("Нет сохранённых профилей")
        _profile_selector.set_item_disabled(0, true)
        return
    var names: Array[String] = []
    for section in file.get_sections():
        if section.begins_with("profiles/"):
            names.append(section.trim_prefix("profiles/"))
    names.sort()
    if names.is_empty():
        _profile_selector.add_item("Нет сохранённых профилей")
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
    if name.begins_with("Нет "):
        return
    var file := ConfigFile.new()
    if file.load(PROFILE_PATH) != OK:
        return
    var section := "profiles/" + name
    if String(file.get_value(section, "vehicle_id", "")) != String(_vehicle.config.vehicle_id):
        push_warning("This profile belongs to another vehicle.")
        return
    _vehicle.apply_runtime_tuning(file.get_value(section, "vehicle", {}))
    _sync_vehicle_controls()
    _schedule_vehicle_save()

func _start_diagnostic_recording() -> void:
    if _recording_file != null or _vehicle == null or _vehicle.config == null:
        return
    var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
    _recording_path = "user://rx7_arcade_diagnostics_%s.csv" % stamp
    _recording_file = FileAccess.open(_recording_path, FileAccess.WRITE)
    if _recording_file == null:
        _recording_path = ""
        return
    _recording_started_usec = Time.get_ticks_usec()
    _recording_sample_index = 0
    _recording_file.store_line("# Arcade Racing new wheel-based physics")
    _recording_file.store_line("# vehicle_id," + String(_vehicle.config.vehicle_id))
    _recording_file.store_line("# runtime_tuning," + JSON.stringify(_vehicle.get_runtime_tuning()))
    _recording_file.store_line("sample,elapsed_s,speed_kmh,forward_speed_mps,linear_speed_mps,slip_angle_deg,yaw_rate_rad_s,contact_factor,engine_rpm,gear,throttle,brake,handbrake,steering,wheel_contacts,drive_torque_nm,differential_left_torque_nm,differential_right_torque_nm,drive_acceleration_mps2,brake_deceleration_mps2,wheel_contact_details_json")
    _recording_file.flush()
    _record_start_button.disabled = true
    _record_stop_button.disabled = false
    _recording_status_label.text = "ИДЁТ ЗАПИСЬ"

func _stop_diagnostic_recording() -> void:
    if _recording_file == null:
        return
    _recording_file.flush()
    _recording_file.close()
    _recording_file = null
    _record_start_button.disabled = false
    _record_stop_button.disabled = true
    _recording_status_label.text = "Файл сохранён: " + ProjectSettings.globalize_path(_recording_path)

func _on_vehicle_telemetry_updated(data: Dictionary) -> void:
    if _recording_file == null:
        return
    var elapsed := float(Time.get_ticks_usec() - _recording_started_usec) / 1000000.0
    var wheel_details_csv := "\"" + JSON.stringify(data.get("wheel_contact_details", [])).replace("\"", "\"\"") + "\""
    _recording_file.store_line(",".join([
        str(_recording_sample_index),
        "%.6f" % elapsed,
        "%.6f" % float(data.get("speed_kmh", 0.0)),
        "%.6f" % float(data.get("forward_speed_mps", 0.0)),
        "%.6f" % float(data.get("linear_speed_mps", 0.0)),
        "%.6f" % float(data.get("slip_angle_deg", 0.0)),
        "%.6f" % float(data.get("yaw_rate_rad_s", 0.0)),
        "%.4f" % float(data.get("contact_factor", 0.0)),
        "%.2f" % float(data.get("engine_rpm", 0.0)),
        String(data.get("gear", "1")),
        "%.4f" % float(data.get("throttle", 0.0)),
        "%.4f" % float(data.get("brake", 0.0)),
        "%.4f" % float(data.get("handbrake", 0.0)),
        "%.4f" % float(data.get("steering", 0.0)),
        str(int(data.get("wheel_contacts", 0))),
        "%.4f" % float(data.get("drive_torque_nm", 0.0)),
        "%.4f" % float(data.get("differential_left_torque_nm", 0.0)),
        "%.4f" % float(data.get("differential_right_torque_nm", 0.0)),
        "%.4f" % float(data.get("drive_acceleration_mps2", 0.0)),
        "%.4f" % float(data.get("brake_deceleration_mps2", 0.0)),
        wheel_details_csv
    ]))
    _recording_sample_index += 1
    if _recording_sample_index % 120 == 0:
        _recording_file.flush()
    _recording_status_label.text = "ИДЁТ ЗАПИСЬ — %d кадров" % _recording_sample_index

func _create_vehicle_save_timer() -> void:
    if _vehicle_save_timer != null:
        return
    _vehicle_save_timer = Timer.new()
    _vehicle_save_timer.one_shot = true
    _vehicle_save_timer.wait_time = 0.5
    _vehicle_save_timer.timeout.connect(_save_vehicle_settings)
    add_child(_vehicle_save_timer)

func _vehicle_settings_path() -> String:
    if _vehicle == null or _vehicle.config == null:
        return ""
    return VEHICLE_SETTINGS_DIRECTORY + "/" + String(_vehicle.config.vehicle_id) + ".cfg"

func _load_vehicle_settings() -> void:
    if _vehicle == null:
        return
    var file := ConfigFile.new()
    var error := file.load(_vehicle_settings_path())
    if error == ERR_FILE_NOT_FOUND:
        return
    if error != OK or String(file.get_value("vehicle", "vehicle_id", "")) != String(_vehicle.config.vehicle_id):
        return
    _vehicle.apply_runtime_tuning(file.get_value("vehicle", "values", {}))

func _schedule_vehicle_save() -> void:
    if _vehicle_save_timer != null:
        _vehicle_save_timer.start()

func _save_vehicle_settings() -> void:
    if _vehicle == null:
        return
    var directory := ProjectSettings.globalize_path(VEHICLE_SETTINGS_DIRECTORY)
    var error := DirAccess.make_dir_recursive_absolute(directory)
    if error != OK:
        push_warning("Could not create vehicle tuning directory: " + error_string(error))
        return
    var file := ConfigFile.new()
    file.set_value("vehicle", "vehicle_id", String(_vehicle.config.vehicle_id))
    file.set_value("vehicle", "values", _vehicle.get_runtime_tuning())
    error = file.save(_vehicle_settings_path())
    if error != OK:
        push_warning("Could not save vehicle tuning: " + error_string(error))

func _notification(what: int) -> void:
    if what == NOTIFICATION_PREDELETE:
        _save_vehicle_settings()
        if _recording_file != null:
            _stop_diagnostic_recording()
        if _panel != null and _panel.visible:
            Input.mouse_mode = _previous_mouse_mode
