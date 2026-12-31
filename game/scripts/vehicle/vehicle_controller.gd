class_name VehicleController
extends RigidBody3D

signal telemetry_updated(data: Dictionary)

const ArcadeEngineTransmission = preload("res://game/scripts/vehicle/arcade_engine_transmission.gd")
const ArcadeTiresGrip = preload("res://game/scripts/vehicle/arcade_tires_grip.gd")
const ArcadeSuspension = preload("res://game/scripts/vehicle/arcade_suspension.gd")
const ArcadeSteering = preload("res://game/scripts/vehicle/arcade_steering.gd")
const ArcadeTurnDrift = preload("res://game/scripts/vehicle/arcade_turn_drift.gd")
const ArcadeStability = preload("res://game/scripts/vehicle/arcade_stability.gd")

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

var _model_root: Node3D
var _wheel_visuals: Array[Dictionary] = []
var _controls := {"throttle": 0.0, "brake": 0.0, "steering": 0.0, "handbrake": 0.0}
var _drift_amount: float = 0.0
var _reverse_latched: bool = false
var _suspension_visual_state: Dictionary = {"roll": 0.0, "pitch": 0.0}
var _previous_roll: float = 0.0
var _previous_pitch: float = 0.0
var wheel_visuals_found: int = 0
var default_config: VehicleConfig


