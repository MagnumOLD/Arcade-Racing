class_name VehicleController
extends RigidBody3D

signal telemetry_updated(data: Dictionary)

const CENTER_OF_MASS_HEIGHT_M := -0.12
const SUSPENSION_REST_LENGTH_M := 0.34
const STEERING_RATE_RAD_S := 4.5
const RAY_START_OFFSET_M := 0.20
const MIN_DIRECTION_SPEED_MPS := 1.0
const WHEEL_NAMES := ["front_left", "front_right", "rear_left", "rear_right"]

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
var _model_root: Node3D
var _wheel_visuals: Array[Dictionary] = []
var _wheel_runtime: Array[Dictionary] = []
var _controls := {"throttle": 0.0, "brake": 0.0, "reverse": 0.0, "steering": 0.0, "handbrake": 0.0}
var _steering_angle: float = 0.0
var _shift_timer: float = 0.0
var _wheel_contacts: int = 0
var _wheel_loads: Array[float] = []
var _wheel_details: Array[Dictionary] = []
var _wheel_slip_angles: Array[float] = []


func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    _apply_config_to_body()
    collision_layer = 4
    collision_mask = 11
    continuous_cd = true
    can_sleep = false
    sleeping = false
    engine_rpm = config.idle_rpm
    _create_chassis_collision()
    _initialize_wheels()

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


func set_controls(throttle: float, brake: float, steering: float, handbrake: float, reverse: float = 0.0) -> void:
    _controls["throttle"] = clampf(throttle, 0.0, 1.0)
    _controls["brake"] = clampf(brake, 0.0, 1.0)
    _controls["reverse"] = clampf(reverse, 0.0, 1.0)
    _controls["steering"] = clampf(steering, -1.0, 1.0)
    _controls["handbrake"] = clampf(handbrake, 0.0, 1.0)


