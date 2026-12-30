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
    _panel.custom_minimum_size = Vector2(390.0, 520.0)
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
    vehicle_label.text = "VEHICLE  •  " + _vehicle.config.display_name
    vehicle_label.add_theme_font_size_override("font_size", 11)
    vehicle_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.78))
    column.add_child(vehicle_label)

    var tabs := TabContainer.new()
    tabs.name = "PhysicsTabs"
    tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
    tabs.custom_minimum_size = Vector2(360.0, 300.0)
    column.add_child(tabs)

    var current := _vehicle.get_runtime_tuning()

    var general_scroll := _create_tab_scroll("Общие", tabs)
    var general_box := _create_tab_content(general_scroll)
    _add_section_title(general_box, "КУЗОВ")
    _add_parameter(general_box, "Масса", "mass_kg", 700.0, 2600.0, 10.0, float(current.mass_kg), "кг", false)
    _add_parameter(general_box, "Центр масс X", "center_of_mass_x_m", -1.0, 1.0, 0.01, float(current.center_of_mass_x_m), "м", false)
    _add_parameter(general_box, "Центр масс Y", "center_of_mass_y_m", -1.0, 0.5, 0.01, float(current.center_of_mass_y_m), "м", false)
    _add_parameter(general_box, "Центр масс Z", "center_of_mass_z_m", -1.5, 1.5, 0.01, float(current.center_of_mass_z_m), "м", false)
    _add_parameter(general_box, "Линейное сопротивление", "linear_damp", 0.0, 2.0, 0.01, float(current.linear_damp), "", false)
    _add_parameter(general_box, "Угловое сопротивление", "angular_damp", 0.0, 3.0, 0.01, float(current.angular_damp), "", false)
    _add_section_title(general_box, "ГАБАРИТЫ КОЛЛИЗИИ")
    _add_parameter(general_box, "Ширина", "collision_size_x_m", 0.5, 3.0, 0.01, float(current.collision_size_x_m), "м", false)
    _add_parameter(general_box, "Высота", "collision_size_y_m", 0.2, 2.0, 0.01, float(current.collision_size_y_m), "м", false)
    _add_parameter(general_box, "Длина", "collision_size_z_m", 1.0, 6.0, 0.01, float(current.collision_size_z_m), "м", false)
    _add_section_title(general_box, "ДИНАМИКА КОЛЁС")
    _add_parameter(general_box, "Инерция колеса", "wheel_inertia_kg_m2", 0.1, 10.0, 0.05, float(current.wheel_inertia_kg_m2), "кг·м²", false)
    _add_section_title(general_box, "ФИЗИКА МИРА")
    var world := PhysicsRuntimeConfig.get_world_values()
    _add_parameter(general_box, "Гравитация", "gravity_mps2", 4.0, 15.0, 0.1, float(world.gravity_mps2), "м/с²", true)
    _add_parameter(general_box, "Сцепление поверхностей", "surface_grip_multiplier", 0.5, 1.5, 0.01, float(world.surface_grip_multiplier), "×", true)
    _add_parameter(general_box, "Плотность воздуха", "air_density_multiplier", 0.5, 1.5, 0.01, float(world.air_density_multiplier), "×", true)
    general_box.add_child(_create_note("Параметры мира действуют на все автомобили в текущем заезде. Геометрия колёс и положение точек их крепления требуют пересборки автомобиля, поэтому здесь не редактируются в реальном времени."))
    var reset_world := Button.new()
    reset_world.text = "Сбросить физику мира"
    reset_world.pressed.connect(_reset_world)
    general_box.add_child(reset_world)
    _add_reset_button(general_box, ["mass_kg", "center_of_mass_x_m", "center_of_mass_y_m", "center_of_mass_z_m", "linear_damp", "angular_damp", "collision_size_x_m", "collision_size_y_m", "collision_size_z_m", "wheel_inertia_kg_m2"])

    var engine_scroll := _create_tab_scroll("Двигатель", tabs)
    var engine_box := _create_tab_content(engine_scroll)
    _add_section_title(engine_box, "ОТДАЧА ДВИГАТЕЛЯ")
    _add_parameter(engine_box, "Множитель крутящего момента", "engine_torque_multiplier", 0.5, 2.0, 0.01, float(current.engine_torque_multiplier), "×", false)
    _add_parameter(engine_box, "Обороты холостого хода", "idle_rpm", 500.0, 2000.0, 50.0, float(current.idle_rpm), "об/мин", false)
    _add_parameter(engine_box, "Максимальные обороты", "redline_rpm", 3000.0, 15000.0, 100.0, float(current.redline_rpm), "об/мин", false)
    _add_parameter(engine_box, "Торможение двигателем", "engine_braking_nm", 0.0, 300.0, 5.0, float(current.engine_braking_nm), "Н·м", false)
    _add_parameter(engine_box, "Скорость реакции оборотов", "engine_rpm_response", 1.0, 20.0, 0.1, float(current.engine_rpm_response), "×", false)
    _add_section_title(engine_box, "КРИВАЯ КРУТЯЩЕГО МОМЕНТА")
    for curve_index in range(_vehicle.config.torque_nm_points.size()):
        var curve_key := "torque_curve_%d_nm" % (curve_index + 1)
        var curve_rpm := _vehicle.config.torque_rpm_points[curve_index] if curve_index < _vehicle.config.torque_rpm_points.size() else 0.0
        _add_parameter(engine_box, "Момент при %.0f об/мин" % curve_rpm, curve_key, 0.0, 600.0, 1.0, float(current[curve_key]), "Н·м", false)
    _add_reset_button(engine_box, ["engine_torque_multiplier", "idle_rpm", "redline_rpm", "engine_braking_nm", "engine_rpm_response"] + _get_indexed_keys(current, "torque_curve_"))

    var transmission_scroll := _create_tab_scroll("Трансмиссия", tabs)
    var transmission_box := _create_tab_content(transmission_scroll)
    _add_section_title(transmission_box, "ПЕРЕДАЧИ")
    for gear_index in range(_vehicle.config.gear_ratios.size()):
        var gear_key := "gear_ratio_%d" % (gear_index + 1)
        _add_parameter(transmission_box, "Передача %d" % (gear_index + 1), gear_key, 0.5, 5.0, 0.01, float(current[gear_key]), "×", false)
    _add_section_title(transmission_box, "ОБЩИЕ ПАРАМЕТРЫ")
    _add_parameter(transmission_box, "Главная пара", "final_drive_ratio", 1.0, 8.0, 0.01, float(current.final_drive_ratio), "×", false)
    _add_parameter(transmission_box, "Передаточное число задней", "reverse_gear_ratio", 1.0, 6.0, 0.01, float(current.reverse_gear_ratio), "×", false)
    _add_parameter(transmission_box, "Эффективность трансмиссии", "drivetrain_efficiency", 0.5, 1.0, 0.01, float(current.drivetrain_efficiency), "×", false)
    _add_parameter(transmission_box, "Время переключения", "shift_time_s", 0.05, 1.5, 0.01, float(current.shift_time_s), "с", false)
    _add_parameter(transmission_box, "Сохранение тяги при переключении", "shift_torque_retention", 0.5, 1.0, 0.01, float(current.shift_torque_retention), "×", false)
    _add_parameter(transmission_box, "Обороты повышения", "shift_up_rpm", 1000.0, 15000.0, 100.0, float(current.shift_up_rpm), "об/мин", false)
    _add_parameter(transmission_box, "Обороты понижения", "shift_down_rpm", 500.0, 12000.0, 100.0, float(current.shift_down_rpm), "об/мин", false)
    _add_reset_button(transmission_box, ["final_drive_ratio", "reverse_gear_ratio", "drivetrain_efficiency", "shift_time_s", "shift_torque_retention", "shift_up_rpm", "shift_down_rpm"] + _get_indexed_keys(current, "gear_ratio_"))

    var differential_scroll := _create_tab_scroll("Дифференциал", tabs)
    var differential_box := _create_tab_content(differential_scroll)
    _add_section_title(differential_box, "БЛОКИРОВКИ")
    _add_parameter(differential_box, "Передний дифференциал", "front_differential_locking_percent", 0.0, 100.0, 1.0, float(current.front_differential_locking_percent), "%", false)
    _add_parameter(differential_box, "Задний дифференциал", "rear_differential_locking_percent", 0.0, 100.0, 1.0, float(current.rear_differential_locking_percent), "%", false)
    _add_parameter(differential_box, "Центральный дифференциал", "center_differential_locking_percent", 0.0, 100.0, 1.0, float(current.center_differential_locking_percent), "%", false)
    _add_reset_button(differential_box, ["front_differential_locking_percent", "rear_differential_locking_percent", "center_differential_locking_percent"])

    var suspension_scroll := _create_tab_scroll("Подвеска", tabs)
    var suspension_box := _create_tab_content(suspension_scroll)
    if _vehicle.config.suspension_mode == VehicleConfig.SuspensionMode.SPRING_DAMPER:
        _add_section_title(suspension_box, "ПРУЖИНЫ И АМОРТИЗАТОРЫ")
        _add_parameter(suspension_box, "Длина в покое", "suspension_rest_length_m", 0.25, 0.50, 0.005, float(current.suspension_rest_length_m), "м", false)
        _add_parameter(suspension_box, "Ход сжатия", "suspension_compression_travel_m", 0.05, 0.20, 0.005, float(current.suspension_compression_travel_m), "м", false)
        _add_parameter(suspension_box, "Ход отбоя", "suspension_rebound_travel_m", 0.03, 0.15, 0.005, float(current.suspension_rebound_travel_m), "м", false)
        _add_parameter(suspension_box, "Жёсткость пружины", "suspension_spring_stiffness_n_m", 12000.0, 65000.0, 500.0, float(current.suspension_spring_stiffness_n_m), "Н/м", false)
        _add_parameter(suspension_box, "Демпфирование", "suspension_damping_n_s_m", 500.0, 10000.0, 100.0, float(current.suspension_damping_n_s_m), "Н·с/м", false)
        _add_reset_button(suspension_box, ["suspension_rest_length_m", "suspension_compression_travel_m", "suspension_rebound_travel_m", "suspension_spring_stiffness_n_m", "suspension_damping_n_s_m"])
    else:
        _add_section_title(suspension_box, "АРКАДНАЯ ПОСАДКА")
        _add_parameter(suspension_box, "Дорожный просвет", "ride_height_m", 0.4, 1.0, 0.01, float(current.ride_height_m), "м", false)
        _add_parameter(suspension_box, "Сглаживание высоты", "ride_height_smoothing", 1.0, 30.0, 0.5, float(current.ride_height_smoothing), "×", false)
        _add_reset_button(suspension_box, ["ride_height_m", "ride_height_smoothing"])

    var tires_scroll := _create_tab_scroll("Шины", tabs)
    var tires_box := _create_tab_content(tires_scroll)
    _add_section_title(tires_box, "СЦЕПЛЕНИЕ")
    _add_parameter(tires_box, "Пиковое сцепление", "tire_peak_friction", 0.5, 2.0, 0.01, float(current.tire_peak_friction), "μ", false)
    _add_parameter(tires_box, "Сцепление при скольжении", "tire_sliding_friction", 0.3, 1.8, 0.01, float(current.tire_sliding_friction), "μ", false)
    _add_section_title(tires_box, "ХАРАКТЕРИСТИКИ СКОЛЬЖЕНИЯ")
    _add_parameter(tires_box, "Угол максимального сцепления", "tire_peak_slip_angle_deg", 1.0, 20.0, 0.5, float(current.tire_peak_slip_angle_deg), "°", false)
    _add_parameter(tires_box, "Угол перехода к скольжению", "tire_slide_slip_angle_deg", 10.0, 35.0, 0.5, float(current.tire_slide_slip_angle_deg), "°", false)
    _add_parameter(tires_box, "Боковая сила при сильном скольжении", "tire_high_slip_lateral_grip_percent", 50.0, 100.0, 1.0, float(current.tire_high_slip_lateral_grip_percent), "%", false)
    _add_section_title(tires_box, "БАЛАНС ОСЕЙ")
    _add_parameter(tires_box, "Передняя ось", "front_grip_multiplier", 0.5, 1.8, 0.01, float(current.front_grip_multiplier), "×", false)
    _add_parameter(tires_box, "Задняя ось", "rear_grip_multiplier", 0.5, 1.8, 0.01, float(current.rear_grip_multiplier), "×", false)
    _add_reset_button(tires_box, ["tire_peak_friction", "tire_sliding_friction", "tire_peak_slip_angle_deg", "tire_slide_slip_angle_deg", "tire_high_slip_lateral_grip_percent", "front_grip_multiplier", "rear_grip_multiplier"])

    var steering_scroll := _create_tab_scroll("Рулевое управление", tabs)
    var steering_box := _create_tab_content(steering_scroll)
    _add_section_title(steering_box, "РУЛЕВОЙ МЕХАНИЗМ")
    _add_parameter(steering_box, "Максимальный угол", "max_steer_angle_deg", 10.0, 50.0, 0.5, float(current.max_steer_angle_deg), "°", false)
    _add_parameter(steering_box, "Ограничение на высокой скорости", "high_speed_steer_factor", 0.1, 1.0, 0.01, float(current.high_speed_steer_factor), "×", false)
    _add_parameter(steering_box, "Скорость поворота колёс", "steering_rate_deg_s", 30.0, 360.0, 1.0, float(current.steering_rate_deg_s), "°/с", false)
    _add_reset_button(steering_box, ["max_steer_angle_deg", "high_speed_steer_factor", "steering_rate_deg_s"])

    var brakes_scroll := _create_tab_scroll("Тормоза", tabs)
    var brakes_box := _create_tab_content(brakes_scroll)
    _add_section_title(brakes_box, "РАБОЧИЕ ТОРМОЗА")
    _add_parameter(brakes_box, "Баланс передней оси", "front_brake_bias_percent", 40.0, 80.0, 1.0, float(current.front_brake_bias_percent), "%", false)
    _add_parameter(brakes_box, "Тормозное усилие", "max_brake_torque_nm", 1000.0, 12000.0, 100.0, float(current.max_brake_torque_nm), "Н·м", false)
    _add_section_title(brakes_box, "РУЧНОЙ ТОРМОЗ")
    _add_parameter(brakes_box, "Усилие ручника", "handbrake_torque_nm", 1000.0, 16000.0, 100.0, float(current.handbrake_torque_nm), "Н·м", false)
    _add_reset_button(brakes_box, ["front_brake_bias_percent", "max_brake_torque_nm", "handbrake_torque_nm"])

    var aero_scroll := _create_tab_scroll("Аэродинамика", tabs)
    var aero_box := _create_tab_content(aero_scroll)
    _add_section_title(aero_box, "АЭРОДИНАМИЧЕСКИЕ ПАРАМЕТРЫ")
    _add_parameter(aero_box, "Коэффициент сопротивления", "drag_coefficient", 0.1, 1.5, 0.01, float(current.drag_coefficient), "Cd", false)
    _add_parameter(aero_box, "Лобовая площадь", "frontal_area_m2", 1.0, 4.0, 0.01, float(current.frontal_area_m2), "м²", false)
    _add_parameter(aero_box, "Коэффициент прижимной силы", "downforce_coefficient", 0.0, 2.5, 0.01, float(current.downforce_coefficient), "Cl", false)
    _add_reset_button(aero_box, ["drag_coefficient", "frontal_area_m2", "downforce_coefficient"])

    var diagnostic_scroll := _create_tab_scroll("Диагностика", tabs)
    var diagnostic_box := _create_tab_content(diagnostic_scroll)
    _add_section_title(diagnostic_box, "ДВИЖЕНИЕ КУЗОВА")
    var diagnostic_summary := Label.new()
    diagnostic_summary.text = "Ожидание телеметрии..."
    diagnostic_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    diagnostic_box.add_child(diagnostic_summary)
    _diagnostic_labels["summary"] = diagnostic_summary
    _add_section_title(diagnostic_box, "ЗАПИСЬ ЗАЕЗДА")
    var recording_buttons := HBoxContainer.new()
    diagnostic_box.add_child(recording_buttons)
    _record_start_button = Button.new()
    _record_start_button.text = "Начать запись"
    _record_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _record_start_button.pressed.connect(_start_diagnostic_recording)
    recording_buttons.add_child(_record_start_button)
    _record_stop_button = Button.new()
    _record_stop_button.text = "Остановить и сохранить"
    _record_stop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _record_stop_button.disabled = true
    _record_stop_button.pressed.connect(_stop_diagnostic_recording)
    recording_buttons.add_child(_record_stop_button)
    _recording_status_label = Label.new()
    _recording_status_label.text = "Запись не выполняется"
    _recording_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    diagnostic_box.add_child(_recording_status_label)
    _add_section_title(diagnostic_box, "ПОКОЛЁСНАЯ ТЕЛЕМЕТРИЯ")
    for wheel_index in range(4):
        var wheel_label := Label.new()
        wheel_label.text = "Колесо %d: ожидание данных" % (wheel_index + 1)
        wheel_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        diagnostic_box.add_child(wheel_label)
        _diagnostic_labels["wheel_%d" % wheel_index] = wheel_label
    var diagnostic_note := _create_note("Нажми «Начать запись» перед заездом. После появления раскачивания нажми «Остановить и сохранить» и отправь мне CSV-файл из указанной папки.")
    diagnostic_box.add_child(diagnostic_note)

    var divider := HSeparator.new()
    column.add_child(divider)
    var profile_title := Label.new()
    profile_title.text = "ПРОФИЛИ ФИЗИКИ"
    profile_title.add_theme_font_size_override("font_size", 11)
    profile_title.add_theme_color_override("font_color", Color(0.68, 0.77, 0.86))
    column.add_child(profile_title)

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

    var action_row := HBoxContainer.new()
    column.add_child(action_row)
    var save_button := Button.new()
    save_button.text = "Сохранить профиль"
    save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    save_button.pressed.connect(_save_profile)
    action_row.add_child(save_button)
    var load_button := Button.new()
    load_button.text = "Загрузить"
    load_button.pressed.connect(_load_profile)
    action_row.add_child(load_button)

    var footer := HBoxContainer.new()
    column.add_child(footer)
    var reset_vehicle := Button.new()
    reset_vehicle.text = "Сбросить автомобиль"
    reset_vehicle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    reset_vehicle.pressed.connect(_reset_vehicle)
    footer.add_child(reset_vehicle)
    var close_button := Button.new()
    close_button.text = "Закрыть  F6"
    close_button.pressed.connect(func(): set_panel_open(false))
    footer.add_child(close_button)



