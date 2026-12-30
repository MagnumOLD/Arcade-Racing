class_name VehicleController
extends Node3D

signal telemetry_updated(data: Dictionary)

const VehicleSuspension = preload("res://game/scripts/vehicle/vehicle_suspension.gd")
const VehicleBodyDynamics = preload("res://game/scripts/vehicle/vehicle_body_dynamics.gd")
const VehicleTireSystem = preload("res://game/scripts/vehicle/vehicle_tire_system.gd")
const VehicleAerodynamics = preload("res://game/scripts/vehicle/vehicle_aerodynamics.gd")
const VehicleSteering = preload("res://game/scripts/vehicle/vehicle_steering.gd")
const VehicleBrakeSystem = preload("res://game/scripts/vehicle/vehicle_brake_system.gd")
const VehicleWheelDynamics = preload("res://game/scripts/vehicle/vehicle_wheel_dynamics.gd")
const VehiclePlayerInput = preload("res://game/scripts/vehicle/vehicle_player_input.gd")
const VehicleWheelVisuals = preload("res://game/scripts/vehicle/vehicle_wheel_visuals.gd")
const VehicleBodySetup = preload("res://game/scripts/vehicle/vehicle_body_setup.gd")
const VehicleDifferential = preload("res://game/scripts/vehicle/vehicle_differential.gd")
const VehiclePhysicsBodyScript = preload("res://game/scripts/vehicle/vehicle_physics_body.gd")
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
var physics_body: RigidBody3D
var _powertrain: VehiclePowertrain
var _steering: VehicleSteering

var _wheel_states: Array[Dictionary] = []
var _suspension: VehicleSuspension = VehicleSuspension.new()
var _body_dynamics: VehicleBodyDynamics = VehicleBodyDynamics.new()
var _controls := {
    "throttle": 0.0,
    "brake": 0.0,
    "steering": 0.0,
    "handbrake": 0.0,
}
var wheel_visuals_found: int = 0
var default_config: VehicleConfig


