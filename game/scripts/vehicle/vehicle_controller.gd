class_name VehicleController
extends RigidBody3D

signal telemetry_updated(data: Dictionary)

@export var config: VehicleConfig
@export var model_scene: PackedScene
@export var input_enabled: bool = true

var engine_rpm: float = 900.0
var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched: bool = false
var speed_mps: float = 0.0
var body_slip_angle: float = 0.0
var yaw_rate: float = 0.0
var telemetry: Dictionary = {}

var _model_root: Node3D
var _wheel_states: Array[Dictionary] = []
var _wheel_queries: Array[PhysicsRayQueryParameters3D] = []
var _controls := {
    "throttle": 0.0,
    "brake": 0.0,
    "steering": 0.0,
    "handbrake": 0.0,
}
var _shift_timer: float = 0.0
var _rear_assist_ramp: float = 1.0
var _last_steer_angle: float = 0.0
var wheel_visuals_found: int = 0
var default_config: VehicleConfig
var runtime_front_grip_multiplier: float = 1.0
var runtime_rear_grip_multiplier: float = 1.0
var runtime_rear_grip_assist_strength: float = 1.0


func _ready() -> void:
    if config == null:
        push_error("VehicleController requires a VehicleConfig resource.")
        set_physics_process(false)
        return

    _apply_config_to_body()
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
    if _wheel_states.size() != 4:
        for wheel in _wheel_states:
            var pivot := wheel["steer_pivot"] as Node3D
            if is_instance_valid(pivot):
                pivot.queue_free()
        _wheel_states.clear()
        _wheel_queries.clear()
        _setup_fallback_wheels()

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

    var speed_factor := clampf(absf(speed_mps) / 75.0, 0.0, 1.0)
    var steer_limit := lerpf(config.max_steer_angle_rad, config.max_steer_angle_rad * config.high_speed_steer_factor, speed_factor)
    _last_steer_angle = -float(_controls["steering"]) * steer_limit

    for wheel in _wheel_states:
        var steer_pivot := wheel["steer_pivot"] as Node3D
        var spin_pivot := wheel["spin_pivot"] as Node3D
        if bool(wheel["is_front"]):
            steer_pivot.rotation.y = _last_steer_angle
        else:
            steer_pivot.rotation.y = 0.0
        steer_pivot.global_position = wheel["visual_center_world"]
        wheel["spin_angle"] = float(wheel["spin_angle"]) + float(wheel["omega"]) * delta
        var spin_axis := config.wheel_spin_axis.normalized()
        if spin_axis.length_squared() < 0.5:
            spin_axis = Vector3.RIGHT
        spin_pivot.basis = Basis(spin_axis, float(wheel["spin_angle"]))


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if config == null or _wheel_states.is_empty():
        return

    var dt: float = state.step
    var body_basis := state.transform.basis.orthonormalized()
    var up := body_basis.y.normalized()
    var forward := -body_basis.z.normalized()
    var right := body_basis.x.normalized()
    speed_mps = state.linear_velocity.dot(forward)
    var lateral_body_speed: float = state.linear_velocity.dot(right)
    var absolute_speed: float = state.linear_velocity.length()
    body_slip_angle = atan2(lateral_body_speed, maxf(absf(speed_mps), 1.0))
    yaw_rate = state.angular_velocity.dot(up)

    var steer_limit := lerpf(
        config.max_steer_angle_rad,
        config.max_steer_angle_rad * config.high_speed_steer_factor,
        clampf(absolute_speed / 75.0, 0.0, 1.0)
    )
    var steer_angle: float = -float(_controls["steering"]) * steer_limit
    var handbrake_input: float = float(_controls["handbrake"])
    var rear_assist_target := 0.5 if handbrake_input >= 0.5 else 1.0
    var rear_assist_rate := config.rear_assist_ramp_rate * (20.0 if handbrake_input >= 0.5 else 1.0)
    _rear_assist_ramp = move_toward(
        _rear_assist_ramp,
        rear_assist_target,
        dt * maxf(rear_assist_rate, 0.01)
    )

    var brake_command := float(_controls["brake"])
    var throttle_command := float(_controls["throttle"])
    if throttle_command > 0.1 or brake_command <= 0.1:
        _reverse_latched = false
    elif speed_mps < 1.2:
        _reverse_latched = true
    var reverse_active := _reverse_latched
    is_reversing = reverse_active
    var throttle_input: float = brake_command if reverse_active else throttle_command
    var brake_input: float = 0.0 if reverse_active else brake_command

    var space_state := get_world_3d().direct_space_state
    var driven_omega_sum: float = 0.0
    var driven_wheel_count: int = 0
    var driven_slip_sum: float = 0.0
    var driven_slip_count: int = 0

    # Suspension and contact pass.
    for index in range(_wheel_states.size()):
        var wheel: Dictionary = _wheel_states[index]
        var anchor_local: Vector3 = wheel["anchor_local"]
        var previous_compression: float = float(wheel["compression"])
        var previous_compression_velocity: float = float(wheel["suspension_compression_velocity"])
        var had_suspension_sample: bool = bool(wheel["suspension_velocity_initialized"])
        var mount_local: Vector3 = anchor_local + Vector3.UP * config.suspension_rest_length
        if config.vehicle_id == &"rx7_fd3s":
            # A small forward arc models the RX-7 control-arm path under compression.
            var compression_ratio := clampf(previous_compression / config.suspension_travel, 0.0, 1.0)
            if bool(wheel["is_front"]):
                mount_local.z -= 0.015 * sin(PI * compression_ratio)
            else:
                mount_local.z += 0.02 * compression_ratio
        var mount_world: Vector3 = state.transform * mount_local
        var ray_origin: Vector3 = mount_world
        var ray_end: Vector3 = mount_world - up * (config.suspension_rest_length + config.suspension_travel + config.wheel_radius)
        var query: PhysicsRayQueryParameters3D = _wheel_queries[index]
        query.from = ray_origin
        query.to = ray_end
        var hit: Dictionary = space_state.intersect_ray(query)
        wheel["contact"] = not hit.is_empty()
        wheel["normal_load"] = 0.0
        wheel["anti_roll_force"] = 0.0
        wheel["compression"] = 0.0
        wheel["suspension_compression_velocity"] = 0.0
        wheel["suspension_force"] = 0.0
        wheel["long_slip"] = 0.0
        wheel["slip_angle"] = 0.0
        wheel["contact_point"] = Vector3.ZERO
        wheel["contact_normal"] = up
        wheel["collider"] = null
        var measured_long_slip: float = 0.0

        if hit.is_empty():
            wheel["suspension_velocity_initialized"] = false
            wheel["visual_center_world"] = mount_world - up * (config.suspension_rest_length + config.suspension_travel)
            if bool(wheel["is_driven"]):
                driven_omega_sum += float(wheel["omega"])
                driven_wheel_count += 1
            _wheel_states[index] = wheel
            continue

        var contact_point: Vector3 = hit["position"]
        var contact_normal: Vector3 = hit["normal"].normalized()
        var ray_distance: float = ray_origin.distance_to(contact_point)
        var suspension_length: float = ray_distance - config.wheel_radius
        var compression: float = clampf(config.suspension_rest_length - suspension_length, 0.0, config.suspension_travel)

        # Positive velocity means the suspension is compressing; negative means rebound.
        var compression_velocity: float = 0.0
        if had_suspension_sample and dt > 0.0:
            var raw_compression_velocity := (compression - previous_compression) / dt
            if absf(raw_compression_velocity) < 0.015:
                raw_compression_velocity = 0.0
            var filter_alpha := clampf(dt / (0.02 + dt), 0.0, 1.0)
            compression_velocity = lerpf(previous_compression_velocity, raw_compression_velocity, filter_alpha)
        wheel["suspension_velocity_initialized"] = true
        wheel["suspension_compression_velocity"] = compression_velocity

        var is_front_wheel: bool = bool(wheel["is_front"])
        var spring_stiffness: float = config.front_spring_stiffness_n_m if is_front_wheel else config.rear_spring_stiffness_n_m
        var damper_compression: float = config.front_damper_compression_n_s_m if is_front_wheel else config.rear_damper_compression_n_s_m
        var damper_rebound: float = config.front_damper_rebound_n_s_m if is_front_wheel else config.rear_damper_rebound_n_s_m
        var damper: float = damper_compression if compression_velocity >= 0.0 else damper_rebound

        var bump_start: float = config.suspension_travel * config.bump_stop_start_ratio
        var bump_progress: float = 0.0
        if config.suspension_travel > 0.0 and compression > bump_start:
            bump_progress = clampf((compression - bump_start) / maxf(config.suspension_travel - bump_start, 0.001), 0.0, 1.0)
        var bump_stop_force: float = spring_stiffness * config.suspension_travel * config.bump_stop_stiffness_multiplier * bump_progress * bump_progress

        # Positive compression velocity adds damping support; rebound velocity subtracts it.
        var spring_force: float = spring_stiffness * compression + bump_stop_force + damper * compression_velocity
        var max_suspension_force: float = config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * 2.5 / maxf(float(_wheel_states.size()), 1.0)
        spring_force = clampf(spring_force, 0.0, max_suspension_force)
        var alignment: float = clampf(contact_normal.dot(up), 0.3, 1.0)
        var normal_load: float = spring_force * config.suspension_alignment_factor * alignment
        var mount_offset: Vector3 = mount_world - state.transform.origin

        if spring_force > 0.0:
            state.apply_force(up * spring_force, mount_offset)

        var wheel_forward: Vector3 = forward
        if is_front_wheel:
            wheel_forward = forward.rotated(up, steer_angle)
        wheel_forward = wheel_forward.slide(contact_normal).normalized()
        var wheel_right: Vector3 = wheel_forward.cross(contact_normal).normalized()
        var contact_offset: Vector3 = contact_point - state.transform.origin
        var contact_velocity: Vector3 = state.linear_velocity + state.angular_velocity.cross(contact_offset)
        var longitudinal_speed: float = contact_velocity.dot(wheel_forward)
        var lateral_speed: float = contact_velocity.dot(wheel_right)

        wheel["contact_point"] = contact_point
        wheel["contact_normal"] = contact_normal
        # Clamp the visual wheel to both compression and droop limits.
        var visual_suspension_length := clampf(
            suspension_length,
            maxf(0.0, config.suspension_rest_length - config.suspension_travel),
            config.suspension_rest_length + config.suspension_travel
        )
        # Keep the visual wheel center on the suspension axis. The contact normal
        # defines the tyre force plane, not a lateral offset for the wheel assembly.
        wheel["visual_center_world"] = mount_world - up * visual_suspension_length
        wheel["collider"] = hit.get("collider", null)
        wheel["normal_load"] = normal_load
        wheel["compression"] = compression
        wheel["suspension_force"] = spring_force
        wheel["wheel_forward"] = wheel_forward
        wheel["wheel_right"] = wheel_right
        wheel["longitudinal_speed"] = longitudinal_speed
        wheel["lateral_speed"] = lateral_speed
        measured_long_slip = (float(wheel["omega"]) * config.wheel_radius - longitudinal_speed) / maxf(absf(longitudinal_speed), 2.0)
        wheel["long_slip"] = measured_long_slip
        wheel["contact_offset"] = contact_offset

        if bool(wheel["is_driven"]):
            driven_omega_sum += float(wheel["omega"])
            driven_wheel_count += 1
            driven_slip_sum += absf(measured_long_slip)
            driven_slip_count += 1
        _wheel_states[index] = wheel

    var average_driven_omega: float = driven_omega_sum / maxf(float(driven_wheel_count), 1.0)
    var average_driven_slip: float = driven_slip_sum / maxf(float(driven_slip_count), 1.0)
    var total_drive_torque: float = _update_powertrain(dt, average_driven_omega, speed_mps, throttle_input, reverse_active)
    var traction_control_scale := _get_traction_control_scale(average_driven_slip, handbrake_input)
    total_drive_torque *= traction_control_scale

    # Tyre forces, braking and wheel angular speed.
    _apply_anti_roll_forces(state, up)

    var wheel_loads: Array[float] = []
    var wheel_suspension_velocities: Array[float] = []
    var wheel_suspension_forces: Array[float] = []
    var wheel_anti_roll_forces: Array[float] = []
    var wheel_slips: Array[float] = []
    var wheel_long_slips: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lateral_forces: Array[float] = []
    var wheel_forward_alignments: Array[float] = []
    var contact_count: int = 0
    for index in range(_wheel_states.size()):
        var wheel: Dictionary = _wheel_states[index]
        var omega: float = float(wheel["omega"])
        var normal_load: float = float(wheel["normal_load"])
        var is_front: bool = bool(wheel["is_front"])
        var is_driven: bool = bool(wheel["is_driven"])
        var longitudinal_force: float = 0.0
        var lateral_force: float = 0.0
        var long_slip: float = 0.0
        var slip_angle: float = 0.0
        var wheel_forward_alignment: float = 1.0
        wheel["surface_friction"] = 1.0

        if bool(wheel["contact"]) and normal_load > 1.0:
            contact_count += 1
            var wheel_forward: Vector3 = wheel["wheel_forward"]
            var wheel_right: Vector3 = wheel["wheel_right"]
            wheel_forward_alignment = wheel_forward.dot(forward)
            var longitudinal_speed: float = float(wheel["longitudinal_speed"])
            var lateral_speed: float = float(wheel["lateral_speed"])
            long_slip = (omega * config.wheel_radius - longitudinal_speed) / maxf(absf(longitudinal_speed), 2.0)
            slip_angle = atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))

            var surface_friction: float = 1.0
            var hit_collider: Variant = null
            # The wheel contact collider is cached by the ray result on the wheel state.
            hit_collider = wheel.get("collider", null)
            if hit_collider is Node and (hit_collider as Node).has_meta("surface_friction"):
                surface_friction = float((hit_collider as Node).get_meta("surface_friction"))
            wheel["surface_friction"] = surface_friction

            var rear_grip_scale: float = 1.0
            if not is_front:
                var assist: float = minf(
                    0.35,
                    (config.rear_assist_p280 + config.rear_assist_p284)
                    * (absf(speed_mps) / 30.0)
                    * absf(body_slip_angle)
                )
                var assist_allowed := not (handbrake_input >= 0.5 and absf(body_slip_angle) < deg_to_rad(20.0))
                if assist_allowed:
                    rear_grip_scale += minf(0.25, (absf(body_slip_angle) + assist) * _rear_assist_ramp) * runtime_rear_grip_assist_strength
                rear_grip_scale *= lerpf(1.0, 0.48, handbrake_input)

            var axle_grip_multiplier := runtime_front_grip_multiplier if is_front else runtime_rear_grip_multiplier
            var global_grip_multiplier := PhysicsRuntimeConfig.surface_grip_multiplier
            var static_mu: float = config.tire_static_friction * surface_friction * rear_grip_scale * axle_grip_multiplier * global_grip_multiplier
            var sliding_mu: float = config.tire_sliding_friction * surface_friction * rear_grip_scale * axle_grip_multiplier * global_grip_multiplier
            var long_slide_mix: float = clampf(
                (absf(long_slip) - config.tire_peak_slip_ratio)
                / maxf(config.tire_slide_slip_ratio - config.tire_peak_slip_ratio, 0.001),
                0.0,
                1.0
            )
            var lat_slide_mix: float = clampf(
                (absf(slip_angle) - config.tire_peak_slip_angle_rad)
                / maxf(config.tire_slide_angle_rad - config.tire_peak_slip_angle_rad, 0.001),
                0.0,
                1.0
            )
            var long_mu: float = lerpf(static_mu, sliding_mu, long_slide_mix)
            var lateral_mu: float = lerpf(static_mu, sliding_mu, lat_slide_mix)
            var long_limit: float = maxf(long_mu * normal_load, 1.0)
            var lateral_limit: float = maxf(lateral_mu * normal_load, 1.0)

            longitudinal_force = _magic_tyre_force(
                long_slip,
                config.longitudinal_stiffness,
                1.45,
                0.97,
                static_mu * normal_load
            )
            lateral_force = -_magic_tyre_force(
                slip_angle,
                config.lateral_stiffness,
                1.30,
                0.97,
                static_mu * normal_load
            )
            longitudinal_force = clampf(longitudinal_force, -long_limit, long_limit)
            lateral_force = clampf(lateral_force, -lateral_limit, lateral_limit)

            var combined_grip: float = sqrt(
                pow(longitudinal_force / long_limit, 2.0)
                + pow(lateral_force / lateral_limit, 2.0)
            )
            if combined_grip > 1.0:
                longitudinal_force /= combined_grip
                lateral_force /= combined_grip

            var tire_force: Vector3 = wheel_forward * longitudinal_force + wheel_right * lateral_force
            state.apply_force(tire_force, wheel["contact_offset"])

        var axle_brake_share: float = config.front_brake_bias if is_front else (1.0 - config.front_brake_bias)
        var service_brake_torque: float = brake_input * config.max_brake_torque_nm * axle_brake_share * 0.5
        var parking_brake_torque: float = handbrake_input * config.handbrake_torque_nm if not is_front else 0.0
        var brake_direction: float = signf(omega)
        if absf(omega) < 0.2:
            brake_direction = signf(speed_mps)
        var brake_torque: float = brake_direction * (service_brake_torque + parking_brake_torque)
        var wheel_drive_torque: float = total_drive_torque * 0.5 if is_driven else 0.0
        var tyre_reaction_torque: float = longitudinal_force * config.wheel_radius
        var net_wheel_torque: float = wheel_drive_torque - brake_torque - tyre_reaction_torque
        var angular_acceleration: float = net_wheel_torque / maxf(config.wheel_inertia_kg_m2, 0.05)
        omega = clampf(omega + angular_acceleration * dt, -260.0, 260.0)

        wheel["omega"] = omega
        wheel["long_slip"] = long_slip
        wheel["slip_angle"] = slip_angle
        _wheel_states[index] = wheel
        wheel_loads.append(normal_load)
        wheel_suspension_velocities.append(float(wheel["suspension_compression_velocity"]))
        wheel_suspension_forces.append(float(wheel["suspension_force"]))
        wheel_anti_roll_forces.append(float(wheel.get("anti_roll_force", 0.0)))
        wheel_slips.append(absf(slip_angle))
        wheel_long_slips.append(absf(long_slip))
        wheel_long_forces.append(longitudinal_force)
        wheel_lateral_forces.append(lateral_force)
        wheel_forward_alignments.append(wheel_forward_alignment)

    _apply_aerodynamics(state, forward, up, speed_mps)
    _apply_yaw_assist(state, up, absolute_speed, body_slip_angle, yaw_rate)

    var wheel_contact_details: Array[Dictionary] = []
    for wheel in _wheel_states:
        var collider := wheel.get("collider") as Node
        wheel_contact_details.append({
            "name": String(wheel["name"]),
            "is_front": bool(wheel["is_front"]),
            "anchor_local": wheel["anchor_local"],
            "surface_friction": float(wheel.get("surface_friction", 1.0)),
            "contact": bool(wheel["contact"]),
            "compression_m": float(wheel["compression"]),
            "suspension_compression_velocity_mps": float(wheel["suspension_compression_velocity"]),
            "suspension_force_n": float(wheel["suspension_force"]),
            "normal_load_n": float(wheel["normal_load"]),
            "anti_roll_force_n": float(wheel.get("anti_roll_force", 0.0)),
            "omega_rad_s": float(wheel["omega"]),
            "contact_point": wheel["contact_point"],
            "contact_normal": wheel["contact_normal"],
            "collider_name": collider.name if collider != null else "",
        })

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
        "wheel_contacts": contact_count,
        "wheel_contact_details": wheel_contact_details,
        "is_reversing": is_reversing,
        "reverse_latched": _reverse_latched,
        "wheel_visuals_found": wheel_visuals_found,
        "wheel_loads": wheel_loads,
        "wheel_suspension_compression_velocities_mps": wheel_suspension_velocities,
        "wheel_suspension_forces_n": wheel_suspension_forces,
        "wheel_anti_roll_forces_n": wheel_anti_roll_forces,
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
        "traction_control_scale": traction_control_scale,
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

        var anchor_local: Vector3 = to_local(steer_pivot.global_position)
        var is_front: bool = config.front_wheel_names.has(wheel_name)
        var is_driven: bool = config.driven_wheel_names.has(wheel_name)
        _append_wheel_state(wheel_name, anchor_local, is_front, is_driven, steer_pivot, spin_pivot)