func _process(_delta: float) -> void:
    if _panel == null or not _panel.visible or _vehicle == null:
        return
    var data := _vehicle.get_telemetry()
    if data.is_empty():
        return

    var roll_rate := float(data.get("roll_rate_rad_s", 0.0))
    var pitch_rate := float(data.get("pitch_rate_rad_s", 0.0))
    var roll_angle := float(data.get("roll_angle_deg", 0.0))
    var slip_angle := float(data.get("slip_angle_deg", 0.0))
    var speed := float(data.get("speed_kmh", 0.0))
    var summary := _diagnostic_labels.get("summary") as Label
    if summary != null:
        summary.text = "Скорость: %.0f км/ч | Снос: %.1f°\\nКрен: %.1f° | Скорость крена: %.2f рад/с | Тангаж: %.2f рад/с" % [
            speed, slip_angle, roll_angle, roll_rate, pitch_rate
        ]

    var details: Array = data.get("wheel_contact_details", [])
    for wheel_index in range(4):
        var label := _diagnostic_labels.get("wheel_%d" % wheel_index) as Label
        if label == null:
            continue
        if wheel_index >= details.size() or not details[wheel_index] is Dictionary:
            label.text = "Колесо %d: нет контакта с дорогой" % (wheel_index + 1)
            continue
        var wheel: Dictionary = details[wheel_index]
        var contact_text := "контакт" if bool(wheel.get("contact", false)) else "нет контакта"
        label.text = "%s (%s) | сжатие: %.1f см | скорость: %.2f м/с | пружина: %.0f Н | нагрузка: %.0f Н | сцепление: %.0f%%" % [
            String(wheel.get("name", "W%d" % (wheel_index + 1))),
            contact_text,
            float(wheel.get("compression_m", 0.0)) * 100.0,
            float(wheel.get("suspension_compression_velocity_mps", 0.0)),
            float(wheel.get("suspension_force_n", 0.0)),
            float(wheel.get("normal_load_n", 0.0)),
            float(wheel.get("grip_usage", 0.0)) * 100.0
        ]