func _physics_process(delta: float) -> void:
    var default_gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", PhysicsRuntimeConfig.DEFAULT_GRAVITY))
    gravity_scale = PhysicsRuntimeConfig.gravity_mps2 / maxf(absf(default_gravity), 0.001)

    if input_enabled:
        set_controls(
            Input.get_action_strength("accelerate"),
            Input.get_action_strength("brake"),
            Input.get_axis("steer_left", "steer_right"),
            Input.get_action_strength("handbrake"),
            Input.get_action_strength("reverse")
        )
        if Input.is_action_just_pressed("gear_neutral"):
            current_gear = 0
            _shift_timer = maxf(config.shift_time_s, 0.0)
        elif not config.automatic_transmission:
            if Input.is_action_just_pressed("gear_up"):
                _request_gear_change(1)
            elif Input.is_action_just_pressed("gear_down"):
                _request_gear_change(-1)

    var steer_limit := config.max_steer_angle_rad
    var speed_fraction := clampf(absf(speed_mps) / maxf(config.max_speed_kmh / 3.6, 1.0), 0.0, 1.0)
    var high_speed_factor := lerpf(1.0, config.high_speed_steer_factor, smoothstep(0.0, 1.0, speed_fraction))
    var target_steering := -float(_controls["steering"]) * steer_limit * high_speed_factor
    _steering_angle = move_toward(_steering_angle, target_steering, STEERING_RATE_RAD_S * delta)

    for wheel_index in range(_wheel_visuals.size()):
        var wheel := _wheel_visuals[wheel_index]
        var pivot := wheel["steer_pivot"] as Node3D
        var spin := wheel["spin_pivot"] as Node3D
        var is_front := bool(wheel["front"])
        pivot.rotation.y = _steering_angle if is_front else 0.0
        var wheel_speed := float(_wheel_runtime[wheel_index].get("angular_speed", 0.0)) if wheel_index < _wheel_runtime.size() else 0.0
        if wheel_index < _wheel_runtime.size():
            var wheel_state: Dictionary = _wheel_runtime[wheel_index]
            var target_body_position: Vector3 = wheel["base_body_position"]
            target_body_position.y = float(wheel_state["anchor_local"].y) - float(wheel_state.get("suspension_length", SUSPENSION_REST_LENGTH_M))
            var visual_parent := pivot.get_parent() as Node3D
            if visual_parent != null:
                pivot.position = visual_parent.to_local(to_global(target_body_position))
        wheel["angle"] = float(wheel["angle"]) + wheel_speed * delta
        var axis := config.wheel_spin_axis.normalized()
        if axis.length_squared() < 0.5:
            axis = Vector3.RIGHT
        spin.basis = Basis(axis, float(wheel["angle"]))

    if not telemetry.is_empty():
        telemetry_updated.emit(telemetry)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if config == null:
        return

    var delta := state.step
    if delta <= 0.0:
        return

    var body_transform := state.transform
    var body_basis := body_transform.basis.orthonormalized()
    var body_up := body_basis.y.normalized()
    var body_forward := -body_basis.z.normalized()
    var body_right := body_basis.x.normalized()
    speed_mps = state.linear_velocity.dot(body_forward)
    body_slip_angle = atan2(state.linear_velocity.dot(body_right), maxf(absf(speed_mps), 1.0))
    yaw_rate = state.angular_velocity.dot(body_up)

    _resolve_direction_request()
    _update_transmission(delta)

    var throttle := float(_controls["throttle"])
    var reverse_input := float(_controls["reverse"])
    var service_brake := float(_controls["brake"])
    if current_gear == -1 and throttle > 0.05 and speed_mps < -MIN_DIRECTION_SPEED_MPS:
        service_brake = maxf(service_brake, throttle)
    elif current_gear != -1 and reverse_input > 0.05 and speed_mps > MIN_DIRECTION_SPEED_MPS:
        service_brake = maxf(service_brake, reverse_input)

    var drive_input := reverse_input if current_gear == -1 else throttle
    if (current_gear == -1 and speed_mps > MIN_DIRECTION_SPEED_MPS) or (current_gear != -1 and speed_mps < -MIN_DIRECTION_SPEED_MPS):
        drive_input = 0.0
    if _shift_timer > 0.0:
        drive_input = 0.0

    var gear_ratio := _current_gear_ratio()
    var engine_torque := config.torque_at_rpm(engine_rpm) * config.engine_torque_multiplier * drive_input
    if engine_rpm >= config.redline_rpm - 1.0:
        engine_torque = 0.0
    if current_gear == 0:
        engine_torque = 0.0
    var total_drive_torque := engine_torque * absf(gear_ratio) * config.final_drive_ratio * config.drivetrain_efficiency
    var maximum_speed := maxf(config.max_speed_kmh / 3.6, 1.0)
    var speed_for_limit := absf(speed_mps)
    if speed_for_limit > maximum_speed * 0.82:
        var speed_scale := 1.0 - smoothstep(maximum_speed * 0.82, maximum_speed, speed_for_limit)
        total_drive_torque *= clampf(speed_scale, 0.0, 1.0)

    var wheel_angular_speeds: Array[float] = []
    var driven_wheel_count := _driven_wheel_count()
    var average_driven_rpm := 0.0
    for wheel_index in range(4):
        var wheel_state: Dictionary = _wheel_runtime[wheel_index]
        var angular_speed := float(wheel_state.get("angular_speed", 0.0))
        wheel_angular_speeds.append(angular_speed)
        if _is_driven_wheel(wheel_index):
            average_driven_rpm += absf(angular_speed)
    if driven_wheel_count > 0:
        average_driven_rpm /= float(driven_wheel_count)
    _update_engine_rpm(average_driven_rpm, delta, drive_input)

    var total_speed := state.linear_velocity.length()
    if total_speed > 0.05:
        var drag_force := 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.drag_coefficient * config.frontal_area_m2 * total_speed * total_speed
        var rolling_force := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * 0.015
        state.apply_central_force(-state.linear_velocity.normalized() * (drag_force + rolling_force))

    _wheel_contacts = 0
    _wheel_loads.clear()
    _wheel_details.clear()
    _wheel_slip_angles.clear()
    var space_state := state.get_space_state()
    var total_normal_load := 0.0

    for wheel_index in range(4):
        var wheel := _wheel_runtime[wheel_index]
        var anchor_local: Vector3 = wheel["anchor_local"]
        var ray_origin := body_transform * (anchor_local + Vector3.UP * RAY_START_OFFSET_M)
        var ray_direction := -body_up
        var ray_length := SUSPENSION_REST_LENGTH_M + config.wheel_radius + RAY_START_OFFSET_M
        var query := PhysicsRayQueryParameters3D.create(
            ray_origin,
            ray_origin + ray_direction * ray_length,
            config.wheel_query_collision_mask,
            [get_rid()]
        )
        query.collide_with_areas = false
        var hit := space_state.intersect_ray(query)
        var normal_load := 0.0
        var longitudinal_force := 0.0
        var lateral_force := 0.0
        var slip_angle := 0.0
        var slip_ratio := 0.0
        var contact_point := ray_origin + ray_direction * ray_length
        var surface_grip := 1.0
        var compression := 0.0
        var suspension_length := SUSPENSION_REST_LENGTH_M
        var suspension_force := 0.0
        var wheel_omega := wheel_angular_speeds[wheel_index]
        var is_front := bool(wheel["front"])

        var drive_torque := _wheel_drive_torque(total_drive_torque, wheel_index)
        if current_gear == -1:
            drive_torque = -drive_torque
        if _shift_timer > 0.0:
            drive_torque = 0.0
        if service_brake <= 0.0 and drive_input <= 0.0 and current_gear > 0 and absf(speed_mps) > 0.5:
            var engine_brake := config.engine_braking_nm * absf(gear_ratio) * config.final_drive_ratio / maxf(float(driven_wheel_count), 1.0)
            drive_torque -= signf(wheel_omega if absf(wheel_omega) > 0.1 else speed_mps) * engine_brake

        var brake_torque := _wheel_brake_torque(service_brake, float(_controls["handbrake"]), wheel_index)
        var wheel_inertia := maxf(config.wheel_inertia_kg_m2, 0.1)
        var wheel_omega_after_drive := wheel_omega + drive_torque / wheel_inertia * delta
        var wheel_locked := false
        if brake_torque > 0.0:
            var brake_direction := signf(wheel_omega_after_drive)
            if absf(brake_direction) < 0.1:
                brake_direction = signf(speed_mps)
            if absf(brake_direction) < 0.1:
                brake_direction = signf(drive_torque)
            var brake_delta := brake_torque / wheel_inertia * delta
            if absf(wheel_omega_after_drive) <= brake_delta:
                wheel_omega = 0.0
                wheel_locked = true
            else:
                wheel_omega = wheel_omega_after_drive - brake_direction * brake_delta
        else:
            wheel_omega = wheel_omega_after_drive

        if not hit.is_empty():
            _wheel_contacts += 1
            contact_point = hit["position"]
            var contact_normal: Vector3 = hit["normal"]
            contact_normal = contact_normal.normalized()
            var hit_distance: float = ray_origin.distance_to(contact_point)
            suspension_length = clampf(hit_distance - RAY_START_OFFSET_M - config.wheel_radius, 0.0, SUSPENSION_REST_LENGTH_M)
            compression = SUSPENSION_REST_LENGTH_M - suspension_length
            var force_offset := contact_point - body_transform.origin
            var center_of_mass_world := body_transform * center_of_mass
            var point_velocity := state.linear_velocity + state.angular_velocity.cross(contact_point - center_of_mass_world)
            var suspension_velocity := point_velocity.dot(body_up)
            suspension_force = maxf(0.0, config.suspension_spring_stiffness_n_m * compression - config.suspension_damping_n_s_m * suspension_velocity)
            normal_load = suspension_force
            if normal_load > 0.0:
                state.apply_force(body_up * normal_load, force_offset)

                var steering_basis := Basis(body_up, _steering_angle) if is_front else Basis.IDENTITY
                var wheel_forward := (steering_basis * body_forward).slide(contact_normal).normalized()
                if wheel_forward.length_squared() < 0.5:
                    wheel_forward = body_forward.slide(contact_normal).normalized()
                var wheel_right := wheel_forward.cross(contact_normal).normalized()
                if wheel_right.dot(body_right) < 0.0:
                    wheel_right = -wheel_right

                var longitudinal_speed := point_velocity.dot(wheel_forward)
                var lateral_speed := point_velocity.dot(wheel_right)
                slip_angle = atan2(lateral_speed, maxf(absf(longitudinal_speed), 2.0))
                slip_ratio = (wheel_omega * config.wheel_radius - longitudinal_speed) / maxf(absf(longitudinal_speed), 2.0)
                surface_grip = _get_surface_grip(hit.get("collider"))
                var grip_limit := config.tire_grip * surface_grip * PhysicsRuntimeConfig.surface_grip_multiplier * normal_load
                longitudinal_force = clampf(slip_ratio * 4.5 * grip_limit, -grip_limit, grip_limit)
                lateral_force = clampf(-slip_angle * 4.0 * grip_limit, -grip_limit, grip_limit)
                var combined_force := Vector2(longitudinal_force, lateral_force)
                if combined_force.length() > grip_limit and grip_limit > 0.0:
                    combined_force = combined_force.normalized() * grip_limit
                    longitudinal_force = combined_force.x
                    lateral_force = combined_force.y
                var tire_force := wheel_forward * longitudinal_force + wheel_right * lateral_force
                state.apply_force(tire_force, force_offset)
                if wheel_locked:
                    wheel_omega = 0.0
                else:
                    wheel_omega -= longitudinal_force * config.wheel_radius / wheel_inertia * delta

        if not is_finite(wheel_omega):
            wheel_omega = 0.0
        _wheel_runtime[wheel_index]["angular_speed"] = wheel_omega
        _wheel_runtime[wheel_index]["suspension_length"] = suspension_length
        _wheel_loads.append(normal_load)
        total_normal_load += normal_load
        _wheel_slip_angles.append(rad_to_deg(absf(slip_angle)))
        _wheel_details.append({
            "name": WHEEL_NAMES[wheel_index],
            "contact": not hit.is_empty(),
            "contact_point": contact_point,
            "normal_load_n": normal_load,
            "suspension_force_n": suspension_force,
            "compression_m": compression,
            "suspension_length_m": suspension_length,
            "surface_grip": surface_grip,
            "longitudinal_force_n": longitudinal_force,
            "lateral_force_n": lateral_force,
            "slip_angle_deg": rad_to_deg(slip_angle),
            "slip_ratio": slip_ratio,
            "locked": wheel_locked,
            "angular_speed_rad_s": wheel_omega,
        })

    var current_forward_speed := state.linear_velocity.dot(body_forward)
    if absf(current_forward_speed) > maximum_speed:
        var excess := absf(current_forward_speed) - maximum_speed
        state.apply_central_force(-body_forward * signf(current_forward_speed) * minf(excess * config.mass_kg * 4.0, config.mass_kg * 18.0))

    telemetry = {
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "slip_angle_deg": rad_to_deg(body_slip_angle),
        "roll_angle_deg": rad_to_deg(body_transform.basis.get_euler().z),
        "roll_rate_rad_s": state.angular_velocity.dot(body_basis.z),
        "pitch_rate_rad_s": state.angular_velocity.dot(body_basis.x),
        "yaw_rate_rad_s": yaw_rate,
        "engine_rpm": engine_rpm,
        "engine_power_kw": config.power_kw_at_rpm(engine_rpm),
        "gear": _gear_display(),
        "gear_index": current_gear,
        "throttle": throttle,
        "brake": service_brake,
        "reverse": reverse_input,
        "handbrake": float(_controls["handbrake"]),
        "steering": float(_controls["steering"]),
        "steering_angle_rad": _steering_angle,
        "wheel_contacts": _wheel_contacts,
        "wheel_contact_details": _wheel_details.duplicate(true),
        "wheel_loads": _wheel_loads.duplicate(),
        "wheel_slip_angles_deg": _wheel_slip_angles.duplicate(),
        "total_normal_load_n": total_normal_load,
        "wheel_visuals_found": wheel_visuals_found,
        "automatic_transmission": config.automatic_transmission,
        "shifting": _shift_timer > 0.0,
        "gravity_mps2": PhysicsRuntimeConfig.gravity_mps2,
        "gravity_scale": gravity_scale,
    }