func _attach_rx7_wheel_components() -> void:
    if config.vehicle_id != &"rx7_fd3s" or _model_root == null:
        return

    # Wheel rims and brake rotors rotate with the hub. Brake calipers are
    # attached separately to the steering pivot and must not spin.
    # Entity87-Entity90 are body/arch pieces and remain on VehicleModel.
    var wheel_parts := {
        "t01": ["Entity94", "Entity93", "Entity92", "Entity95"],
        "t02": ["Entity100", "Entity99", "Entity98", "Entity101"],
        "t03": ["Entity106", "Entity105", "Entity104", "Entity107"],
        "t04": ["Entity112", "Entity111", "Entity110", "Entity113"],
    }

    for wheel_name in wheel_parts:
        var wheel_root := _model_root.find_child(wheel_name, true, false) as Node3D
        if wheel_root == null:
            push_warning("RX-7 wheel assembly is missing its pivot: " + wheel_name)
            continue
        for part_name in wheel_parts[wheel_name]:
            var part := _model_root.find_child(part_name, true, false) as Node3D
            if part == null:
                push_warning("RX-7 wheel assembly is missing mesh: " + part_name)
                continue
            if part == wheel_root or wheel_root.is_ancestor_of(part):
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
    var caliper_name: String = String(caliper_names.get(wheel_name, ""))
    if caliper_name.is_empty():
        return

    var caliper := _model_root.find_child(caliper_name, true, false) as Node3D
    if caliper == null:
        push_warning("RX-7 brake caliper is missing: " + caliper_name)
        return
    if caliper.get_parent() != steer_pivot:
        caliper.reparent(steer_pivot, true)