func _start_diagnostic_recording() -> void:
    if _recording_file != null or _vehicle == null or _vehicle.config == null:
        return
    var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
    var file_name := "rx7_diagnostics_%s.csv" % stamp
    _recording_path = "user://" + file_name
    _recording_file = FileAccess.open(_recording_path, FileAccess.WRITE)
    if _recording_file == null:
        if _recording_status_label != null:
            _recording_status_label.text = "Не удалось создать файл: " + error_string(FileAccess.get_open_error())
        _recording_path = ""
        return

    _recording_started_usec = Time.get_ticks_usec()
    _recording_sample_index = 0
    var config := _vehicle.config
    _recording_file.store_line("# Arcade Racing diagnostic recording")
    _recording_file.store_line("# vehicle_id," + _csv_escape(String(config.vehicle_id)))
    _recording_file.store_line("# vehicle_name," + _csv_escape(config.display_name))
    _recording_file.store_line("# started_at," + _csv_escape(Time.get_datetime_string_from_system(true)))
    _recording_file.store_line("# mass_kg,%.4f" % config.mass_kg)
    _recording_file.store_line("# suspension_rest_length_m,%.4f" % config.suspension_rest_length)
    _recording_file.store_line("# suspension_compression_travel_m,%.4f" % config.suspension_compression_travel_m)
    _recording_file.store_line("# suspension_rebound_travel_m,%.4f" % config.suspension_rebound_travel_m)
    _recording_file.store_line("# suspension_spring_stiffness_n_m,%.4f" % config.suspension_spring_stiffness_n_m)
    _recording_file.store_line("# suspension_damping_n_s_m,%.4f" % config.suspension_damping_n_s_m)
    _recording_file.store_line("# runtime_tuning," + _csv_escape(JSON.stringify(_vehicle.get_runtime_tuning())))
    var headers := PackedStringArray(["sample", "elapsed_s", "speed_mps", "speed_kmh", "slip_angle_deg", "roll_angle_deg", "roll_rate_rad_s", "pitch_rate_rad_s", "yaw_rate_rad_s", "linear_velocity_x", "linear_velocity_y", "linear_velocity_z", "angular_velocity_x", "angular_velocity_y", "angular_velocity_z", "throttle", "brake", "handbrake", "steering", "wheel_contacts"])
    var wheel_fields := ["contact", "road_height_m", "compression_m", "raw_compression_m", "suspension_compression_velocity_mps", "suspension_force_n", "normal_load_n", "longitudinal_force_n", "lateral_force_n", "grip_usage", "slip_angle_deg", "surface_friction", "omega_rad_s"]
    for wheel_index in range(4):
        for field in wheel_fields:
            headers.append("wheel%d_%s" % [wheel_index + 1, field])
    _recording_file.store_line(",".join(headers))
    _recording_file.flush()
    _record_start_button.disabled = true
    _record_stop_button.disabled = false
    if _recording_status_label != null:
        _recording_status_label.text = "ИДЁТ ЗАПИСЬ — 0.0 с"


