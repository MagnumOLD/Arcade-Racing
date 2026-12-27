extends CanvasLayer

var _vehicle: VehicleController
var _speed_label: Label
var _gear_label: Label
var _rpm_label: Label
var _slip_label: Label
var _finish_label: Label
var _timer_label: Label


func _ready() -> void:
    var root := Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(root)

    var panel := PanelContainer.new()
    panel.anchor_left = 1.0
    panel.anchor_right = 1.0
    panel.anchor_top = 1.0
    panel.anchor_bottom = 1.0
    panel.offset_left = -250.0
    panel.offset_right = -24.0
    panel.offset_top = -160.0
    panel.offset_bottom = -24.0
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.025, 0.035, 0.045, 0.78)
    style.set_corner_radius_all(6)
    style.content_margin_left = 18.0
    style.content_margin_right = 18.0
    style.content_margin_top = 12.0
    style.content_margin_bottom = 12.0
    panel.add_theme_stylebox_override("panel", style)
    root.add_child(panel)

    _finish_label = Label.new()
    _finish_label.name = "FinishLabel"
    _finish_label.text = "FINISH"
    _finish_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _finish_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _finish_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    _finish_label.position = Vector2(-180.0, -50.0)
    _finish_label.size = Vector2(360.0, 100.0)
    _finish_label.add_theme_font_size_override("font_size", 44)
    _finish_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48, 1.0))
    _finish_label.visible = false
    root.add_child(_finish_label)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 3)
    panel.add_child(column)

    _timer_label = Label.new()
    _timer_label.name = "RaceTimerLabel"
    _timer_label.text = "TIME 00:00.00"
    _timer_label.add_theme_font_size_override("font_size", 14)
    _timer_label.add_theme_color_override("font_color", Color(0.72, 0.79, 0.84, 1.0))
    column.add_child(_timer_label)

    _speed_label = Label.new()
    _speed_label.text = "000 km/h"
    _speed_label.add_theme_font_size_override("font_size", 30)
    _speed_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98, 1.0))
    column.add_child(_speed_label)

    var lower_row := HBoxContainer.new()
    lower_row.add_theme_constant_override("separation", 18)
    column.add_child(lower_row)

    _gear_label = Label.new()
    _gear_label.text = "GEAR 1"
    _gear_label.add_theme_font_size_override("font_size", 15)
    _gear_label.add_theme_color_override("font_color", Color(0.87, 0.9, 0.92, 1.0))
    lower_row.add_child(_gear_label)

    _rpm_label = Label.new()
    _rpm_label.text = "RPM 0900"
    _rpm_label.add_theme_font_size_override("font_size", 13)
    _rpm_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.76, 1.0))
    lower_row.add_child(_rpm_label)

    _slip_label = Label.new()
    _slip_label.text = ""
    _slip_label.add_theme_font_size_override("font_size", 12)
    _slip_label.add_theme_color_override("font_color", Color(0.95, 0.72, 0.36, 1.0))
    column.add_child(_slip_label)


func update_race_time(elapsed_seconds: float) -> void:
    if _timer_label == null:
        return
    var minutes := int(elapsed_seconds / 60.0)
    var seconds := fmod(elapsed_seconds, 60.0)
    _timer_label.text = "TIME %02d:%05.2f" % [minutes, seconds]


func show_finish() -> void:
    if _finish_label != null:
        _finish_label.visible = true


func hide_finish() -> void:
    if _finish_label != null:
        _finish_label.visible = false


func bind_vehicle(vehicle: VehicleController) -> void:
    if _vehicle != null and _vehicle.telemetry_updated.is_connected(_on_telemetry):
        _vehicle.telemetry_updated.disconnect(_on_telemetry)
    _vehicle = vehicle
    if _vehicle != null:
        _vehicle.telemetry_updated.connect(_on_telemetry)
        _on_telemetry(_vehicle.get_telemetry())


func _on_telemetry(data: Dictionary) -> void:
    if _speed_label == null:
        return
    _speed_label.text = "%03d km/h" % int(data.get("speed_kmh", 0.0))
    _gear_label.text = "GEAR %s" % String(data.get("gear", "1"))
    _rpm_label.text = "RPM %04d" % int(data.get("engine_rpm", 900.0))
    var slip: float = absf(float(data.get("slip_angle_deg", 0.0)))
    _slip_label.text = "DRIFT  %02d°" % int(slip) if slip >= 12.0 else ""