func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    var body := RigidBody3D.new()
    body.name = "PhysicsBody"
    body.set_script(VehiclePhysicsBodyScript)
    body.set("controller", self)
    physics_body = body
    add_child(physics_body)

    _apply_config_to_body()
    physics_body.collision_layer = 4
    physics_body.collision_mask = 11
    physics_body.continuous_cd = true
    physics_body.contact_monitor = true
    physics_body.max_contacts_reported = 8
    physics_body.body_entered.connect(_on_body_entered)
    physics_body.sleeping = false
    engine_rpm = config.idle_rpm
    _powertrain = VehiclePowertrain.new()
    _powertrain.initialize(config)
    _steering = VehicleSteering.new()

    VehicleBodySetup.create_chassis_collision(physics_body, config)

    if model_scene != null:
        var instance := model_scene.instantiate()
        if instance is Node3D:
            var model_root := instance as Node3D
            model_root.name = "VehicleModel"
            model_root.position = config.model_offset
            model_root.rotation.y = config.model_yaw_offset
            physics_body.add_child(model_root)
            wheel_visuals_found = VehicleWheelVisuals.setup_wheels(model_root, physics_body, config, _wheel_states, _suspension)
        else:
            push_error("Vehicle model root must inherit Node3D.")
    if _wheel_states.size() != 4:
        for wheel in _wheel_states:
            var pivot := wheel["steer_pivot"] as Node3D
            if is_instance_valid(pivot):
                pivot.queue_free()
        _wheel_states.clear()
        _suspension.reset()
        wheel_visuals_found = VehicleWheelVisuals.setup_fallback_wheels(physics_body, config, _wheel_states, _suspension)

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

    _steering.update(
        float(_controls["steering"]),
        speed_mps,
        config,
        delta
    )

    VehicleWheelVisuals.update_wheels(_wheel_states, _steering.current_angle_rad, config, delta)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if config == null or _wheel_states.size() != 4:
        return

    var dt := state.step
    var handbrake_input := float(_controls["handbrake"])
    var body_state: Dictionary = _body_dynamics.update(state, handbrake_input, dt)
    var body_basis: Basis = body_state["body_basis"]
    var up: Vector3 = body_state["up"]
    var forward: Vector3 = body_state["forward"]
    var right: Vector3 = body_state["right"]
    speed_mps = float(body_state["speed_mps"])
    body_slip_angle = float(body_state["slip_angle_rad"])
    yaw_rate = float(body_state["yaw_rate_rad_s"])
    var steer_angle := _steering.current_angle_rad
    var brake_command := float(_controls["brake"])
    var throttle_command := float(_controls["throttle"])

    is_reversing = _powertrain.update_reverse_state(
        throttle_command,
        brake_command,
        speed_mps
    )
    var throttle_input := brake_command if is_reversing else throttle_command
    var brake_input := 0.0 if is_reversing else brake_command

    var average_driven_omega := _suspension.update(state, physics_body, config, _wheel_states, steer_angle)
    var driven_wheel_count := 0
    for wheel_state in _wheel_states:
        if bool(wheel_state["is_driven"]):
            driven_wheel_count += 1

    var total_drive_torque := _powertrain.update(
        config,
        dt,
        average_driven_omega,
        speed_mps,
        throttle_input,
        is_reversing
    )
    engine_rpm = _powertrain.engine_rpm
    current_gear = _powertrain.current_gear
    var wheel_loads: Array[float] = []
    var wheel_slips: Array[float] = []
    var wheel_long_slips: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lateral_forces: Array[float] = []
    var wheel_forward_alignments: Array[float] = []
    var contact_count := 0
    var driven_slip_sum := 0.0
    var driven_slip_count := 0

    # Simple arcade tyres: direct force response, progressive grip loss at high
    # slip angles, and one shared friction limit for braking, drive and cornering.
    for index in range(4):
        var wheel: Dictionary = _wheel_states[index]
        var omega := float(wheel["omega"])
        var normal_load := float(wheel["normal_load"])
        var is_front: bool = bool(wheel["is_front"])
        var is_driven: bool = bool(wheel["is_driven"])
        var longitudinal_force := 0.0
        var lateral_force := 0.0
        var long_slip := 0.0
        var slip_angle := 0.0
        var axle_multiplier := config.front_tire_grip_multiplier if is_front else config.rear_tire_grip_multiplier
        var tire_result: Dictionary = VehicleTireSystem.evaluate(
            wheel,
            config,
            axle_multiplier,
            handbrake_input,
            _body_dynamics.drift_state
        )
        var surface_friction := float(tire_result["surface_friction"])
        if bool(wheel["contact"]) and normal_load > 1.0:
            contact_count += 1
            longitudinal_force = float(tire_result["longitudinal_force"])
            lateral_force = float(tire_result["lateral_force"])
            long_slip = float(tire_result["long_slip_ratio"])
            slip_angle = float(tire_result["slip_angle"])
            var tire_forward: Vector3 = wheel["wheel_forward"]
            var tire_right: Vector3 = wheel["wheel_right"]
            var tire_offset: Vector3 = wheel["contact_offset"]
            var tire_force := tire_forward * longitudinal_force + tire_right * lateral_force
            state.apply_force(tire_force, tire_offset)

        var wheel_brake_torque := VehicleBrakeSystem.calculate_wheel_brake_torque(
            config,
            is_front,
            brake_input,
            handbrake_input,
            omega,
            float(wheel["longitudinal_speed"])
        )
        var wheel_drive_torque := VehicleDifferential.distribute_torque(total_drive_torque, index, _wheel_states, config)
        omega = VehicleWheelDynamics.integrate_angular_velocity(
            omega,
            wheel_drive_torque,
            wheel_brake_torque,
            longitudinal_force,
            config.wheel_radius,
            config.wheel_inertia_kg_m2,
            float(wheel["longitudinal_speed"]),
            brake_input,
            dt
        )

        wheel["omega"] = omega
        wheel["long_slip"] = long_slip
        wheel["slip_angle"] = slip_angle
        wheel["surface_friction"] = surface_friction
        _wheel_states[index] = wheel

        wheel_loads.append(normal_load)
        wheel_slips.append(absf(slip_angle))
        wheel_long_slips.append(absf(long_slip))
        wheel_long_forces.append(longitudinal_force)
        wheel_lateral_forces.append(lateral_force)
        var alignment_forward: Vector3 = wheel["wheel_forward"]
        wheel_forward_alignments.append(alignment_forward.dot(forward) if bool(wheel["contact"]) else 1.0)
        if is_driven and bool(wheel["contact"]):
            driven_slip_sum += absf(long_slip)
            driven_slip_count += 1

    VehicleAerodynamics.apply_forces(state, config, forward, up, speed_mps)

    var wheel_contact_details: Array[Dictionary] = []
    for wheel_index in range(_wheel_states.size()):
        var wheel: Dictionary = _wheel_states[wheel_index]
        var hit_collider := wheel.get("collider") as Node
        wheel_contact_details.append({
            "name": String(wheel["name"]),
            "is_front": bool(wheel["is_front"]),
            "anchor_local": wheel["anchor_local"],
            "surface_friction": float(wheel.get("surface_friction", 1.0)),
            "contact": bool(wheel["contact"]),
            "road_height_m": float(wheel["road_height_m"]),
            "compression_m": float(wheel.get("compression", 0.0)),
            "raw_compression_m": float(wheel.get("raw_compression", 0.0)),
            "suspension_compression_velocity_mps": float(wheel.get("suspension_compression_velocity", 0.0)),
            "suspension_force_n": float(wheel.get("suspension_force", 0.0)),
            "normal_load_n": float(wheel["normal_load"]),
            "longitudinal_force_n": float(wheel_long_forces[wheel_index]),
            "lateral_force_n": float(wheel_lateral_forces[wheel_index]),
            "slip_angle_deg": rad_to_deg(float(wheel["slip_angle"])),
            "omega_rad_s": float(wheel["omega"]),
            "contact_point": wheel["contact_point"],
            "contact_normal": wheel["contact_normal"],
            "collider_name": hit_collider.name if hit_collider != null else "",
        })

    var average_driven_slip := driven_slip_sum / maxf(float(driven_slip_count), 1.0)
    var local_angular_velocity: Vector3 = body_basis.inverse() * state.angular_velocity
    var roll_angle_rad := atan2(right.dot(Vector3.UP), up.dot(Vector3.UP))
    telemetry = {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "engine_rpm": engine_rpm,
        "gear": "R" if is_reversing else str(current_gear),
        "throttle": throttle_input,
        "brake": brake_input,
        "handbrake": handbrake_input,
        "steering": float(_controls["steering"]),
        "slip_angle_deg": rad_to_deg(body_slip_angle),
        "yaw_rate": yaw_rate,
        "roll_rate_rad_s": local_angular_velocity.x,
        "pitch_rate_rad_s": local_angular_velocity.z,
        "roll_angle_deg": rad_to_deg(roll_angle_rad),
        "wheel_contacts": contact_count,
        "wheel_contact_details": wheel_contact_details,
        "is_reversing": is_reversing,
        "reverse_latched": is_reversing,
        "wheel_visuals_found": wheel_visuals_found,
        "wheel_loads": wheel_loads,
        "wheel_slip_angles_deg": wheel_slips.map(func(value): return rad_to_deg(value)),
        "wheel_long_slip_ratios": wheel_long_slips,
        "wheel_longitudinal_forces_n": wheel_long_forces,
        "wheel_lateral_forces_n": wheel_lateral_forces,
        "wheel_forward_alignments": wheel_forward_alignments,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": forward,
        "forward_speed_mps": speed_mps,
        "linear_speed_mps": state.linear_velocity.length(),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
        "drive_torque_nm": total_drive_torque,
        "average_driven_wheel_omega": average_driven_omega,
        "average_driven_slip_ratio": average_driven_slip,
        "traction_control_scale": 1.0,
    }
    telemetry_updated.emit(telemetry)