func _setup_fallback_wheels() -> void:
    var half_track: float = config.track_width_m * 0.5
    var half_wheelbase: float = config.wheelbase_m * 0.5
    var fallback := [
        {"name": "FL", "anchor": Vector3(-half_track, -0.29, -half_wheelbase), "front": true, "driven": false},
        {"name": "FR", "anchor": Vector3(half_track, -0.29, -half_wheelbase), "front": true, "driven": false},
        {"name": "RL", "anchor": Vector3(-half_track, -0.29, half_wheelbase), "front": false, "driven": true},
        {"name": "RR", "anchor": Vector3(half_track, -0.29, half_wheelbase), "front": false, "driven": true},
    ]
    for item in fallback:
        var steer_pivot := Node3D.new()
        steer_pivot.name = String(item["name"]) + "_SteerPivot"
        add_child(steer_pivot)
        var spin_pivot := Node3D.new()
        spin_pivot.name = String(item["name"]) + "_SpinPivot"
        steer_pivot.add_child(spin_pivot)
        _append_wheel_state(
            String(item["name"]),
            item["anchor"],
            bool(item["front"]),
            bool(item["driven"]),
            steer_pivot,
            spin_pivot
        )


func _append_wheel_state(
    wheel_name: String,
    anchor_local: Vector3,
    is_front: bool,
    is_driven: bool,
    steer_pivot: Node3D,
    spin_pivot: Node3D
) -> void:
    _wheel_states.append({
        "name": wheel_name,
        "anchor_local": anchor_local,
        "is_front": is_front,
        "is_driven": is_driven,
        "steer_pivot": steer_pivot,
        "spin_pivot": spin_pivot,
        "omega": 0.0,
        "spin_angle": 0.0,
        "contact": false,
        "normal_load": 0.0,
        "compression": 0.0,
        "suspension_compression_velocity": 0.0,
        "suspension_velocity_initialized": false,
        "suspension_force": 0.0,
        "anti_roll_force": 0.0,
        "long_slip": 0.0,
        "slip_angle": 0.0,
        "contact_point": Vector3.ZERO,
        "contact_normal": Vector3.UP,
        "visual_center_world": to_global(anchor_local - Vector3.UP * config.suspension_travel),
        "contact_offset": Vector3.ZERO,
        "wheel_forward": Vector3.FORWARD,
        "wheel_right": Vector3.RIGHT,
        "longitudinal_speed": 0.0,
        "lateral_speed": 0.0,
    })
    var query := PhysicsRayQueryParameters3D.create(
        Vector3.ZERO,
        Vector3.DOWN,
        config.wheel_query_collision_mask,
        [get_rid()]
    )
    query.hit_back_faces = true
    _wheel_queries.append(query)


