class_name VehicleController
extends RigidBody3D

signal telemetry_updated(data: Dictionary)

const ArcadeTireModel = preload("res://game/scripts/vehicle/arcade_tire_model.gd")
const SUSPENSION_QUERY_MARGIN_M: float = 0.15
@export var config: VehicleConfig
@export var model_scene: PackedScene
@export var input_enabled: bool = true

var engine_rpm: float = 900.0
var current_gear: int = 1
var is_reversing: bool = false
var _reverse_latched: bool = false
var _drift_state: float = 0.0
var speed_mps: float = 0.0
var body_slip_angle: float = 0.0
var yaw_rate: float = 0.0
var telemetry: Dictionary = {}

var _model_root: Node3D
var _wheel_states: Array[Dictionary] = []
var _wheel_queries: Array[PhysicsRayQueryParameters3D] = []
var _ride_height_initialized: bool = false
var _controls := {
    "throttle": 0.0,
    "brake": 0.0,
    "steering": 0.0,
    "handbrake": 0.0,
}
var _shift_timer: float = 0.0
var _last_steer_angle: float = 0.0
var wheel_visuals_found: int = 0
var default_config: VehicleConfig
var runtime_front_grip_multiplier: float = 1.0
var runtime_rear_grip_multiplier: float = 1.0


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
    var target_steer_angle := -float(_controls["steering"]) * steer_limit
    _last_steer_angle = move_toward(
        _last_steer_angle,
        target_steer_angle,
        deg_to_rad(120.0) * delta
    )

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
    if config == null or _wheel_states.size() != 4:
        return

    var dt := state.step
    var body_basis := state.transform.basis.orthonormalized()
    var up := body_basis.y.normalized()
    var forward := -body_basis.z.normalized()
    var right := body_basis.x.normalized()
    speed_mps = state.linear_velocity.dot(forward)
    body_slip_angle = atan2(state.linear_velocity.dot(right), maxf(absf(speed_mps), 1.0))
    yaw_rate = state.angular_velocity.dot(up)

    var steer_angle := _last_steer_angle
    var handbrake_input := float(_controls["handbrake"])
    var brake_command := float(_controls["brake"])
    var throttle_command := float(_controls["throttle"])
    var body_lateral_speed := state.linear_velocity.dot(right)
    if handbrake_input > 0.05:
        _drift_state = move_toward(_drift_state, 1.0, 14.0 * dt)
    elif (
        absf(body_slip_angle) < deg_to_rad(3.0)
        and absf(body_lateral_speed) < 1.0
        and absf(yaw_rate) < 0.25
    ):
        _drift_state = move_toward(_drift_state, 0.0, 1.5 * dt)

    if throttle_command > 0.1 or brake_command <= 0.1:
        _reverse_latched = false
    elif absf(speed_mps) < 1.2:
        _reverse_latched = true
    is_reversing = _reverse_latched
    var throttle_input := brake_command if is_reversing else throttle_command
    var brake_input := 0.0 if is_reversing else brake_command

    var space_state := get_world_3d().direct_space_state
    var driven_omega_sum := 0.0
    var driven_wheel_count := 0
    var wheel_contact_count := 0
    var total_road_height := 0.0

    # Four independent road samples. The chassis follows their average height;
    # no spring, damper, travel-stop or anti-roll forces are calculated.
    for index in range(4):
        var wheel: Dictionary = _wheel_states[index]
        if config.vehicle_id == &"rx7_fd3s":
            var rx7_anchor_local: Vector3 = wheel["anchor_local"]
            var rx7_mount_local := rx7_anchor_local + Vector3.UP * config.suspension_rest_length
            var rx7_mount_world: Vector3 = state.transform * rx7_mount_local
            var rx7_query: PhysicsRayQueryParameters3D = _wheel_queries[index]
            var rx7_ray_length := config.suspension_rest_length + config.suspension_rebound_travel_m + config.wheel_radius + SUSPENSION_QUERY_MARGIN_M
            rx7_query.from = rx7_mount_world
            rx7_query.to = rx7_mount_world - up * rx7_ray_length
            var rx7_hit := space_state.intersect_ray(rx7_query)

            wheel["contact"] = not rx7_hit.is_empty()
            wheel["normal_load"] = 0.0
            wheel["road_height_m"] = 0.0
            wheel["contact_point"] = Vector3.ZERO
            wheel["contact_normal"] = up
            wheel["collider"] = null
            wheel["long_slip"] = 0.0
            wheel["slip_angle"] = 0.0
            wheel["longitudinal_speed"] = 0.0
            wheel["lateral_speed"] = 0.0
            wheel["wheel_forward"] = forward
            wheel["wheel_right"] = right
            wheel["contact_offset"] = Vector3.ZERO
            wheel["suspension_force"] = 0.0
            wheel["compression"] = 0.0
            wheel["raw_compression"] = 0.0
            wheel["suspension_compression_velocity"] = 0.0

            if rx7_hit.is_empty():
                wheel["suspension_velocity_initialized"] = false
                wheel["visual_center_world"] = rx7_mount_world - up * (config.suspension_rest_length + config.suspension_rebound_travel_m)
            else:
                var rx7_contact_point: Vector3 = rx7_hit["position"]
                var rx7_contact_normal: Vector3 = (rx7_hit["normal"] as Vector3).normalized()
                var rx7_suspension_length := rx7_mount_world.distance_to(rx7_contact_point) - config.wheel_radius
                var rx7_raw_compression := config.suspension_rest_length - rx7_suspension_length
                var rx7_compression := clampf(rx7_raw_compression, -config.suspension_rebound_travel_m, config.suspension_compression_travel_m)
                var rx7_compression_velocity := 0.0
                if bool(wheel["suspension_velocity_initialized"]) and dt > 0.0:
                    var rx7_raw_velocity := (rx7_raw_compression - float(wheel["previous_raw_compression"])) / dt
                    rx7_compression_velocity = lerpf(float(wheel["suspension_compression_velocity"]), rx7_raw_velocity, clampf(dt / (0.025 + dt), 0.0, 1.0))

                var rx7_spring_force := config.suspension_spring_stiffness_n_m * maxf(rx7_raw_compression, 0.0)
                var rx7_suspension_force := maxf(0.0, rx7_spring_force + config.suspension_damping_n_s_m * rx7_compression_velocity)
                var rx7_alignment := clampf(rx7_contact_normal.dot(up), 0.25, 1.0)
                var rx7_normal_load := rx7_suspension_force * rx7_alignment
                if rx7_suspension_force > 0.1:
                    state.apply_force(up * rx7_suspension_force, rx7_mount_world - state.transform.origin)

                var rx7_wheel_forward := forward
                if bool(wheel["is_front"]):
                    rx7_wheel_forward = forward.rotated(up, steer_angle)
                rx7_wheel_forward = rx7_wheel_forward.slide(rx7_contact_normal).normalized()
                var rx7_wheel_right := rx7_wheel_forward.cross(rx7_contact_normal).normalized()
                var rx7_contact_offset := rx7_contact_point - state.transform.origin
                var rx7_contact_velocity := state.linear_velocity + state.angular_velocity.cross(rx7_contact_offset)
                var rx7_visual_min_length := maxf(0.0, config.suspension_rest_length - config.suspension_compression_travel_m)
                var rx7_visual_max_length := config.suspension_rest_length + config.suspension_rebound_travel_m

                wheel["contact_point"] = rx7_contact_point
                wheel["contact_normal"] = rx7_contact_normal
                wheel["road_height_m"] = rx7_contact_point.y
                wheel["collider"] = rx7_hit.get("collider", null)
                wheel["normal_load"] = rx7_normal_load
                wheel["compression"] = rx7_compression
                wheel["raw_compression"] = rx7_raw_compression
                wheel["previous_raw_compression"] = rx7_raw_compression
                wheel["suspension_compression_velocity"] = rx7_compression_velocity
                wheel["suspension_velocity_initialized"] = true
                wheel["suspension_force"] = rx7_suspension_force
                wheel["wheel_forward"] = rx7_wheel_forward
                wheel["wheel_right"] = rx7_wheel_right
                wheel["contact_offset"] = rx7_contact_offset
                wheel["longitudinal_speed"] = rx7_contact_velocity.dot(rx7_wheel_forward)
                wheel["lateral_speed"] = rx7_contact_velocity.dot(rx7_wheel_right)
                wheel["visual_center_world"] = rx7_mount_world - up * clampf(rx7_suspension_length, rx7_visual_min_length, rx7_visual_max_length)

            if bool(wheel["is_driven"]):
                driven_omega_sum += float(wheel["omega"])
                driven_wheel_count += 1
            _wheel_states[index] = wheel
            continue

        var anchor_local: Vector3 = wheel["anchor_local"]
        var anchor_world: Vector3 = state.transform * anchor_local
        var query: PhysicsRayQueryParameters3D = _wheel_queries[index]
        query.from = anchor_world + Vector3.UP * 0.55
        query.to = anchor_world - Vector3.UP * 2.0
        var hit := space_state.intersect_ray(query)

        wheel["contact"] = not hit.is_empty()
        wheel["normal_load"] = 0.0
        wheel["road_height_m"] = 0.0
        wheel["contact_point"] = Vector3.ZERO
        wheel["contact_normal"] = Vector3.UP
        wheel["collider"] = null
        wheel["long_slip"] = 0.0
        wheel["slip_angle"] = 0.0
        wheel["longitudinal_speed"] = 0.0
        wheel["lateral_speed"] = 0.0
        wheel["wheel_forward"] = forward
        wheel["wheel_right"] = right
        wheel["contact_offset"] = Vector3.ZERO
        wheel["visual_center_world"] = anchor_world

        if hit.is_empty():
            if bool(wheel["is_driven"]):
                driven_omega_sum += float(wheel["omega"])
                driven_wheel_count += 1
            _wheel_states[index] = wheel
            continue

        var contact_point: Vector3 = hit["position"]
        var contact_normal: Vector3 = (hit["normal"] as Vector3).normalized()
        var wheel_forward := forward
        if bool(wheel["is_front"]):
            wheel_forward = forward.rotated(Vector3.UP, steer_angle)
        wheel_forward = wheel_forward.slide(contact_normal).normalized()
        var wheel_right := wheel_forward.cross(contact_normal).normalized()

        wheel["contact_point"] = contact_point
        wheel["contact_normal"] = contact_normal
        wheel["road_height_m"] = contact_point.y
        wheel["collider"] = hit.get("collider", null)
        wheel["wheel_forward"] = wheel_forward
        wheel["wheel_right"] = wheel_right
        wheel["visual_center_world"] = contact_point + contact_normal * config.wheel_radius
        wheel_contact_count += 1
        total_road_height += contact_point.y

        if bool(wheel["is_driven"]):
            driven_omega_sum += float(wheel["omega"])
            driven_wheel_count += 1
        _wheel_states[index] = wheel

    if wheel_contact_count > 0:
        var target_body_y := total_road_height / float(wheel_contact_count) + config.ride_height_m
        var previous_body_y := state.transform.origin.y
        if not _ride_height_initialized and wheel_contact_count >= 3:
            var initial_transform := state.transform
            initial_transform.origin.y = target_body_y
            state.transform = initial_transform
            state.linear_velocity.y = 0.0
            _ride_height_initialized = true
        elif _ride_height_initialized:
            var blend := 1.0 - exp(-config.ride_height_smoothing * dt)
            var corrected_body_y := lerpf(previous_body_y, target_body_y, blend)
            var corrected_transform := state.transform
            corrected_transform.origin.y = corrected_body_y
            state.transform = corrected_transform
            state.linear_velocity.y = (corrected_body_y - previous_body_y) / maxf(dt, 0.0001)

        var load_per_contact := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 / float(wheel_contact_count)
        for index in range(4):
            var wheel: Dictionary = _wheel_states[index]
            if bool(wheel["contact"]):
                wheel["normal_load"] = load_per_contact
                var contact_point: Vector3 = wheel["contact_point"]
                var contact_offset := contact_point - state.transform.origin
                var contact_velocity := state.linear_velocity + state.angular_velocity.cross(contact_offset)
                var wheel_forward: Vector3 = wheel["wheel_forward"]
                var wheel_right: Vector3 = wheel["wheel_right"]
                wheel["contact_offset"] = contact_offset
                wheel["longitudinal_speed"] = contact_velocity.dot(wheel_forward)
                wheel["lateral_speed"] = contact_velocity.dot(wheel_right)
            _wheel_states[index] = wheel

    var average_driven_omega := driven_omega_sum / maxf(float(driven_wheel_count), 1.0)
    var total_drive_torque := _update_powertrain(
        dt,
        average_driven_omega,
        speed_mps,
        throttle_input,
        is_reversing
    )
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
        var surface_friction := 1.0
        var collider := wheel.get("collider") as Node
        if collider != null and collider.has_meta("surface_friction"):
            surface_friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)

        if bool(wheel["contact"]) and normal_load > 1.0:
            contact_count += 1
            var axle_multiplier := runtime_front_grip_multiplier if is_front else runtime_rear_grip_multiplier
            var tyre: Dictionary = ArcadeTireModel.evaluate(
                float(wheel["longitudinal_speed"]),
                float(wheel["lateral_speed"]),
                omega,
                config.wheel_radius,
                normal_load,
                config.mass_kg,
                surface_friction,
                config.tire_static_friction,
                config.tire_sliding_friction,
                config.tire_peak_slip_angle_rad,
                config.tire_slide_angle_rad,
                is_front,
                handbrake_input,
                _drift_state,
                axle_multiplier,
                PhysicsRuntimeConfig.surface_grip_multiplier,
                config.tire_high_slip_lateral_grip_ratio
            )
            longitudinal_force = float(tyre["longitudinal_force"])
            lateral_force = float(tyre["lateral_force"])
            long_slip = float(tyre["long_slip_ratio"])
            slip_angle = float(tyre["slip_angle"])
            var tire_forward: Vector3 = wheel["wheel_forward"]
            var tire_right: Vector3 = wheel["wheel_right"]
            var tire_offset: Vector3 = wheel["contact_offset"]
            var tire_force := tire_forward * longitudinal_force + tire_right * lateral_force
            state.apply_force(tire_force, tire_offset)

        var axle_brake_share := config.front_brake_bias if is_front else (1.0 - config.front_brake_bias)
        var service_brake_torque := brake_input * config.max_brake_torque_nm * axle_brake_share * 0.5
        var parking_brake_torque := handbrake_input * config.handbrake_torque_nm * 0.5 if not is_front else 0.0
        var brake_direction := signf(omega)
        if absf(omega) < 0.2:
            brake_direction = signf(float(wheel["longitudinal_speed"]))
        var brake_torque := brake_direction * (service_brake_torque + parking_brake_torque)
        var wheel_drive_torque := total_drive_torque / maxf(float(driven_wheel_count), 1.0) if is_driven else 0.0
        var tyre_reaction_torque := longitudinal_force * config.wheel_radius
        var net_wheel_torque := wheel_drive_torque - brake_torque - tyre_reaction_torque
        var angular_acceleration := net_wheel_torque / maxf(config.wheel_inertia_kg_m2, 0.05)
        omega = clampf(omega + angular_acceleration * dt, -260.0, 260.0)
        if absf(omega) < 0.25 and absf(float(wheel["longitudinal_speed"])) < 0.5 and brake_input > 0.1:
            omega = 0.0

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

    _apply_aerodynamics(state, forward, up, speed_mps)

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
        "reverse_latched": _reverse_latched,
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
        if config.vehicle_id == &"rx7_fd3s":
            # The imported RX-7 tyres sit slightly too far outboard for the fender width.
            anchor_local.x -= signf(anchor_local.x) * 0.025
        var is_front: bool = config.front_wheel_names.has(wheel_name)
        var is_driven: bool = config.driven_wheel_names.has(wheel_name)
        _append_wheel_state(wheel_name, anchor_local, is_front, is_driven, steer_pivot, spin_pivot)