func _stop_diagnostic_recording() -> void:
    if _recording_file == null:
        return
    _recording_file.flush()
    _recording_file.close()
    _recording_file = null
    if _record_start_button != null:
        _record_start_button.disabled = false
    if _record_stop_button != null:
        _record_stop_button.disabled = true
    var absolute_path := ProjectSettings.globalize_path(_recording_path)
    if _recording_status_label != null:
        _recording_status_label.text = "Файл сохранён: " + absolute_path + "\nСтрок данных: %d" % _recording_sample_index


func _on_vehicle_telemetry_updated(data: Dictionary) -> void:
    if _recording_file == null:
        return
    var elapsed := float(Time.get_ticks_usec() - _recording_started_usec) / 1000000.0
    var linear_velocity: Vector3 = data.get("linear_velocity", Vector3.ZERO)
    var angular_velocity: Vector3 = data.get("angular_velocity", Vector3.ZERO)
    var row := PackedStringArray([
        str(_recording_sample_index), "%.6f" % elapsed,
        "%.6f" % float(data.get("speed_mps", 0.0)),
        "%.6f" % float(data.get("speed_kmh", 0.0)),
        "%.6f" % float(data.get("slip_angle_deg", 0.0)),
        "%.6f" % float(data.get("roll_angle_deg", 0.0)),
        "%.6f" % float(data.get("roll_rate_rad_s", 0.0)),
        "%.6f" % float(data.get("pitch_rate_rad_s", 0.0)),
        "%.6f" % float(data.get("yaw_rate_rad_s", 0.0)),
        "%.6f" % linear_velocity.x, "%.6f" % linear_velocity.y, "%.6f" % linear_velocity.z,
        "%.6f" % angular_velocity.x, "%.6f" % angular_velocity.y, "%.6f" % angular_velocity.z,
        "%.6f" % float(data.get("throttle", 0.0)),
        "%.6f" % float(data.get("brake", 0.0)),
        "%.6f" % float(data.get("handbrake", 0.0)),
        "%.6f" % float(data.get("steering", 0.0)),
        str(int(data.get("wheel_contacts", 0)))
    ])
    var details: Array = data.get("wheel_contact_details", [])
    var wheel_fields := ["contact", "road_height_m", "compression_m", "raw_compression_m", "suspension_compression_velocity_mps", "suspension_force_n", "normal_load_n", "longitudinal_force_n", "lateral_force_n", "grip_usage", "slip_angle_deg", "surface_friction", "omega_rad_s"]
    for wheel_index in range(4):
        var wheel: Dictionary = details[wheel_index] if wheel_index < details.size() else {}
        for field in wheel_fields:
            var value: Variant = wheel.get(field, false if field == "contact" else 0.0)
            row.append(("1" if bool(value) else "0") if field == "contact" else "%.6f" % float(value))
    _recording_file.store_line(",".join(row))
    _recording_sample_index += 1
    if _recording_sample_index % 120 == 0:
        _recording_file.flush()
    if _recording_status_label != null:
        _recording_status_label.text = "ИДЁТ ЗАПИСЬ — %.1f с · %d кадров" % [elapsed, _recording_sample_index]


