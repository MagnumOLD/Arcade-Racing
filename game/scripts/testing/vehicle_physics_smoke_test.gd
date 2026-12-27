extends SceneTree

var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "VehiclePhysicsTestRoot"
    root.add_child(_test_root)

    var ground := _create_test_ground()
    _test_root.add_child(ground)

    var failures: Array[String] = []
    var rx7_report := await _run_flat_vehicle_test(
        "RX-7",
        "res://game/resources/vehicles/rx7_fd3s.tres",
        "res://assets/vehicles/mazda_rx7/RX7.glb"
    )
    var challenger_report := await _run_flat_vehicle_test(
        "Challenger",
        "res://game/resources/vehicles/challenger_concept.tres",
        "res://assets/vehicles/dodge_challenger/Challenger.glb"
    )
    ground.queue_free()
    await process_frame

    var canyon_report := await _run_canyon_spawn_test()
    var combined_report := {
        "rx7_flat_ground": rx7_report,
        "challenger_flat_ground": challenger_report,
        "rx7_canyon_spawn": canyon_report,
    }
    print("VEHICLE_PHYSICS_SMOKE_TEST=" + JSON.stringify(combined_report))

    _validate_vehicle_report("RX-7", rx7_report, failures)
    _validate_vehicle_report("Challenger", challenger_report, failures)
    if int(canyon_report.get("wheel_contacts", 0)) < 3:
        failures.append("RX-7 did not establish at least three wheel contacts on the canyon road.")
    if float(canyon_report.get("speed_kmh", 0.0)) < 5.0:
        failures.append("RX-7 failed to accelerate on the canyon road.")
    if not bool(canyon_report.get("position_finite", false)):
        failures.append("Canyon vehicle transform became non-finite.")
    if not bool(canyon_report.get("finish_marker_present", false)):
        failures.append("RaceFinish marker is missing from the canyon scene.")

    _test_root.queue_free()
    await process_frame
    await process_frame
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _create_test_ground() -> StaticBody3D:
    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var ground_shape := CollisionShape3D.new()
    var plane_shape := BoxShape3D.new()
    plane_shape.size = Vector3(2000.0, 1.0, 2000.0)
    ground_shape.shape = plane_shape
    ground_shape.position.y = -0.5
    ground.add_child(ground_shape)
    return ground