func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    mass = config.mass_kg
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = config.center_of_mass_offset
    linear_damp = config.linear_damp
    angular_damp = config.angular_damp
    collision_layer = 4
    collision_mask = 11
    continuous_cd = true
    contact_monitor = true
    max_contacts_reported = 8
    body_entered.connect(_on_body_entered)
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
        set_controls(
            Input.get_action_strength("accelerate"),
            Input.get_action_strength("brake"),
            Input.get_axis("steer_left", "steer_right"),
            Input.get_action_strength("handbrake")
        )

    _update_wheel_visuals(delta)
    if _model_root != null:
        _suspension_visual_state = ArcadeSuspension.update_visual(
            _model_root,
            config,
            float(_controls["steering"]),
            speed_mps,
            float(_controls["throttle"]),
            float(_controls["brake"]),
            delta,
            _suspension_visual_state
        )


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if config == null:
        return

    var delta := state.step
    var body_basis := state.transform.basis.orthonormalized()
    var forward := -body_basis.z
    forward.y = 0.0
    forward = forward.normalized()
    if forward.length_squared() < 0.5:
        forward = Vector3.FORWARD
    var right := forward.cross(Vector3.UP).normalized()

    var old_forward_speed := state.linear_velocity.dot(forward)
    var lateral_speed := state.linear_velocity.dot(right)
    var old_lateral_speed := lateral_speed
    var throttle := float(_controls["throttle"])
    var brake := float(_controls["brake"])
    var steering := float(_controls["steering"])
    var handbrake := float(_controls["handbrake"])

    var engine_result := ArcadeEngineTransmission.update(
        delta, config, old_forward_speed, throttle, brake, handbrake,
        engine_rpm, _reverse_latched
    )
    var forward_speed := float(engine_result["speed_mps"])
    engine_rpm = float(engine_result["engine_rpm"])
    current_gear = int(engine_result["gear"])
    is_reversing = bool(engine_result["is_reversing"])
    _reverse_latched = is_reversing

    var drift_result := ArcadeTurnDrift.update(
        config, _drift_amount, steering, throttle, handbrake,
        old_forward_speed, lateral_speed, delta
    )
    _drift_amount = float(drift_result["amount"])
    var target_lateral_speed := float(drift_result["target_lateral_speed"])

    var grip := ArcadeTiresGrip.get_grip(config, _drift_amount, handbrake)
    lateral_speed = ArcadeStability.correct_lateral_speed(
        config, lateral_speed, target_lateral_speed, grip, _drift_amount, delta
    )
    yaw_rate = ArcadeSteering.get_yaw_rate(config, steering, forward_speed, _drift_amount)
    if handbrake > 0.1 and absf(forward_speed) > 2.0:
        yaw_rate *= 1.0 + handbrake * config.handbrake_turn_multiplier

    var ground_result := {
        "grounded": false,
        "height_y": state.transform.origin.y,
        "vertical_speed": state.linear_velocity.y,
    }
    if gravity_scale > 0.001:
        ground_result = ArcadeSuspension.update_ground(
            get_world_3d().direct_space_state,
            state.transform,
            get_rid(),
            config,
            state.linear_velocity.y,
            delta
        )
    var grounded := bool(ground_result["grounded"])
    var vertical_speed := state.linear_velocity.y
    if grounded:
        vertical_speed = float(ground_result["vertical_speed"])
    else:
        yaw_rate *= config.air_steering_factor

    # Apply simple arcade acceleration as central forces. The physics solver
    # remains responsible for collision impulses and dynamic prop movement.
    var safe_delta := maxf(delta, 0.0001)
    var forward_acceleration := (forward_speed - old_forward_speed) / safe_delta
    var lateral_acceleration := (lateral_speed - old_lateral_speed) / safe_delta
    state.apply_central_force(forward * forward_acceleration * mass)
    state.apply_central_force(right * lateral_acceleration * mass)
    if grounded and state.get_contact_count() == 0:
        var vertical_acceleration := (vertical_speed - state.linear_velocity.y) / safe_delta
        state.apply_central_force(Vector3.UP * vertical_acceleration * mass)
    state.angular_velocity = Vector3.UP * yaw_rate

    speed_mps = forward_speed
    body_slip_angle = atan2(lateral_speed, maxf(absf(forward_speed), 1.0))
    var roll := float(_suspension_visual_state.get("roll", 0.0))
    var pitch := float(_suspension_visual_state.get("pitch", 0.0))
    var roll_rate := (roll - _previous_roll) / maxf(delta, 0.0001)
    var pitch_rate := (pitch - _previous_pitch) / maxf(delta, 0.0001)
    _previous_roll = roll
    _previous_pitch = pitch

    var wheel_slips: Array[float] = []
    for _index in range(4):
        wheel_slips.append(absf(rad_to_deg(body_slip_angle)))

    telemetry = {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "engine_rpm": engine_rpm,
        "gear": "R" if is_reversing else str(current_gear),
        "throttle": float(engine_result["throttle"]),
        "brake": float(engine_result["brake"]),
        "handbrake": handbrake,
        "steering": steering,
        "slip_angle_deg": rad_to_deg(body_slip_angle),
        "yaw_rate": yaw_rate,
        "yaw_rate_rad_s": yaw_rate,
        "roll_rate_rad_s": roll_rate,
        "pitch_rate_rad_s": pitch_rate,
        "roll_angle_deg": rad_to_deg(roll),
        "wheel_contacts": 4 if grounded else 0,
        "grounded": grounded,
        "wheel_visuals_found": wheel_visuals_found,
        "wheel_slip_angles_deg": wheel_slips,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": forward,
        "forward_speed_mps": speed_mps,
        "linear_speed_mps": state.linear_velocity.length(),
        "drift_amount": _drift_amount,
        "drift_input_speed_kmh": absf(old_forward_speed) * 3.6,
        "grip_strength": grip,
        "is_reversing": is_reversing,
        "reverse_latched": _reverse_latched,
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
        var original_transform := wheel_node.transform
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

        _attach_rx7_brake_caliper(wheel_name, steer_pivot)
        _wheel_visuals.append({
            "steer_pivot": steer_pivot,
            "spin_pivot": spin_pivot,
            "is_front": config.front_wheel_names.has(wheel_name),
            "spin_angle": 0.0,
        })
        wheel_visuals_found += 1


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
            if part == null or part == wheel_root or wheel_root.is_ancestor_of(part):
                continue
            part.reparent(wheel_root, true)


func _attach_rx7_brake_caliper(wheel_name: String, steer_pivot: Node3D) -> void:
    if config.vehicle_id != &"rx7_fd3s" or _model_root == null:
        return

    var caliper_names := {
        "t01": "Entity96",
        "t02": "Entity102",
        "t03": "Entity108",
        "t04": "Entity114",
    }
    var caliper_name := String(caliper_names.get(wheel_name, ""))
    if caliper_name.is_empty():
        return
    var caliper := _model_root.find_child(caliper_name, true, false) as Node3D
    if caliper != null and caliper.get_parent() != steer_pivot:
        caliper.reparent(steer_pivot, true)


func _update_wheel_visuals(delta: float) -> void:
    if config == null:
        return
    var speed_factor := clampf(absf(speed_mps) / 75.0, 0.0, 1.0)
    var steer_limit := lerpf(
        deg_to_rad(config.max_wheel_steer_degrees),
        deg_to_rad(config.max_wheel_steer_degrees) * config.steering_high_speed_factor,
        speed_factor
    )
    var steer_angle := -float(_controls["steering"]) * steer_limit
    var spin_axis := config.wheel_spin_axis.normalized()
    if spin_axis.length_squared() < 0.5:
        spin_axis = Vector3.RIGHT

    for wheel in _wheel_visuals:
        var steer_pivot := wheel["steer_pivot"] as Node3D
        var spin_pivot := wheel["spin_pivot"] as Node3D
        if bool(wheel["is_front"]):
            steer_pivot.rotation.y = steer_angle
        else:
            steer_pivot.rotation.y = 0.0
        var spin_angle := float(wheel["spin_angle"]) + speed_mps / maxf(config.wheel_radius, 0.05) * delta
        wheel["spin_angle"] = spin_angle
        spin_pivot.basis = Basis(spin_axis, spin_angle)


func get_telemetry() -> Dictionary:
    return telemetry.duplicate(true)


func get_runtime_tuning() -> Dictionary:
    return {
        "mass_kg": config.mass_kg,
        "acceleration_mps2": config.acceleration_mps2,
        "max_speed_kmh": config.max_speed_kmh,
        "brake_deceleration_mps2": config.brake_deceleration_mps2,
        "engine_torque_multiplier": config.engine_torque_multiplier,
        "grip_strength": config.grip_strength,
        "drift_grip_strength": config.drift_grip_strength,
        "max_yaw_rate_degrees": config.max_yaw_rate_degrees,
        "steering_low_speed_factor": config.steering_low_speed_factor,
        "steering_high_speed_factor": config.steering_high_speed_factor,
        "drift_angle_degrees": config.drift_angle_degrees,
        "drift_initiation_speed_kmh": config.drift_initiation_speed_kmh,
        "drift_build_rate": config.drift_build_rate,
        "drift_recovery_rate": config.drift_recovery_rate,
        "stability_strength": config.stability_strength,
        "drift_stability_strength": config.drift_stability_strength,
        "ride_height_m": config.ride_height_m,
        "suspension_height_follow_speed_mps": config.suspension_height_follow_speed_mps,
        "visual_roll_degrees": config.visual_roll_degrees,
        "visual_pitch_degrees": config.visual_pitch_degrees,
        "visual_suspension_response": config.visual_suspension_response,
    }


func apply_runtime_tuning(values: Dictionary) -> void:
    if config == null:
        return
    for key in values:
        var value := float(values[key])
        match String(key):
            "mass_kg":
                config.mass_kg = clampf(value, 700.0, 2600.0)
                mass = config.mass_kg
            "acceleration_mps2":
                config.acceleration_mps2 = clampf(value, 2.0, 20.0)
            "max_speed_kmh":
                config.max_speed_kmh = clampf(value, 100.0, 380.0)
            "brake_deceleration_mps2":
                config.brake_deceleration_mps2 = clampf(value, 5.0, 35.0)
            "engine_torque_multiplier":
                config.engine_torque_multiplier = clampf(value, 0.5, 2.0)
            "grip_strength":
                config.grip_strength = clampf(value, 2.0, 30.0)
            "drift_grip_strength":
                config.drift_grip_strength = clampf(value, 0.5, 12.0)
            "max_yaw_rate_degrees":
                config.max_yaw_rate_degrees = clampf(value, 35.0, 180.0)
            "steering_low_speed_factor":
                config.steering_low_speed_factor = clampf(value, 0.2, 1.2)
            "steering_high_speed_factor":
                config.steering_high_speed_factor = clampf(value, 0.2, 1.2)
            "drift_angle_degrees":
                config.drift_angle_degrees = clampf(value, 5.0, 45.0)
            "drift_initiation_speed_kmh":
                config.drift_initiation_speed_kmh = clampf(value, 5.0, 120.0)
            "drift_build_rate":
                config.drift_build_rate = clampf(value, 0.5, 15.0)
            "drift_recovery_rate":
                config.drift_recovery_rate = clampf(value, 0.2, 12.0)
            "stability_strength":
                config.stability_strength = clampf(value, 1.0, 30.0)
            "drift_stability_strength":
                config.drift_stability_strength = clampf(value, 0.2, 15.0)
            "ride_height_m":
                config.ride_height_m = clampf(value, 0.35, 1.2)
            "suspension_height_follow_speed_mps":
                config.suspension_height_follow_speed_mps = clampf(value, 2.0, 30.0)
            "visual_roll_degrees":
                config.visual_roll_degrees = clampf(value, 0.0, 15.0)
            "visual_pitch_degrees":
                config.visual_pitch_degrees = clampf(value, 0.0, 12.0)
            "visual_suspension_response":
                config.visual_suspension_response = clampf(value, 1.0, 25.0)
    _apply_runtime_config()


func _apply_runtime_config() -> void:
    mass = config.mass_kg
    center_of_mass = config.center_of_mass_offset
    linear_damp = config.linear_damp
    angular_damp = config.angular_damp
    var chassis := get_node_or_null("ChassisCollision") as CollisionShape3D
    if chassis != null and chassis.shape is BoxShape3D:
        var box := (chassis.shape as BoxShape3D).duplicate() as BoxShape3D
        box.size = config.collision_size
        chassis.shape = box
        chassis.position = config.collision_offset


func reset_runtime_tuning() -> void:
    if default_config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    _apply_runtime_config()