func _initialize_wheels() -> void:
    _wheel_runtime.clear()
    var half_track := config.track_width_m * 0.5
    var half_wheelbase := config.wheelbase_m * 0.5
    var front_mass_fraction := clampf(config.front_mass_fraction, 0.35, 0.65)
    var spring_stiffness := maxf(config.suspension_spring_stiffness_n_m, 1.0)

    for index in range(4):
        var is_front := index < 2
        var axle_mass_fraction := front_mass_fraction if is_front else 1.0 - front_mass_fraction
        var static_compression := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * axle_mass_fraction / (2.0 * spring_stiffness)
        var mount_y := config.wheel_radius + SUSPENSION_REST_LENGTH_M - config.ground_clearance_m - config.collision_size.y * 0.5 - static_compression
        var side := -1.0 if index % 2 == 0 else 1.0
        var axle_z := -half_wheelbase if is_front else half_wheelbase
        _wheel_runtime.append({
            "name": WHEEL_NAMES[index],
            "anchor_local": Vector3(side * half_track, mount_y, axle_z),
            "front": is_front,
            "angular_speed": 0.0,
            "suspension_length": SUSPENSION_REST_LENGTH_M,
        })


func _resolve_direction_request() -> void:
    if absf(speed_mps) > MIN_DIRECTION_SPEED_MPS:
        return
    if float(_controls["reverse"]) > 0.05:
        current_gear = -1
    elif float(_controls["throttle"]) > 0.05 and current_gear == -1:
        current_gear = 1
    if current_gear == 0 and float(_controls["throttle"]) > 0.05:
        current_gear = 1
    is_reversing = current_gear == -1