func _update_powertrain(
    dt: float,
    average_driven_omega: float,
    forward_speed: float,
    throttle_input: float,
    reverse_active: bool
) -> float:
    var ratio: float = config.reverse_gear_ratio if reverse_active else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    var wheel_rpm: float = absf(average_driven_omega) * 60.0 / TAU
    var target_rpm: float = maxf(config.idle_rpm, wheel_rpm * absf(ratio) * config.final_drive_ratio)
    if absf(forward_speed) < 1.0 and throttle_input > 0.05:
        target_rpm = maxf(target_rpm, config.idle_rpm + throttle_input * 2600.0)
    if throttle_input < 0.05 and absf(forward_speed) < 1.0:
        target_rpm = config.idle_rpm
    engine_rpm = move_toward(
        engine_rpm,
        clampf(target_rpm, config.idle_rpm, config.redline_rpm),
        dt * config.engine_rpm_response * 1000.0
    )

    if not reverse_active:
        if _shift_timer > 0.0:
            _shift_timer = maxf(0.0, _shift_timer - dt)
        elif engine_rpm >= config.shift_up_rpm and current_gear < config.gear_ratios.size():
            current_gear += 1
            _shift_timer = config.shift_time_s
        elif engine_rpm <= config.shift_down_rpm and current_gear > 1:
            current_gear -= 1
            _shift_timer = config.shift_time_s

    var engine_torque: float = config.torque_at_rpm(engine_rpm) * throttle_input * config.engine_torque_multiplier
    if throttle_input < 0.05 and absf(average_driven_omega) > 1.0:
        engine_torque -= signf(average_driven_omega) * config.engine_braking_nm
    var shift_factor: float = 0.15 if _shift_timer > 0.0 else 1.0
    ratio = -config.reverse_gear_ratio if reverse_active else config.gear_ratios[clampi(current_gear - 1, 0, config.gear_ratios.size() - 1)]
    return engine_torque * ratio * config.final_drive_ratio * config.drivetrain_efficiency * shift_factor