func get_telemetry() -> Dictionary:
    return telemetry.duplicate(true)


func _apply_config_to_body() -> void:
    if physics_body != null:
        VehicleBodySetup.apply_config(physics_body, config)


func get_runtime_tuning() -> Dictionary:
    return {
        "mass_kg": config.mass_kg,
        "engine_torque_multiplier": config.engine_torque_multiplier,
        "ride_height_m": config.ride_height_m,
        "ride_height_smoothing": config.ride_height_smoothing,
        "suspension_rest_length_m": config.suspension_rest_length,
        "suspension_compression_travel_m": config.suspension_compression_travel_m,
        "suspension_rebound_travel_m": config.suspension_rebound_travel_m,
        "suspension_spring_stiffness_n_m": config.suspension_spring_stiffness_n_m,
        "suspension_damping_n_s_m": config.suspension_damping_n_s_m,
        "front_grip_multiplier": config.front_tire_grip_multiplier,
        "rear_grip_multiplier": config.rear_tire_grip_multiplier,
        "tire_peak_friction": config.tire_static_friction,
        "tire_sliding_friction": config.tire_sliding_friction,
        "tire_peak_slip_angle_deg": rad_to_deg(config.tire_peak_slip_angle_rad),
        "tire_slide_slip_angle_deg": minf(rad_to_deg(config.tire_slide_angle_rad), 25.0),
        "tire_high_slip_lateral_grip_percent": config.tire_high_slip_lateral_grip_ratio * 100.0,
        "max_steer_angle_deg": rad_to_deg(config.max_steer_angle_rad),
        "max_brake_torque_nm": config.max_brake_torque_nm,
        "handbrake_torque_nm": config.handbrake_torque_nm,
        "drag_coefficient": config.drag_coefficient,
        "downforce_coefficient": config.downforce_coefficient,
    }