func _attach_rx7_wheel_components() -> void:
    if config.vehicle_id != &"rx7_fd3s" or _model_root == null:
        return

    # Wheel rims and brake rotors rotate with the hub. Brake calipers are
    # attached separately to the steering pivot and must not spin.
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
        "road_height_m": 0.0,
        "compression": 0.0,
        "raw_compression": 0.0,
        "previous_raw_compression": 0.0,
        "suspension_compression_velocity": 0.0,
        "suspension_velocity_initialized": false,
        "suspension_force": 0.0,
        "long_slip": 0.0,
        "slip_angle": 0.0,
        "contact_point": Vector3.ZERO,
        "contact_normal": Vector3.UP,
        "visual_center_world": to_global(anchor_local),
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
        "suspension_rest_length_m": config.suspension_rest_length,
        "suspension_compression_travel_m": config.suspension_compression_travel_m,
        "suspension_rebound_travel_m": config.suspension_rebound_travel_m,
        "suspension_spring_stiffness_n_m": config.suspension_spring_stiffness_n_m,
        "suspension_damping_n_s_m": config.suspension_damping_n_s_m,
        "front_grip_multiplier": runtime_front_grip_multiplier,
        "rear_grip_multiplier": runtime_rear_grip_multiplier,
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
                runtime_front_grip_multiplier = clampf(value, 0.5, 1.8)
            "rear_grip_multiplier":
                runtime_rear_grip_multiplier = clampf(value, 0.5, 1.8)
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
    runtime_front_grip_multiplier = 1.0
    runtime_rear_grip_multiplier = 1.0
    _apply_config_to_body()

