class_name VehicleController
extends Node

signal telemetry_updated(data: Dictionary)

const VehiclePlayerInput = preload("res://game/scripts/vehicle/vehicle_player_input.gd")
const VehicleWheelVisuals = preload("res://game/scripts/vehicle/vehicle_wheel_visuals.gd")
const VehicleBodySetup = preload("res://game/scripts/vehicle/vehicle_body_setup.gd")
const VehiclePhysicsModel = preload("res://game/scripts/vehicle/vehicle_physics_model.gd")
const ArcadeVehiclePhysics = preload("res://game/scripts/vehicle/arcade_vehicle_physics.gd")
const VehicleSteeringModel = preload("res://game/scripts/vehicle/vehicle_steering_model.gd")
const ArcadeDirectionControl = preload("res://game/scripts/vehicle/arcade_direction_control.gd")

@export var config: VehicleConfig
@export var model_scene: PackedScene
@export var input_enabled: bool = true

var engine_rpm: float = 900.0
var current_gear: int = 1
var is_reversing: bool = false
var speed_mps: float = 0.0
var body_slip_angle: float = 0.0
var yaw_rate: float = 0.0
var telemetry: Dictionary = {}
var physics_body: VehiclePhysicsBody
var wheel_visuals_found: int = 0
var default_config: VehicleConfig

var _wheel_states: Array[Dictionary] = []
var _vehicle_physics = VehiclePhysicsModel.new()
var _legacy_physics = ArcadeVehiclePhysics.new()
var _steering = VehicleSteeringModel.new()
var _legacy_steering = ArcadeDirectionControl.new()
var _uses_new_physics := false
var _controls := {"throttle": 0.0, "brake": 0.0, "steering": 0.0, "handbrake": 0.0}

func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    physics_body = VehiclePhysicsBody.new()
    physics_body.name = "PhysicsBody"
    physics_body.controller = self
    add_child(physics_body)
    _apply_config_to_body()
    physics_body.collision_layer = 4
    physics_body.collision_mask = 11
    physics_body.continuous_cd = true
    physics_body.contact_monitor = true
    physics_body.max_contacts_reported = 8
    physics_body.body_entered.connect(_on_body_entered)
    physics_body.sleeping = false
    VehicleBodySetup.create_chassis_collision(physics_body, config)

    if model_scene != null:
        var instance := model_scene.instantiate()
        if instance is Node3D:
            var model_root := instance as Node3D
            model_root.name = "VehicleModel"
            model_root.position = config.model_offset
            model_root.rotation.y = config.model_yaw_offset
            physics_body.add_child(model_root)
            wheel_visuals_found = VehicleWheelVisuals.setup_wheels(model_root, physics_body, config, _wheel_states)
        else:
            push_error("Vehicle model root must inherit Node3D.")
    if _wheel_states.size() != 4:
        for wheel in _wheel_states:
            var pivot := wheel["steer_pivot"] as Node3D
            if is_instance_valid(pivot):
                pivot.queue_free()
        _wheel_states.clear()
        VehicleWheelVisuals.setup_fallback_wheels(physics_body, config, _wheel_states)

    default_config = config.duplicate(true) as VehicleConfig
    _uses_new_physics = config.vehicle_id == &"rx7_fd3s"
    if _uses_new_physics:
        _vehicle_physics.initialize(config, physics_body, _wheel_states)
    else:
        _legacy_physics.initialize(config, physics_body, _wheel_states)
    physics_body.reset_physics_interpolation()

func _on_body_entered(body: Node) -> void:
    if body.has_method("on_vehicle_collision"):
        body.call("on_vehicle_collision")

func set_controls(throttle: float, brake: float, steering: float, handbrake: float) -> void:
    _controls["throttle"] = clampf(throttle, 0.0, 1.0)
    _controls["brake"] = clampf(brake, 0.0, 1.0)
    _controls["steering"] = clampf(steering, -1.0, 1.0)
    _controls["handbrake"] = clampf(handbrake, 0.0, 1.0)