func _get_traction_control_scale(slip_ratio: float, handbrake_input: float) -> float:
    if handbrake_input >= 0.5:
        return 1.0
    var target_slip := config.tire_peak_slip_ratio * 1.8
    if slip_ratio <= target_slip:
        return 1.0
    var requested_scale := clampf(target_slip / maxf(slip_ratio, 0.001), 0.15, 1.0)
    return lerpf(1.0, requested_scale, clampf(config.traction_control_strength, 0.0, 1.0))


func _magic_tyre_force(slip: float, stiffness: float, shape: float, curvature: float, peak_force: float) -> float:
    var bx: float = stiffness * slip
    var inner: float = bx - curvature * (bx - atan(bx))
    return peak_force * sin(shape * atan(inner))


func _apply_anti_roll_forces(state: PhysicsDirectBodyState3D, up: Vector3) -> void:
    if _wheel_states.size() < 4:
        return

    # Resolve each axle by its actual lateral position, not by array order.
    for front_axle in [true, false]:
        var left_index := -1
        var right_index := -1
        for index in range(_wheel_states.size()):
            var wheel: Dictionary = _wheel_states[index]
            if bool(wheel["is_front"]) != front_axle:
                continue
            var lateral_position: float = float(wheel["anchor_local"].x)
            if lateral_position < 0.0:
                left_index = index
            elif lateral_position > 0.0:
                right_index = index

        if left_index < 0 or right_index < 0:
            continue

        var left: Dictionary = _wheel_states[left_index]
        var right_wheel: Dictionary = _wheel_states[right_index]
        if not bool(left["contact"]) or not bool(right_wheel["contact"]):
            continue

        var stiffness: float = config.front_anti_roll_stiffness_n_m if front_axle else config.rear_anti_roll_stiffness_n_m
        if stiffness <= 0.0:
            continue

        # The more-compressed side receives an upward chassis force; the opposite side receives a downward force.
        var compression_difference: float = float(right_wheel["compression"]) - float(left["compression"])
        var raw_anti_roll_force: float = compression_difference * stiffness
        var force_limit: float = minf(float(left["normal_load"]), float(right_wheel["normal_load"])) * 0.75
        var anti_roll_force: float = clampf(raw_anti_roll_force, -force_limit, force_limit)

        right_wheel["normal_load"] = maxf(0.0, float(right_wheel["normal_load"]) + anti_roll_force)
        left["normal_load"] = maxf(0.0, float(left["normal_load"]) - anti_roll_force)
        right_wheel["anti_roll_force"] = anti_roll_force
        left["anti_roll_force"] = -anti_roll_force
        _wheel_states[right_index] = right_wheel
        _wheel_states[left_index] = left

        var right_offset: Vector3 = (state.transform * right_wheel["anchor_local"]) - state.transform.origin
        var left_offset: Vector3 = (state.transform * left["anchor_local"]) - state.transform.origin
        state.apply_force(up * anti_roll_force, right_offset)
        state.apply_force(-up * anti_roll_force, left_offset)


