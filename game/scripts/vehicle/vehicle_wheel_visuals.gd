class_name VehicleWheelVisuals
extends RefCounted


static func setup_wheels(model_root: Node3D, body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary], suspension) -> int:
    var wheel_visuals_found := 0
    _attach_rx7_wheel_components(model_root, config)
    for wheel_name in config.wheel_names:
        var wheel_node := model_root.find_child(wheel_name, true, false) as Node3D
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

        _attach_rx7_brake_caliper(model_root, config, wheel_name, steer_pivot)

        var anchor_local: Vector3 = body.to_local(steer_pivot.global_position)
        if config.vehicle_id == &"rx7_fd3s":
            # The imported RX-7 tyres sit slightly too far outboard for the fender width.
            anchor_local.x -= signf(anchor_local.x) * 0.025
        var is_front: bool = config.front_wheel_names.has(wheel_name)
        var is_driven: bool = config.driven_wheel_names.has(wheel_name)
        _append_wheel_state(body, config, wheel_states, suspension, wheel_name, anchor_local, is_front, is_driven, steer_pivot, spin_pivot)


    return wheel_visuals_found


static func _attach_rx7_wheel_components(model_root: Node3D, config: VehicleConfig) -> void:
    if config.vehicle_id != &"rx7_fd3s" or model_root == null:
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
        var wheel_root := model_root.find_child(wheel_name, true, false) as Node3D
        if wheel_root == null:
            push_warning("RX-7 wheel assembly is missing its pivot: " + wheel_name)
            continue
        for part_name in wheel_parts[wheel_name]:
            var part := model_root.find_child(part_name, true, false) as Node3D
            if part == null:
                push_warning("RX-7 wheel assembly is missing mesh: " + part_name)
                continue
            if part == wheel_root or wheel_root.is_ancestor_of(part):
                continue
            part.reparent(wheel_root, true)


static func _attach_rx7_brake_caliper(model_root: Node3D, config: VehicleConfig, wheel_name: String, steer_pivot: Node3D) -> void:
    if config.vehicle_id != &"rx7_fd3s" or model_root == null:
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

    var caliper := model_root.find_child(caliper_name, true, false) as Node3D
    if caliper == null:
        push_warning("RX-7 brake caliper is missing: " + caliper_name)
        return
    if caliper.get_parent() != steer_pivot:
        caliper.reparent(steer_pivot, true)


static func setup_fallback_wheels(body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary], suspension) -> void:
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
        body.add_child(steer_pivot)
        var spin_pivot := Node3D.new()
        spin_pivot.name = String(item["name"]) + "_SpinPivot"
        steer_pivot.add_child(spin_pivot)
        _append_wheel_state(
            body,
            config,
            wheel_states,
            suspension,
            String(item["name"]),
            item["anchor"],
            bool(item["front"]),
            bool(item["driven"]),
            steer_pivot,
            spin_pivot
        )


static func _append_wheel_state(
    body: RigidBody3D,
    config: VehicleConfig,
    wheel_states: Array[Dictionary],
    suspension,
    wheel_name: String,
    anchor_local: Vector3,
    is_front: bool,
    is_driven: bool,
    steer_pivot: Node3D,
    spin_pivot: Node3D
) -> void:
    wheel_states.append({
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
        "visual_center_world": body.to_global(anchor_local),
        "contact_offset": Vector3.ZERO,
        "wheel_forward": Vector3.FORWARD,
        "wheel_right": Vector3.RIGHT,
        "longitudinal_speed": 0.0,
        "lateral_speed": 0.0,
    })
    suspension.add_wheel_query(body, config)





static func update_wheels(
    wheel_states: Array[Dictionary],
    steering_angle_rad: float,
    config: VehicleConfig,
    delta: float
) -> void:
    for wheel in wheel_states:
        var steer_pivot := wheel["steer_pivot"] as Node3D
        var spin_pivot := wheel["spin_pivot"] as Node3D
        if bool(wheel["is_front"]):
            steer_pivot.rotation.y = steering_angle_rad
        else:
            steer_pivot.rotation.y = 0.0
        steer_pivot.global_position = wheel["visual_center_world"]
        wheel["spin_angle"] = float(wheel["spin_angle"]) + float(wheel["omega"]) * delta
        var spin_axis := config.wheel_spin_axis.normalized()
        if spin_axis.length_squared() < 0.5:
            spin_axis = Vector3.RIGHT
        spin_pivot.basis = Basis(spin_axis, float(wheel["spin_angle"]))