func _csv_escape(value: String) -> String:
    return "\"" + value.replace("\"", "\"\"") + "\""


func _get_indexed_keys(values: Dictionary, prefix: String) -> Array[String]:
    var keys: Array[String] = []
    for key in values:
        if String(key).begins_with(prefix):
            keys.append(String(key))
    return keys


func _add_reset_button(parent: VBoxContainer, keys: Array) -> void:
    var reset_button := Button.new()
    reset_button.text = "Сбросить вкладку"
    reset_button.pressed.connect(_reset_vehicle_section.bind(keys))
    parent.add_child(reset_button)


func _reset_vehicle_section(keys: Array) -> void:
    if _vehicle == null:
        return
    var defaults := _vehicle.get_default_runtime_tuning()
    var reset_values: Dictionary = {}
    for key in keys:
        if defaults.has(key):
            reset_values[key] = defaults[key]
    _vehicle.apply_runtime_tuning(reset_values)
    _sync_vehicle_controls()
    _schedule_vehicle_save()


func _create_tab_scroll(tab_name: String, tabs: TabContainer) -> ScrollContainer:
    var scroll := ScrollContainer.new()
    scroll.name = tab_name
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    tabs.add_child(scroll)
    scroll.set_meta("tab_title", tab_name)
    return scroll