func _update_transmission(delta: float) -> void:
    _shift_timer = maxf(0.0, _shift_timer - delta)
    if not config.automatic_transmission or _shift_timer > 0.0 or current_gear <= 0:
        return
    var gear_count := config.gear_ratios.size()
    if gear_count <= 0:
        return
    var road_rpm := absf(speed_mps) / maxf(config.wheel_radius, 0.05) * absf(_current_gear_ratio()) * config.final_drive_ratio * 60.0 / TAU
    if engine_rpm >= config.shift_up_rpm and road_rpm >= config.shift_up_rpm * 0.60 and current_gear < gear_count:
        _request_gear_change(1)
    elif engine_rpm <= config.shift_down_rpm and road_rpm <= config.shift_down_rpm * 0.50 and current_gear > 1:
        _request_gear_change(-1)


func _request_gear_change(direction: int) -> void:
    if _shift_timer > 0.0:
        return
    var gear_count := config.gear_ratios.size()
    if gear_count <= 0:
        return
    var next_gear := clampi(current_gear + direction, 1, gear_count)
    if next_gear == current_gear:
        return
    current_gear = next_gear
    _shift_timer = maxf(config.shift_time_s, 0.0)


func _update_engine_rpm(average_wheel_omega: float, delta: float, throttle: float) -> void:
    var target_rpm := config.idle_rpm
    if current_gear == 0:
        target_rpm = lerpf(config.idle_rpm, config.redline_rpm * 0.55, throttle)
    elif current_gear == -1:
        target_rpm = average_wheel_omega * config.reverse_gear_ratio * config.final_drive_ratio * 60.0 / TAU
    elif current_gear > 0 and current_gear <= config.gear_ratios.size():
        target_rpm = average_wheel_omega * config.gear_ratios[current_gear - 1] * config.final_drive_ratio * 60.0 / TAU
    target_rpm = clampf(target_rpm, config.idle_rpm, config.redline_rpm)
    if target_rpm >= config.redline_rpm - 1.0:
        target_rpm = config.redline_rpm
    var response := 1.0 - exp(-maxf(config.engine_rpm_response, 0.1) * delta)
    engine_rpm = lerpf(engine_rpm, target_rpm, response)
    engine_rpm = clampf(engine_rpm, config.idle_rpm, config.redline_rpm)