func _run_flat_vehicle_test(
    label: String,
    config_path: String,
    model_path: String
) -> Dictionary:
    var config := load(config_path) as VehicleConfig
    var model := load(model_path) as PackedScene
    if config == null or model == null:
        return {"error": label + " config or model missing"}

    var vehicle := VehicleController.new()
    vehicle.name = "PhysicsTest_" + label.replace(" ", "")
    vehicle.config = config
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.position = Vector3(0.0, 2.0, 0.0)
    _test_root.add_child(vehicle)

    for _frame in range(240):
        await physics_frame
    var settled := vehicle.get_telemetry()
    var settled_y := vehicle.global_position.y

    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    var acceleration_samples: Array[Dictionary] = []
    var time_to_100_seconds: float = -1.0
    for frame_index in range(1200):
        await physics_frame
        if (frame_index + 1) % 120 == 0:
            var sample := vehicle.get_telemetry()
            acceleration_samples.append({
                "seconds": float(frame_index + 1) / 120.0,
                "speed_kmh": float(sample.get("speed_kmh", 0.0)),
                "engine_rpm": float(sample.get("engine_rpm", 0.0)),
                "gear": sample.get("gear", "1"),
                "driven_slip_ratio": float(sample.get("average_driven_slip_ratio", 0.0)),
                "traction_control_scale": float(sample.get("traction_control_scale", 1.0)),
                "longitudinal_force_sum_n": _sum_float_array(sample.get("wheel_longitudinal_forces_n", [])),
                "linear_speed_mps": float(sample.get("linear_speed_mps", 0.0)),
                "forward_speed_mps": float(sample.get("forward_speed_mps", 0.0)),
                "yaw_rate_rad_s": float(sample.get("yaw_rate_rad_s", 0.0)),
            })
            if time_to_100_seconds < 0.0 and float(sample.get("speed_kmh", 0.0)) >= 100.0:
                time_to_100_seconds = float(frame_index + 1) / 120.0
    var acceleration := vehicle.get_telemetry()
    var accelerated_speed := float(acceleration.get("speed_kmh", 0.0))

    vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var braking := vehicle.get_telemetry()
    var braked_speed := float(braking.get("speed_kmh", 0.0))

    vehicle.set_controls(0.55, 0.0, 0.65, 0.0)
    for _frame in range(240):
        await physics_frame
    var steering_right := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    for _frame in range(120):
        await physics_frame
    vehicle.set_controls(0.55, 0.0, -0.65, 0.0)
    for _frame in range(240):
        await physics_frame
    var steering_left := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(0.0, 0.65, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var reverse := vehicle.get_telemetry()

    _reset_vehicle_for_smoke_test(vehicle)
    var ground := _test_root.get_node("TestGround") as StaticBody3D
    ground.set_meta("surface_friction", 0.35)
    for _frame in range(240):
        await physics_frame
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var low_grip := vehicle.get_telemetry()
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    ground.set_meta("surface_friction", 1.0)

    var wheelbase_geometry := _get_wheelbase_geometry(acceleration.get("wheel_contact_details", []))
    var low_grip_surface_friction := _average_contact_surface_friction(low_grip.get("wheel_contact_details", []))
    var asphalt_speed_at_3s := float(acceleration_samples[2].get("speed_kmh", 0.0)) if acceleration_samples.size() > 2 else 0.0
    var low_grip_speed_kmh := float(low_grip.get("speed_kmh", 0.0))
    var surface_friction_test_passed := (
        absf(low_grip_surface_friction - 0.35) < 0.08
        and low_grip_speed_kmh < asphalt_speed_at_3s * 0.95
    )

    var report := {
        "settled_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "settled_y": settled_y,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "steering_right_yaw_rate": float(steering_right.get("yaw_rate", 0.0)),
        "steering_left_yaw_rate": float(steering_left.get("yaw_rate", 0.0)),
        "steering_slip_angle_deg": float(steering_right.get("slip_angle_deg", 0.0)),
        "front_axle_anchor_z": wheelbase_geometry.get("front_axle_z", 0.0),
        "rear_axle_anchor_z": wheelbase_geometry.get("rear_axle_z", 0.0),
        "wheelbase_center_offset_m": wheelbase_geometry.get("center_offset_m", 999.0),
        "measured_wheelbase_m": wheelbase_geometry.get("wheelbase_m", 0.0),
        "expected_wheelbase_m": config.wheelbase_m,
        "surface_friction_test_passed": surface_friction_test_passed,
        "asphalt_speed_at_3s_kmh": asphalt_speed_at_3s,
        "low_grip_speed_kmh": low_grip_speed_kmh,
        "low_grip_surface_friction": low_grip_surface_friction,
        "reverse_speed_mps": float(reverse.get("speed_mps", 0.0)),
        "reverse_gear": reverse.get("gear", ""),
        "engine_rpm": float(acceleration.get("engine_rpm", 0.0)),
        "gear": acceleration.get("gear", "1"),
        "wheel_loads": acceleration.get("wheel_loads", []),
        "wheel_long_slip_ratios": acceleration.get("wheel_long_slip_ratios", []),
        "drive_torque_nm": float(acceleration.get("drive_torque_nm", 0.0)),
        "driven_slip_ratio": float(acceleration.get("average_driven_slip_ratio", 0.0)),
        "traction_control_scale": float(acceleration.get("traction_control_scale", 1.0)),
        "wheel_longitudinal_forces_n": acceleration.get("wheel_longitudinal_forces_n", []),
        "wheel_forward_alignments": acceleration.get("wheel_forward_alignments", []),
        "linear_velocity": acceleration.get("linear_velocity", Vector3.ZERO),
        "body_forward": acceleration.get("body_forward", Vector3.FORWARD),
        "acceleration_samples": acceleration_samples,
        "time_to_100_seconds": time_to_100_seconds,
        "position_finite": _is_finite_vector(vehicle.global_position),
        "velocity_finite": _is_finite_vector(vehicle.linear_velocity),
    }
    vehicle.queue_free()
    await process_frame
    return report


func _run_canyon_spawn_test() -> Dictionary:
    var track_scene := load("res://CTTOUGED_candidate.tscn") as PackedScene
    if track_scene == null:
        return {"error": "CTTOUGED candidate scene missing"}

    var track := track_scene.instantiate() as Node3D
    for preview_name in ["Preview_Camera", "Preview_Sun", "Preview_Environment"]:
        var preview_node := track.get_node_or_null(preview_name)
        if preview_node != null:
            track.remove_child(preview_node)
            preview_node.free()
    _test_root.add_child(track)
    # Wait until newly added static collision bodies are synchronized with the physics space.
    await physics_frame

    var start_marker := track.get_node_or_null("Route_Markers/RaceStart") as Marker3D
    if start_marker == null:
        return {"error": "RaceStart marker missing"}

    var spawn_position := start_marker.global_position
    var space := track.get_world_3d().direct_space_state
    var spawn_ray := PhysicsRayQueryParameters3D.create(
        spawn_position + Vector3.UP * 30.0,
        spawn_position - Vector3.UP * 30.0,
        1
    )
    spawn_ray.hit_back_faces = true
    var spawn_surface_hit := space.intersect_ray(spawn_ray)
    var spawn_surface_position: Vector3 = spawn_surface_hit.get("position", Vector3.ZERO)
    var spawn_surface_normal: Vector3 = spawn_surface_hit.get("normal", Vector3.ZERO)

    var wide_ray := PhysicsRayQueryParameters3D.create(
        spawn_position + Vector3.UP * 1000.0,
        spawn_position - Vector3.UP * 1000.0,
        0xFFFFFFFF
    )
    wide_ray.hit_back_faces = true
    wide_ray.hit_from_inside = true
    var wide_surface_hit := space.intersect_ray(wide_ray)

    var road_collision_shape := track.get_node_or_null("CTTOUGED_Road/base00/start01/RoadSurface_StaticBody/CollisionShape") as CollisionShape3D
    var backface_test_hit: Dictionary = {}
    if road_collision_shape != null and road_collision_shape.shape is ConcavePolygonShape3D:
        var road_concave := road_collision_shape.shape as ConcavePolygonShape3D
        road_concave.backface_collision = true
        await physics_frame
        var backface_ray := PhysicsRayQueryParameters3D.create(
            spawn_position + Vector3.UP * 30.0,
            spawn_position - Vector3.UP * 30.0,
            0xFFFFFFFF
        )
        backface_ray.hit_back_faces = true
        backface_test_hit = _test_root.get_world_3d().direct_space_state.intersect_ray(backface_ray)

    var probe_body := StaticBody3D.new()
    probe_body.name = "TemporarySpawnRayProbe"
    probe_body.collision_layer = 1
    var probe_shape := CollisionShape3D.new()
    var probe_box := BoxShape3D.new()
    probe_box.size = Vector3(4.0, 0.1, 4.0)
    probe_shape.shape = probe_box
    probe_body.add_child(probe_shape)
    probe_body.global_position = spawn_position - Vector3.UP * 0.7
    _test_root.add_child(probe_body)
    await physics_frame
    var probe_ray := PhysicsRayQueryParameters3D.create(
        spawn_position + Vector3.UP * 30.0,
        spawn_position - Vector3.UP * 30.0,
        0xFFFFFFFF
    )
    var probe_hit := _test_root.get_world_3d().direct_space_state.intersect_ray(probe_ray)
    var road_collision_debug := _collect_collision_debug(track)
    var config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    var vehicle := VehicleController.new()
    vehicle.name = "CanyonSpawnRX7"
    vehicle.config = config
    vehicle.model_scene = model
    vehicle.input_enabled = false
    vehicle.global_transform = start_marker.global_transform
    _test_root.add_child(vehicle)

    for _frame in range(240):
        await physics_frame
    var settled := vehicle.get_telemetry()
    vehicle.set_controls(0.4, 0.0, 0.0, 0.0)
    for _frame in range(360):
        await physics_frame
    var driving := vehicle.get_telemetry()

    var report := {
        "wheel_contacts": int(settled.get("wheel_contacts", 0)),
        "wheel_visuals_found": int(settled.get("wheel_visuals_found", 0)),
        "settled_y": vehicle.global_position.y,
        "race_start_position": spawn_position,
        "spawn_surface_hit": not spawn_surface_hit.is_empty(),
        "spawn_surface_position": spawn_surface_position,
        "spawn_surface_normal": spawn_surface_normal,
        "spawn_surface_height_delta_m": spawn_position.y - spawn_surface_position.y if not spawn_surface_hit.is_empty() else INF,
        "spawn_surface_collider": String((spawn_surface_hit.get("collider") as Node).name) if not spawn_surface_hit.is_empty() and spawn_surface_hit.get("collider") is Node else "",
        "wide_ray_hit": not wide_surface_hit.is_empty(),
        "wide_ray_collider": String((wide_surface_hit.get("collider") as Node).get_path()) if not wide_surface_hit.is_empty() and wide_surface_hit.get("collider") is Node else "",
        "temporary_probe_hit": not probe_hit.is_empty(),
        "temporary_probe_collider": String((probe_hit.get("collider") as Node).get_path()) if not probe_hit.is_empty() and probe_hit.get("collider") is Node else "",
        "backface_collision_test_hit": not backface_test_hit.is_empty(),
        "backface_collision_test_collider": String((backface_test_hit.get("collider") as Node).get_path()) if not backface_test_hit.is_empty() and backface_test_hit.get("collider") is Node else "",
        "road_backface_collision_enabled": road_collision_shape != null and road_collision_shape.shape is ConcavePolygonShape3D and (road_collision_shape.shape as ConcavePolygonShape3D).backface_collision,
        "road_collision_debug": road_collision_debug,
        "speed_kmh": float(driving.get("speed_kmh", 0.0)),
        "position": vehicle.global_position,
        "position_finite": _is_finite_vector(vehicle.global_position),
        "finish_marker_present": track.get_node_or_null("Route_Markers/RaceFinish") != null,
    }
    vehicle.queue_free()
    track.queue_free()
    await process_frame
    return report



func _collect_collision_debug(root_node: Node) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    var bodies := root_node.find_children("*", "StaticBody3D", true, false)
    result.append({"static_body_count": bodies.size()})
    for body_node in bodies:
        var body := body_node as StaticBody3D
        if body.name != "RoadSurface_StaticBody":
            continue
        var shapes: Array[Dictionary] = []
        for child in body.get_children():
            if child is CollisionShape3D:
                var collision_shape := child as CollisionShape3D
                var shape_info := {
                    "path": String(collision_shape.get_path()),
                    "disabled": collision_shape.disabled,
                    "shape_type": collision_shape.shape.get_class() if collision_shape.shape != null else "null",
                    "global_position": collision_shape.global_position,
                    "global_transform": collision_shape.global_transform,
                }
                if collision_shape.shape is ConcavePolygonShape3D:
                    shape_info["face_vertex_count"] = (collision_shape.shape as ConcavePolygonShape3D).get_faces().size()
                shapes.append(shape_info)
        result.append({
            "path": String(body.get_path()),
            "collision_layer": body.collision_layer,
            "collision_mask": body.collision_mask,
            "global_position": body.global_position,
            "global_transform": body.global_transform,
            "inside_tree": body.is_inside_tree(),
            "space_rid_valid": PhysicsServer3D.body_get_space(body.get_rid()).is_valid(),
            "server_shape_count": PhysicsServer3D.body_get_shape_count(body.get_rid()),
            "shapes": shapes,
        })
    return result


func _validate_vehicle_report(label: String, report: Dictionary, failures: Array[String]) -> void:
    if report.has("error"):
        failures.append(String(report["error"]))
        return
    if int(report.get("settled_contacts", 0)) < 3:
        failures.append(label + " did not settle on at least three wheels.")
    if int(report.get("wheel_visuals_found", 0)) != 4:
        failures.append(label + " did not bind all four original wheel pivots.")
    if float(report.get("settled_y", 0.0)) < 0.35 or float(report.get("settled_y", 0.0)) > 1.0:
        failures.append(label + " static ride height is outside the expected range.")
    var accelerated_speed: float = float(report.get("acceleration_speed_kmh", 0.0))
    var braked_speed: float = float(report.get("braking_speed_kmh", 0.0))
    if accelerated_speed < 10.0:
        failures.append(label + " acceleration was too weak.")
    if braked_speed >= accelerated_speed:
        failures.append(label + " service brakes did not reduce speed.")
    if float(report.get("steering_right_yaw_rate", 0.0)) > -0.03:
        failures.append(label + " right steering input produced the wrong yaw direction.")
    if float(report.get("steering_left_yaw_rate", 0.0)) < 0.03:
        failures.append(label + " left steering input produced the wrong yaw direction.")
    if absf(float(report.get("wheelbase_center_offset_m", 999.0))) > 0.25:
        failures.append(label + " wheelbase is not centered on the vehicle physics origin.")
    if absf(float(report.get("measured_wheelbase_m", 0.0)) - float(report.get("expected_wheelbase_m", 0.0))) > 0.35:
        failures.append(label + " measured wheelbase does not match the vehicle configuration.")
    if not bool(report.get("surface_friction_test_passed", false)):
        failures.append(label + " surface_friction metadata did not reduce available grip.")
    if float(report.get("reverse_speed_mps", 0.0)) > -1.2 or String(report.get("reverse_gear", "")) != "R":
        failures.append(label + " reverse drive did not remain engaged above walking speed.")
    if not bool(report.get("position_finite", false)) or not bool(report.get("velocity_finite", false)):
        failures.append(label + " physics produced a non-finite transform or velocity.")


func _sum_float_array(values: Array) -> float:
    var total := 0.0
    for value in values:
        total += float(value)
    return total


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


func _reset_vehicle_for_smoke_test(vehicle: VehicleController) -> void:
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
    vehicle.freeze = true
    vehicle.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, 0.0))
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.sleeping = false
    vehicle.freeze = false