func apply_runtime_tuning(values: Dictionary) -> void:
    if config == null:
        return
    var peak_slip_angle_deg := rad_to_deg(config.tire_peak_slip_angle_rad)
    var slide_slip_angle_deg := rad_to_deg(config.tire_slide_angle_rad)
    var has_peak_slip_angle := values.has("tire_peak_slip_angle_deg")
    var has_slide_slip_angle := values.has("tire_slide_slip_angle_deg")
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
            "suspension_rest_length_m":
                config.suspension_rest_length = clampf(value, 0.25, 0.50)
            "suspension_compression_travel_m":
                config.suspension_compression_travel_m = clampf(value, 0.05, 0.20)
            "suspension_rebound_travel_m":
                config.suspension_rebound_travel_m = clampf(value, 0.03, 0.15)
            "suspension_spring_stiffness_n_m":
                config.suspension_spring_stiffness_n_m = clampf(value, 12000.0, 65000.0)
            "suspension_damping_n_s_m":
                config.suspension_damping_n_s_m = clampf(value, 500.0, 10000.0)
            "front_grip_multiplier":
                config.front_tire_grip_multiplier = clampf(value, 0.5, 1.8)
            "rear_grip_multiplier":
                config.rear_tire_grip_multiplier = clampf(value, 0.5, 1.8)
            "tire_peak_friction":
                config.tire_static_friction = clampf(value, 0.5, 2.0)
            "tire_sliding_friction":
                config.tire_sliding_friction = clampf(value, 0.3, 1.8)
            "tire_high_slip_lateral_grip_percent":
                config.tire_high_slip_lateral_grip_ratio = clampf(value / 100.0, 0.5, 1.0)
            "tire_peak_slip_angle_deg":
                peak_slip_angle_deg = clampf(value, 1.0, 20.0)
            "tire_slide_slip_angle_deg":
                slide_slip_angle_deg = clampf(value, 10.0, 25.0)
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
    if has_peak_slip_angle or has_slide_slip_angle:
        if has_peak_slip_angle and has_slide_slip_angle:
            slide_slip_angle_deg = maxf(slide_slip_angle_deg, peak_slip_angle_deg + 0.5)
        elif has_peak_slip_angle:
            peak_slip_angle_deg = minf(peak_slip_angle_deg, slide_slip_angle_deg - 0.5)
        else:
            slide_slip_angle_deg = maxf(slide_slip_angle_deg, peak_slip_angle_deg + 0.5)
        config.tire_peak_slip_angle_rad = deg_to_rad(peak_slip_angle_deg)
        config.tire_slide_angle_rad = deg_to_rad(slide_slip_angle_deg)
    _apply_config_to_body()


func reset_runtime_tuning() -> void:
    if default_config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    _apply_config_to_body()