func _physics_process(delta: float) -> void:
    if input_enabled:
        var player_controls := VehiclePlayerInput.read_controls()
        set_controls(
            float(player_controls["throttle"]),
            float(player_controls["brake"]),
            float(player_controls["steering"]),
            float(player_controls["handbrake"])
        )
    if physics_body == null:
        return
    speed_mps = physics_body.linear_velocity.length()
    var steering_angle := 0.0
    if _uses_new_physics:
        steering_angle = _steering.update(float(_controls["steering"]), speed_mps, config, delta)
    else:
        steering_angle = _legacy_steering.update(float(_controls["steering"]), speed_mps, config, delta)
    VehicleWheelVisuals.update_wheels(_wheel_states, steering_angle, config, delta)

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if config == null or _wheel_states.size() != 4:
        return
    var steering_angle: float = _steering.current_angle_rad if _uses_new_physics else _legacy_steering.current_angle_rad
    if _uses_new_physics:
        telemetry = _vehicle_physics.step(state, physics_body, config, _controls, _wheel_states, steering_angle)
    else:
        telemetry = _legacy_physics.step(state, physics_body, config, _controls, _wheel_states, steering_angle)
    speed_mps = float(telemetry.get("speed_mps", 0.0))
    body_slip_angle = deg_to_rad(float(telemetry.get("slip_angle_deg", 0.0)))
    yaw_rate = float(telemetry.get("yaw_rate", 0.0))
    engine_rpm = float(telemetry.get("engine_rpm", config.idle_rpm))
    is_reversing = bool(telemetry.get("is_reversing", false))
    current_gear = int(String(telemetry.get("gear", "1"))) if not is_reversing else 1
    telemetry["wheel_visuals_found"] = wheel_visuals_found
    telemetry_updated.emit(telemetry)

func get_telemetry() -> Dictionary:
    return telemetry.duplicate(true)

func _apply_config_to_body() -> void:
    if physics_body != null:
        VehicleBodySetup.apply_config(physics_body, config)

func get_runtime_tuning() -> Dictionary:
    return _build_runtime_tuning(config)

func get_default_runtime_tuning() -> Dictionary:
    return _build_runtime_tuning(default_config)

func _build_runtime_tuning(source: VehicleConfig) -> Dictionary:
    if source == null:
        return {}
    var values := {
        "mass_kg": source.mass_kg,
        "center_of_mass_x_m": source.center_of_mass_offset.x,
        "center_of_mass_y_m": source.center_of_mass_offset.y,
        "center_of_mass_z_m": source.center_of_mass_offset.z,
        "linear_damp": source.linear_damp,
        "angular_damp": source.angular_damp,
        "collision_size_x_m": source.collision_size.x,
        "collision_size_y_m": source.collision_size.y,
        "collision_size_z_m": source.collision_size.z,
        "suspension_rest_length_m": source.suspension_rest_length,
        "suspension_compression_travel_m": source.suspension_compression_travel_m,
        "suspension_rebound_travel_m": source.suspension_rebound_travel_m,
        "suspension_spring_stiffness_n_m": source.suspension_spring_stiffness_n_m,
        "suspension_damping_n_s_m": source.suspension_damping_n_s_m,
        "suspension_force_limit_multiplier": source.suspension_force_limit_multiplier,
        "tire_static_friction": source.tire_static_friction,
        "tire_sliding_friction": source.tire_sliding_friction,
        "tire_high_slip_lateral_grip_ratio": source.tire_high_slip_lateral_grip_ratio,
        "tire_peak_slip_angle_rad": source.tire_peak_slip_angle_rad,
        "tire_slide_angle_rad": source.tire_slide_angle_rad,
        "tire_peak_slip_ratio": source.tire_peak_slip_ratio,
        "tire_slide_slip_ratio": source.tire_slide_slip_ratio,
        "tire_load_sensitivity": source.tire_load_sensitivity,
        "front_tire_grip_multiplier": source.front_tire_grip_multiplier,
        "rear_tire_grip_multiplier": source.rear_tire_grip_multiplier,
        "handbrake_grip_multiplier": source.handbrake_grip_multiplier,
        "rear_differential_locking_strength": source.rear_differential_locking_strength,
        "max_steer_angle_rad": source.max_steer_angle_rad,
        "front_brake_bias": source.front_brake_bias,
        "max_brake_torque_nm": source.max_brake_torque_nm,
        "handbrake_torque_nm": source.handbrake_torque_nm,
        "wheel_inertia_kg_m2": source.wheel_inertia_kg_m2,
        "high_speed_steer_factor": source.high_speed_steer_factor,
        "steering_rate_deg_s": source.steering_rate_deg_s,
        "steering_speed_reference_mps": source.steering_speed_reference_mps,
        "engine_torque_multiplier": source.engine_torque_multiplier,
        "idle_rpm": source.idle_rpm,
        "redline_rpm": source.redline_rpm,
        "shift_up_rpm": source.shift_up_rpm,
        "shift_down_rpm": source.shift_down_rpm,
        "shift_time_s": source.shift_time_s,
        "shift_torque_retention": source.shift_torque_retention,
        "final_drive_ratio": source.final_drive_ratio,
        "drivetrain_efficiency": source.drivetrain_efficiency,
        "reverse_gear_ratio": source.reverse_gear_ratio,
        "engine_rpm_response": source.engine_rpm_response,
        "drag_coefficient": source.drag_coefficient,
        "frontal_area_m2": source.frontal_area_m2,
        "downforce_coefficient": source.downforce_coefficient,
    }
    for index in range(source.gear_ratios.size()):
        values["gear_ratio_%d" % (index + 1)] = source.gear_ratios[index]
    for index in range(source.torque_nm_points.size()):
        values["torque_curve_%d_nm" % (index + 1)] = source.torque_nm_points[index]
    return values