func _get_wheelbase_geometry(details: Array) -> Dictionary:
    var front_z: Array[float] = []
    var rear_z: Array[float] = []
    for detail in details:
        if not detail is Dictionary:
            continue
        var anchor: Vector3 = detail.get("anchor_local", Vector3.ZERO)
        if bool(detail.get("is_front", false)):
            front_z.append(anchor.z)
        else:
            rear_z.append(anchor.z)
    if front_z.is_empty() or rear_z.is_empty():
        return {"front_axle_z": 0.0, "rear_axle_z": 0.0, "center_offset_m": 999.0, "wheelbase_m": 0.0}
    var front_mean := _mean_float_array(front_z)
    var rear_mean := _mean_float_array(rear_z)
    return {
        "front_axle_z": front_mean,
        "rear_axle_z": rear_mean,
        "center_offset_m": (front_mean + rear_mean) * 0.5,
        "wheelbase_m": absf(front_mean - rear_mean),
    }


func _average_contact_surface_friction(details: Array) -> float:
    var total := 0.0
    var count := 0
    for detail in details:
        if detail is Dictionary and bool(detail.get("contact", false)):
            total += float(detail.get("surface_friction", 1.0))
            count += 1
    return total / float(count) if count > 0 else 1.0


func _mean_float_array(values: Array[float]) -> float:
    var total := 0.0
    for value in values:
        total += value
    return total / float(values.size()) if not values.is_empty() else 0.0
