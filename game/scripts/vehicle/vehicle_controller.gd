class_name VehicleController
extends RigidBody3D

signal telemetry_updated(data: Dictionary)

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
var wheel_visuals_found: int = 0
var default_config: VehicleConfig
var runtime_front_grip_multiplier: float = 1.0
var runtime_rear_grip_multiplier: float = 1.0

var _model_root: Node3D
var _wheel_visuals: Array[Dictionary] = []
var _controls := {"throttle": 0.0, "brake": 0.0, "steering": 0.0, "handbrake": 0.0}


func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    _apply_config_to_body()
    collision_layer = 4
    collision_mask = 11
    continuous_cd = true
    sleeping = false
    engine_rpm = config.idle_rpm
    _create_chassis_collision()

    if model_scene != null:
        var instance := model_scene.instantiate()
        if instance is Node3D:
            _model_root = instance as Node3D
            _model_root.name = "VehicleModel"
            _model_root.position = config.model_offset
            _model_root.rotation.y = config.model_yaw_offset
            add_child(_model_root)
            _setup_wheel_visuals()
        else:
            push_error("Vehicle model root must inherit Node3D.")

    reset_physics_interpolation()


func set_controls(throttle: float, brake: float, steering: float, handbrake: float) -> void:
    _controls["throttle"] = clampf(throttle, 0.0, 1.0)
    _controls["brake"] = clampf(brake, 0.0, 1.0)
    _controls["steering"] = clampf(steering, -1.0, 1.0)
    _controls["handbrake"] = clampf(handbrake, 0.0, 1.0)


func _physics_process(delta: float) -> void:
    if input_enabled:
        set_controls(
            Input.get_action_strength("accelerate"),
            Input.get_action_strength("brake"),
            Input.get_axis("steer_left", "steer_right"),
            Input.get_action_strength("handbrake")
        )

    var forward := -global_transform.basis.z.normalized()
    var right := global_transform.basis.x.normalized()
    speed_mps = linear_velocity.dot(forward)
    body_slip_angle = atan2(linear_velocity.dot(right), maxf(absf(speed_mps), 1.0))
    yaw_rate = angular_velocity.dot(global_transform.basis.y.normalized())

    var steer_limit := deg_to_rad(30.0)
    if config != null:
        steer_limit = config.max_steer_angle_rad
    var steer_angle := -float(_controls["steering"]) * steer_limit
    var wheel_spin_rate := speed_mps / maxf(config.wheel_radius, 0.05) if config != null else 0.0
    for wheel in _wheel_visuals:
        var pivot := wheel["steer_pivot"] as Node3D
        var spin := wheel["spin_pivot"] as Node3D
        pivot.rotation.y = steer_angle if bool(wheel["front"]) else 0.0
        wheel["angle"] = float(wheel["angle"]) + wheel_spin_rate * delta
        var axis := config.wheel_spin_axis.normalized()
        if axis.length_squared() < 0.5:
            axis = Vector3.RIGHT
        spin.basis = Basis(axis, float(wheel["angle"]))

    telemetry = {
        "linear_velocity": linear_velocity,
        "angular_velocity": angular_velocity,
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "slip_angle_deg": rad_to_deg(body_slip_angle),
        "roll_angle_deg": rad_to_deg(global_rotation.z),
        "roll_rate_rad_s": angular_velocity.dot(global_transform.basis.z),
        "pitch_rate_rad_s": angular_velocity.dot(global_transform.basis.x),
        "yaw_rate_rad_s": yaw_rate,
        "engine_rpm": engine_rpm,
        "gear": str(current_gear),
        "throttle": float(_controls["throttle"]),
        "brake": float(_controls["brake"]),
        "handbrake": float(_controls["handbrake"]),
        "steering": float(_controls["steering"]),
        "wheel_contacts": 0,
        "wheel_contact_details": [],
        "wheel_slip_angles_deg": [],
        "wheel_visuals_found": wheel_visuals_found,
    }
    telemetry_updated.emit(telemetry)


func _create_chassis_collision() -> void:
    var collision := CollisionShape3D.new()
    collision.name = "ChassisCollision"
    var shape := BoxShape3D.new()
    shape.size = config.collision_size
    collision.shape = shape
    collision.position = config.collision_offset
    add_child(collision)


func _setup_wheel_visuals() -> void:
    wheel_visuals_found = 0
    _attach_rx7_wheel_components()
    for wheel_name in config.wheel_names:
        var wheel_node := _model_root.find_child(wheel_name, true, false) as Node3D
        if wheel_node == null:
            push_warning("Missing wheel pivot in model: " + wheel_name)
            continue
        var parent := wheel_node.get_parent()
        var original_transform: Transform3D = wheel_node.transform
        parent.remove_child(wheel_node)

        var steer_pivot := Node3D.new()
        steer_pivot.name = wheel_name + "_SteerPivot"
        steer_pivot.position = original_transform.origin
        parent.add_child(steer_pivot)

        var spin_pivot := Node3D.new()
        spin_pivot.name = wheel_name + "_SpinPivot"
        steer_pivot.add_child(spin_pivot)
        wheel_node.transform = Transform3D(original_transform.basis, Vector3.ZERO)
        spin_pivot.add_child(wheel_node)
        wheel_visuals_found += 1
        _attach_rx7_brake_caliper(wheel_name, steer_pivot)
        _wheel_visuals.append({
            "steer_pivot": steer_pivot,
            "spin_pivot": spin_pivot,
            "front": config.front_wheel_names.has(wheel_name),
            "angle": 0.0,
        })