func _current_gear_ratio() -> float:
    if current_gear == -1:
        return -config.reverse_gear_ratio
    if current_gear <= 0 or current_gear > config.gear_ratios.size():
        return 0.0
    return config.gear_ratios[current_gear - 1]


func _wheel_drive_torque(total_torque: float, wheel_index: int) -> float:
    if total_torque == 0.0:
        return 0.0
    var front := wheel_index < 2
    match config.drive_layout:
        &"fwd":
            return total_torque * 0.5 if front else 0.0
        &"awd":
            var front_share := clampf(config.awd_front_share, 0.0, 1.0)
            return total_torque * front_share * 0.5 if front else total_torque * (1.0 - front_share) * 0.5
        _:
            return total_torque * 0.5 if not front else 0.0


func _is_driven_wheel(wheel_index: int) -> bool:
    var front := wheel_index < 2
    match config.drive_layout:
        &"fwd":
            return front
        &"awd":
            return true
        _:
            return not front


func _driven_wheel_count() -> int:
    match config.drive_layout:
        &"fwd", &"rwd":
            return 2
        &"awd":
            return 4
        _:
            return 2


func _wheel_brake_torque(service_brake: float, handbrake: float, wheel_index: int) -> float:
    var front := wheel_index < 2
    var front_share := clampf(config.front_brake_bias, 0.0, 1.0)
    var service_torque := config.max_brake_torque_nm * service_brake * (front_share * 0.5 if front else (1.0 - front_share) * 0.5)
    var handbrake_torque := config.handbrake_torque_nm * handbrake * 0.5 if not front else 0.0
    return service_torque + handbrake_torque