func apply_runtime_tuning(values: Dictionary) -> void:
    if config == null:
        return
    for key in values:
        var value := float(values[key])
        var key_string := String(key)
        if key_string.begins_with("gear_ratio_"):
            var gear_index := key_string.trim_prefix("gear_ratio_").to_int() - 1
            if gear_index >= 0 and gear_index < config.gear_ratios.size():
                config.gear_ratios[gear_index] = clampf(value, 0.5, 5.0)
            continue
        if key_string.begins_with("torque_curve_") and key_string.ends_with("_nm"):
            var curve_index := key_string.trim_prefix("torque_curve_").trim_suffix("_nm").to_int() - 1
            if curve_index >= 0 and curve_index < config.torque_nm_points.size():
                config.torque_nm_points[curve_index] = clampf(value, 0.0, 600.0)
            continue
        match key_string:
            "mass_kg": config.mass_kg = clampf(value, 700.0, 2600.0)
            "center_of_mass_x_m": config.center_of_mass_offset.x = clampf(value, -1.0, 1.0)
            "center_of_mass_y_m": config.center_of_mass_offset.y = clampf(value, -1.0, 0.5)
            "center_of_mass_z_m": config.center_of_mass_offset.z = clampf(value, -1.5, 1.5)
            "linear_damp": config.linear_damp = clampf(value, 0.0, 2.0)
            "angular_damp": config.angular_damp = clampf(value, 0.0, 3.0)
            "collision_size_x_m": config.collision_size.x = clampf(value, 0.5, 3.0)
            "collision_size_y_m": config.collision_size.y = clampf(value, 0.2, 2.0)
            "collision_size_z_m": config.collision_size.z = clampf(value, 1.0, 6.0)
            "suspension_rest_length_m": config.suspension_rest_length = clampf(value, 0.2, 0.6)
            "suspension_compression_travel_m": config.suspension_compression_travel_m = clampf(value, 0.04, 0.25)
            "suspension_rebound_travel_m": config.suspension_rebound_travel_m = clampf(value, 0.03, 0.2)
            "suspension_spring_stiffness_n_m": config.suspension_spring_stiffness_n_m = clampf(value, 10000.0, 80000.0)
            "suspension_damping_n_s_m": config.suspension_damping_n_s_m = clampf(value, 500.0, 12000.0)
            "suspension_force_limit_multiplier": config.suspension_force_limit_multiplier = clampf(value, 1.0, 4.0)
            "tire_static_friction": config.tire_static_friction = clampf(value, 0.5, 2.0)
            "tire_sliding_friction": config.tire_sliding_friction = clampf(value, 0.3, 2.0)
            "tire_high_slip_lateral_grip_ratio": config.tire_high_slip_lateral_grip_ratio = clampf(value, 0.3, 1.0)
            "tire_peak_slip_angle_rad": config.tire_peak_slip_angle_rad = clampf(value, 0.03, 0.35)
            "tire_slide_angle_rad": config.tire_slide_angle_rad = clampf(value, config.tire_peak_slip_angle_rad + 0.05, 1.2)
            "tire_peak_slip_ratio": config.tire_peak_slip_ratio = clampf(value, 0.01, 0.5)
            "tire_slide_slip_ratio": config.tire_slide_slip_ratio = clampf(value, config.tire_peak_slip_ratio + 0.01, 2.0)
            "tire_load_sensitivity": config.tire_load_sensitivity = clampf(value, 0.0, 0.3)
            "front_tire_grip_multiplier": config.front_tire_grip_multiplier = clampf(value, 0.5, 1.8)
            "rear_tire_grip_multiplier": config.rear_tire_grip_multiplier = clampf(value, 0.5, 1.8)
            "handbrake_grip_multiplier": config.handbrake_grip_multiplier = clampf(value, 0.1, 1.0)
            "rear_differential_locking_strength": config.rear_differential_locking_strength = clampf(value, 0.0, 1.0)
            "max_steer_angle_rad": config.max_steer_angle_rad = clampf(value, 0.1, 0.8)
            "front_brake_bias": config.front_brake_bias = clampf(value, 0.4, 0.8)
            "max_brake_torque_nm": config.max_brake_torque_nm = clampf(value, 1000.0, 10000.0)
            "handbrake_torque_nm": config.handbrake_torque_nm = clampf(value, 500.0, 8000.0)
            "wheel_inertia_kg_m2": config.wheel_inertia_kg_m2 = clampf(value, 0.2, 5.0)
            "high_speed_steer_factor": config.high_speed_steer_factor = clampf(value, 0.1, 1.0)
            "steering_rate_deg_s": config.steering_rate_deg_s = clampf(value, 30.0, 360.0)
            "steering_speed_reference_mps": config.steering_speed_reference_mps = clampf(value, 20.0, 120.0)
            "engine_torque_multiplier": config.engine_torque_multiplier = clampf(value, 0.5, 2.5)
            "idle_rpm": config.idle_rpm = clampf(value, 500.0, 2000.0)
            "redline_rpm": config.redline_rpm = clampf(value, config.idle_rpm + 1000.0, 15000.0)
            "shift_up_rpm": config.shift_up_rpm = clampf(value, config.idle_rpm + 500.0, config.redline_rpm)
            "shift_down_rpm": config.shift_down_rpm = clampf(value, config.idle_rpm, config.redline_rpm - 500.0)
            "shift_time_s": config.shift_time_s = clampf(value, 0.05, 1.5)
            "shift_torque_retention": config.shift_torque_retention = clampf(value, 0.5, 1.0)
            "final_drive_ratio": config.final_drive_ratio = clampf(value, 1.0, 8.0)
            "drivetrain_efficiency": config.drivetrain_efficiency = clampf(value, 0.5, 1.0)
            "reverse_gear_ratio": config.reverse_gear_ratio = clampf(value, 1.0, 6.0)
            "engine_rpm_response": config.engine_rpm_response = clampf(value, 1.0, 20.0)
            "drag_coefficient": config.drag_coefficient = clampf(value, 0.1, 1.5)
            "frontal_area_m2": config.frontal_area_m2 = clampf(value, 1.0, 4.0)
            "downforce_coefficient": config.downforce_coefficient = clampf(value, 0.0, 2.5)
    if physics_body != null:
        _apply_config_to_body()

func reset_runtime_tuning() -> void:
    if default_config == null or config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    _apply_config_to_body()