func _apply_aerodynamics(
    state: PhysicsDirectBodyState3D,
    forward: Vector3,
    up: Vector3,
    forward_speed: float
) -> void:
    var speed_squared: float = forward_speed * absf(forward_speed)
    var drag_magnitude: float = 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.drag_coefficient * config.frontal_area_m2 * speed_squared
    state.apply_central_force(-forward * drag_magnitude)
    var downforce_magnitude: float = 0.5 * 1.225 * PhysicsRuntimeConfig.air_density_multiplier * config.downforce_coefficient * config.frontal_area_m2 * forward_speed * forward_speed
    state.apply_central_force(-up * downforce_magnitude)


func _apply_yaw_assist(
    state: PhysicsDirectBodyState3D,
    up: Vector3,
    absolute_speed: float,
    slip_angle: float,
    current_yaw_rate: float
) -> void:
    if absolute_speed < 8.0 or absf(slip_angle) < config.yaw_assist_drift_threshold_rad:
        return
    if slip_angle * current_yaw_rate <= 0.0:
        return
    var angle_degrees: float = rad_to_deg(absf(slip_angle))
    var curve: float
    if angle_degrees < 45.0:
        curve = lerpf(0.0, 0.7, angle_degrees / 45.0)
    elif angle_degrees < 75.0:
        curve = lerpf(0.7, 0.9, (angle_degrees - 45.0) / 30.0)
    elif angle_degrees < 89.0:
        curve = lerpf(0.9, 1.0, (angle_degrees - 75.0) / 14.0)
    else:
        curve = 0.0
    if curve <= 0.0:
        return
    var assist_torque: float = config.yaw_assist_strength * config.mass_kg * 0.12 * curve * current_yaw_rate
    state.apply_torque(-up * assist_torque)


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
        "front_spring_stiffness_n_m": config.front_spring_stiffness_n_m,
        "rear_spring_stiffness_n_m": config.rear_spring_stiffness_n_m,
        "front_damper_compression_n_s_m": config.front_damper_compression_n_s_m,
        "rear_damper_compression_n_s_m": config.rear_damper_compression_n_s_m,
        "front_damper_rebound_n_s_m": config.front_damper_rebound_n_s_m,
        "rear_damper_rebound_n_s_m": config.rear_damper_rebound_n_s_m,
        "front_anti_roll_stiffness_n_m": config.front_anti_roll_stiffness_n_m,
        "rear_anti_roll_stiffness_n_m": config.rear_anti_roll_stiffness_n_m,
        "bump_stop_start_ratio": config.bump_stop_start_ratio,
        "bump_stop_stiffness_multiplier": config.bump_stop_stiffness_multiplier,
        "front_grip_multiplier": runtime_front_grip_multiplier,
        "rear_grip_multiplier": runtime_rear_grip_multiplier,
        "max_steer_angle_deg": rad_to_deg(config.max_steer_angle_rad),
        "max_brake_torque_nm": config.max_brake_torque_nm,
        "handbrake_torque_nm": config.handbrake_torque_nm,
        "drag_coefficient": config.drag_coefficient,
        "downforce_coefficient": config.downforce_coefficient,
        "traction_control_strength": config.traction_control_strength,
        "rear_grip_assist_strength": runtime_rear_grip_assist_strength,
        "yaw_assist_strength": config.yaw_assist_strength,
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
            "front_spring_stiffness_n_m":
                config.front_spring_stiffness_n_m = clampf(value, 8000.0, 50000.0)
            "rear_spring_stiffness_n_m":
                config.rear_spring_stiffness_n_m = clampf(value, 8000.0, 50000.0)
            "front_damper_compression_n_s_m":
                config.front_damper_compression_n_s_m = clampf(value, 500.0, 10000.0)
            "rear_damper_compression_n_s_m":
                config.rear_damper_compression_n_s_m = clampf(value, 500.0, 10000.0)
            "front_damper_rebound_n_s_m":
                config.front_damper_rebound_n_s_m = clampf(value, 500.0, 10000.0)
            "rear_damper_rebound_n_s_m":
                config.rear_damper_rebound_n_s_m = clampf(value, 500.0, 10000.0)
            "front_anti_roll_stiffness_n_m":
                config.front_anti_roll_stiffness_n_m = clampf(value, 0.0, 14000.0)
            "rear_anti_roll_stiffness_n_m":
                config.rear_anti_roll_stiffness_n_m = clampf(value, 0.0, 14000.0)
            "bump_stop_start_ratio":
                config.bump_stop_start_ratio = clampf(value, 0.60, 0.95)
            "bump_stop_stiffness_multiplier":
                config.bump_stop_stiffness_multiplier = clampf(value, 0.5, 5.0)
            # Backward compatibility for saved profiles from the previous tuner.
            "spring_stiffness_n_m":
                config.front_spring_stiffness_n_m = clampf(value, 8000.0, 50000.0)
                config.rear_spring_stiffness_n_m = config.front_spring_stiffness_n_m
            "damper_compression_n_s_m":
                config.front_damper_compression_n_s_m = clampf(value, 500.0, 10000.0)
                config.rear_damper_compression_n_s_m = config.front_damper_compression_n_s_m
            "damper_rebound_n_s_m":
                config.front_damper_rebound_n_s_m = clampf(value, 500.0, 10000.0)
                config.rear_damper_rebound_n_s_m = config.front_damper_rebound_n_s_m
            "anti_roll_stiffness_n_m":
                config.front_anti_roll_stiffness_n_m = clampf(value, 0.0, 14000.0)
                config.rear_anti_roll_stiffness_n_m = config.front_anti_roll_stiffness_n_m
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
            "traction_control_strength":
                config.traction_control_strength = clampf(value, 0.0, 1.0)
            "rear_grip_assist_strength":
                runtime_rear_grip_assist_strength = clampf(value, 0.0, 2.0)
            "yaw_assist_strength":
                config.yaw_assist_strength = clampf(value, 0.0, 5.0)
    _apply_config_to_body()


func reset_runtime_tuning() -> void:
    if default_config == null:
        return
    config = default_config.duplicate(true) as VehicleConfig
    runtime_front_grip_multiplier = 1.0
    runtime_rear_grip_multiplier = 1.0
    runtime_rear_grip_assist_strength = 1.0
    _apply_config_to_body()