func _get_surface_grip(collider: Variant) -> float:
    if collider is PhysicsBody3D:
        var material: PhysicsMaterial = (collider as PhysicsBody3D).physics_material_override
        if material != null:
            return maxf(material.friction, 0.0)
    return 1.0


func _gear_display() -> String:
    if current_gear == -1:
        return "R"
    if current_gear == 0:
        return "N"
    return str(current_gear)


func _create_chassis_collision() -> void:
    if get_node_or_null("ChassisCollision") != null:
        return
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
    for wheel_index in range(config.wheel_names.size()):
        var wheel_name := config.wheel_names[wheel_index]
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
            "wheel_index": wheel_index,
            "base_body_position": to_local(steer_pivot.global_position),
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


func get_spawn_height() -> float:
    var static_compression := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 / (4.0 * maxf(config.suspension_spring_stiffness_n_m, 1.0))
    return config.ground_clearance_m + config.collision_size.y * 0.5 + static_compression


func get_telemetry() -> Dictionary:
    return telemetry.duplicate(true)


func _apply_config_to_body() -> void:
    if config == null:
        return
    mass = config.mass_kg
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    var longitudinal_offset := (0.5 - clampf(config.front_mass_fraction, 0.35, 0.65)) * config.wheelbase_m
    center_of_mass = Vector3(0.0, CENTER_OF_MASS_HEIGHT_M, longitudinal_offset)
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
        "front_mass_fraction": config.front_mass_fraction,
        "ground_clearance_m": config.ground_clearance_m,
        "engine_torque_multiplier": config.engine_torque_multiplier,
        "tire_grip": config.tire_grip,
        "max_speed_kmh": config.max_speed_kmh,
        "suspension_spring_stiffness_n_m": config.suspension_spring_stiffness_n_m,
        "suspension_damping_n_s_m": config.suspension_damping_n_s_m,
        "max_steer_angle_deg": rad_to_deg(config.max_steer_angle_rad),
        "max_brake_torque_nm": config.max_brake_torque_nm,
        "handbrake_torque_nm": config.handbrake_torque_nm,
        "drag_coefficient": config.drag_coefficient,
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
            "front_mass_fraction":
                config.front_mass_fraction = clampf(value, 0.35, 0.65)
            "ground_clearance_m":
                config.ground_clearance_m = clampf(value, 0.10, 0.60)
            "tire_grip":
                config.tire_grip = clampf(value, 0.5, 2.0)
            "max_speed_kmh":
                config.max_speed_kmh = clampf(value, 100.0, 400.0)
            "suspension_spring_stiffness_n_m":
                config.suspension_spring_stiffness_n_m = clampf(value, 12000.0, 65000.0)
            "max_steer_angle_deg":
                config.max_steer_angle_rad = deg_to_rad(clampf(value, 10.0, 50.0))
            "max_brake_torque_nm":
                config.max_brake_torque_nm = clampf(value, 1000.0, 9000.0)
            "handbrake_torque_nm":
                config.handbrake_torque_nm = clampf(value, 1000.0, 12000.0)
            "drag_coefficient":
                config.drag_coefficient = clampf(value, 0.1, 0.9)
    _apply_config_to_body()
    _initialize_wheels()


func reset_runtime_tuning() -> void:
    if default_config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    _apply_config_to_body()
    _initialize_wheels()