func _create_tab_content(scroll: ScrollContainer) -> VBoxContainer:
    var box := VBoxContainer.new()
    box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    box.add_theme_constant_override("separation", 7)
    scroll.add_child(box)
    return box


func _add_section_title(parent: VBoxContainer, title_text: String) -> void:
    var label := Label.new()
    label.text = title_text
    label.add_theme_font_size_override("font_size", 11)
    label.add_theme_color_override("font_color", Color(0.48, 0.72, 0.9))
    parent.add_child(label)


func _create_note(note_text: String) -> Label:
    var note := Label.new()
    note.text = note_text
    note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    note.add_theme_font_size_override("font_size", 11)
    note.add_theme_color_override("font_color", Color(0.58, 0.64, 0.71))
    return note


func _add_parameter(
    parent: VBoxContainer,
    label_text: String,
    key: String,
    minimum: float,
    maximum: float,
    step: float,
    initial_value: float,
    unit: String,
    is_world: bool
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
    value_label.text = _format_value(initial_value, step, unit)
    value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    value_label.custom_minimum_size.x = 90.0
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
    slider.value = clampf(initial_value, minimum, maximum)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.custom_minimum_size.x = 145.0
    controls.add_child(slider)
    var spin := SpinBox.new()
    spin.min_value = minimum
    spin.max_value = maximum
    spin.step = step
    spin.value = clampf(initial_value, minimum, maximum)
    spin.custom_minimum_size.x = 94.0
    controls.add_child(spin)

    _controls_by_key[key] = {
        "slider": slider,
        "spin": spin,
        "label": value_label,
        "unit": unit,
        "step": step,
        "is_world": is_world,
    }
    slider.value_changed.connect(_on_parameter_changed.bind(key))
    spin.value_changed.connect(_on_parameter_changed.bind(key))


func _format_value(value: float, step: float, unit: String) -> String:
    var digits := 0
    if step < 1.0:
        digits = 1 if step >= 0.1 else 2
    var formatted := String.num(value, digits)
    return formatted + (" " + unit if not unit.is_empty() else "")


func _on_parameter_changed(value: float, key: String) -> void:
    if not _controls_by_key.has(key):
        return
    var row: Dictionary = _controls_by_key[key]
    var slider := row.slider as HSlider
    var spin := row.spin as SpinBox
    var label := row.label as Label
    slider.set_value_no_signal(value)
    spin.set_value_no_signal(value)
    label.text = _format_value(value, float(row.step), String(row.unit))
    if bool(row.is_world):
        PhysicsRuntimeConfig.set_world_parameter(key, value)
    elif _vehicle != null:
        _vehicle.apply_runtime_tuning({key: value})
        _sync_vehicle_controls()
        _schedule_vehicle_save()


func _reset_vehicle() -> void:
    if _vehicle == null:
        return
    _vehicle.reset_runtime_tuning()
    _sync_vehicle_controls()
    _schedule_vehicle_save()


func _reset_world() -> void:
    PhysicsRuntimeConfig.apply_world_values({
        "gravity_mps2": PhysicsRuntimeConfig.DEFAULT_GRAVITY,
        "surface_grip_multiplier": PhysicsRuntimeConfig.DEFAULT_SURFACE_GRIP,
        "air_density_multiplier": PhysicsRuntimeConfig.DEFAULT_AIR_DENSITY,
    })
    _sync_world_controls()


func _sync_vehicle_controls() -> void:
    if _vehicle == null:
        return
    var values := _vehicle.get_runtime_tuning()
    for key in _controls_by_key:
        var row: Dictionary = _controls_by_key[key]
        if bool(row.is_world) or not values.has(key):
            continue
        _set_control_value(key, float(values[key]))


func _sync_world_controls() -> void:
    var values := PhysicsRuntimeConfig.get_world_values()
    for key in values:
        if _controls_by_key.has(key):
            _set_control_value(key, float(values[key]))


func _set_control_value(key: String, value: float) -> void:
    if not _controls_by_key.has(key):
        return
    var row: Dictionary = _controls_by_key[key]
    (row.slider as HSlider).set_value_no_signal(value)
    (row.spin as SpinBox).set_value_no_signal(value)
    (row.label as Label).text = _format_value(value, float(row.step), String(row.unit))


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
    file.set_value(section, "world", PhysicsRuntimeConfig.get_world_values())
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
    var profile_name := _profile_selector.get_item_text(_profile_selector.selected)
    if profile_name.begins_with("Нет "):
        return
    var file := ConfigFile.new()
    if file.load(PROFILE_PATH) != OK:
        return
    var section := "profiles/" + profile_name
    var world_values: Dictionary = file.get_value(section, "world", {})
    var vehicle_values: Dictionary = file.get_value(section, "vehicle", {})
    PhysicsRuntimeConfig.apply_world_values(world_values)
    if String(file.get_value(section, "vehicle_id", "")) == String(_vehicle.config.vehicle_id):
        _vehicle.apply_runtime_tuning(vehicle_values)
        _sync_vehicle_controls()
        _schedule_vehicle_save()
    else:
        push_warning("This profile belongs to another vehicle. Only global settings were loaded.")
    _sync_world_controls()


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
    var safe_id := String(_vehicle.config.vehicle_id).replace("/", "_").replace("\\", "_")
    return VEHICLE_SETTINGS_DIRECTORY + "/" + safe_id + ".cfg"


func _load_vehicle_settings() -> void:
    if _vehicle == null:
        return
    var file := ConfigFile.new()
    var error := file.load(_vehicle_settings_path())
    if error == ERR_FILE_NOT_FOUND:
        return
    if error != OK:
        push_warning("Vehicle physics settings could not be read.")
        return
    if String(file.get_value("vehicle", "vehicle_id", "")) != String(_vehicle.config.vehicle_id):
        return
    var values: Dictionary = file.get_value("vehicle", "values", {})
    _vehicle.apply_runtime_tuning(values)


func _schedule_vehicle_save() -> void:
    if _vehicle_save_timer != null:
        _vehicle_save_timer.start()


func _save_vehicle_settings() -> void:
    if _vehicle == null:
        return
    var directory_path := ProjectSettings.globalize_path(VEHICLE_SETTINGS_DIRECTORY)
    var directory_error := DirAccess.make_dir_recursive_absolute(directory_path)
    if directory_error != OK:
        push_warning("Vehicle physics settings directory could not be created: " + error_string(directory_error))
        return
    var file := ConfigFile.new()
    file.set_value("vehicle", "vehicle_id", String(_vehicle.config.vehicle_id))
    file.set_value("vehicle", "values", _vehicle.get_runtime_tuning())
    var error := file.save(_vehicle_settings_path())
    if error != OK:
        push_warning("Vehicle physics settings could not be saved: " + error_string(error))


func _notification(what: int) -> void:
    if what == NOTIFICATION_PREDELETE:
        _save_vehicle_settings()

        if _recording_file != null:
            _stop_diagnostic_recording()
        if _panel != null and _panel.visible:
            Input.mouse_mode = _previous_mouse_mode