func _attach_rx7_wheel_components() -> void:
    if config.vehicle_id != &"rx7_fd3s" or _model_root == null:
        return
    var wheel_parts := {
        "t01": ["Entity94", "Entity93", "Entity92", "Entity95"],
        "t02": ["Entity100", "Entity99", "Entity98", "Entity101"],
        "t03": ["Entity106", "Entity105", "Entity104", "Entity107"],
        "t04": ["Entity112", "Entity111", "Entity110", "Entity113"],
    }
    for wheel_name in wheel_parts:
        var wheel_root := _model_root.find_child(wheel_name, true, false) as Node3D
        if wheel_root == null:
            continue
        for part_name in wheel_parts[wheel_name]:
            var part := _model_root.find_child(part_name, true, false) as Node3D
            if part != null and part != wheel_root and not wheel_root.is_ancestor_of(part):
                part.reparent(wheel_root, true)


func _attach_rx7_brake_caliper(wheel_name: String, steer_pivot: Node3D) -> void:
    if config.vehicle_id != &"rx7_fd3s" or _model_root == null:
        return
    var caliper_names := {"t01": "Entity96", "t02": "Entity102", "t03": "Entity108", "t04": "Entity114"}
    var caliper_name: String = String(caliper_names.get(wheel_name, ""))
    if caliper_name.is_empty():
        return
    var caliper := _model_root.find_child(caliper_name, true, false) as Node3D
    if caliper != null and caliper.get_parent() != steer_pivot:
        caliper.reparent(steer_pivot, true)


func get_telemetry() -> Dictionary:
    return telemetry.duplicate(true)


func _apply_config_to_body() -> void:
    if config == null:
        return
    mass = config.mass_kg
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = config.center_of_mass_offset
    linear_damp = config.linear_damp
    angular_damp = config.angular_damp
    var chassis := get_node_or_null("ChassisCollision") as CollisionShape3D
    if chassis != null and chassis.shape is BoxShape3D:
        var box := (chassis.shape as BoxShape3D).duplicate() as BoxShape3D
        box.size = config.collision_size
        chassis.shape = box
        chassis.position = config.collision_offset


func get_runtime_tuning() -> Dictionary:
    return {
        "mass_kg": config.mass_kg,
        "engine_torque_multiplier": config.engine_torque_multiplier,
        "ride_height_m": config.ride_height_m,
        "ride_height_smoothing": config.ride_height_smoothing,
        "suspension_spring_stiffness_n_m": config.suspension_spring_stiffness_n_m,
        "suspension_damping_n_s_m": config.suspension_damping_n_s_m,
        "front_grip_multiplier": runtime_front_grip_multiplier,
        "rear_grip_multiplier": runtime_rear_grip_multiplier,
        "max_steer_angle_deg": rad_to_deg(config.max_steer_angle_rad),
        "max_brake_torque_nm": config.max_brake_torque_nm,
        "handbrake_torque_nm": config.handbrake_torque_nm,
        "drag_coefficient": config.drag_coefficient,
        "downforce_coefficient": config.downforce_coefficient,
    }


func apply_runtime_tuning(values: Dictionary) -> void:
    if config == null:
        return
    for key in values:
        var value := float(values[key])
        match String(key):
            "mass_kg":
                config.mass_kg = clampf(value, 700.0, 2600.0)
            "engine_torque_multiplier":
                config.engine_torque_multiplier = clampf(value, 0.5, 2.0)
            "ride_height_m":
                config.ride_height_m = clampf(value, 0.4, 1.0)
            "ride_height_smoothing":
                config.ride_height_smoothing = clampf(value, 1.0, 30.0)
            "suspension_spring_stiffness_n_m":
                config.suspension_spring_stiffness_n_m = clampf(value, 12000.0, 65000.0)
            "suspension_damping_n_s_m":
                config.suspension_damping_n_s_m = clampf(value, 500.0, 10000.0)
            "front_grip_multiplier":
                runtime_front_grip_multiplier = clampf(value, 0.5, 1.8)
            "rear_grip_multiplier":
                runtime_rear_grip_multiplier = clampf(value, 0.5, 1.8)
            "max_steer_angle_deg":
                config.max_steer_angle_rad = deg_to_rad(clampf(value, 10.0, 50.0))
            "max_brake_torque_nm":
                config.max_brake_torque_nm = clampf(value, 1000.0, 9000.0)
            "handbrake_torque_nm":
                config.handbrake_torque_nm = clampf(value, 1000.0, 12000.0)
            "drag_coefficient":
                config.drag_coefficient = clampf(value, 0.1, 0.9)
            "downforce_coefficient":
                config.downforce_coefficient = clampf(value, 0.0, 1.8)
    _apply_config_to_body()


func reset_runtime_tuning() -> void:
    if default_config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    runtime_front_grip_multiplier = 1.0
    runtime_rear_grip_multiplier = 1.0
    _apply_config_to_body()
