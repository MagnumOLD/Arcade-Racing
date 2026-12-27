extends Node


const MAX_ROUTE_FRAMES := 48000
const WAYPOINT_REACH_DISTANCE_M := 8.0
const STUCK_FRAME_LIMIT := 1200
const MAX_ALLOWED_LOW_CONTACT_RATIO := 0.10
const MAX_LATERAL_ERROR_M := 6.0
const MAX_CONSECUTIVE_LOW_CONTACT_FRAMES := 60


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    call_deferred("_run_test")


func _run_test() -> void:
    var audit_text := FileAccess.get_file_as_string("res://reports/canyon-route-json-audit.json")
    var audit = JSON.parse_string(audit_text)
    if not audit is Dictionary:
        push_error("Canyon route audit JSON could not be loaded.")
        get_tree().quit(1)
        return

    var placements: Array = audit.get("route_placements", [])
    var markers: Array[Dictionary] = []
    for placement in placements:
        if placement is Dictionary and String(placement.get("shapeName", "")).to_upper().contains("CATSEYEORANGE"):
            markers.append(placement)
    var path_order: Array = audit.get("route_spawn_points", {}).get("catseye_path_order", [])
    if path_order.size() != 149 or markers.is_empty():
        push_error("The full 149-marker canyon route is not available.")
        get_tree().quit(1)
        return

    var centerline_points: Array = audit.get("route_centerline_points_godot", [])
    if centerline_points.size() != path_order.size():
        push_error("Road-mesh centerline does not contain one waypoint for every catseye marker.")
        get_tree().quit(1)
        return
    var route_points: Array[Vector3] = []
    for centerline_point in centerline_points:
        if not centerline_point is Array or centerline_point.size() != 3:
            push_error("Road-mesh centerline contains an invalid Godot waypoint.")
            get_tree().quit(1)
            return
        route_points.append(Vector3(
            float(centerline_point[0]),
            float(centerline_point[1]),
            float(centerline_point[2])
        ))

    var vehicle_cases: Array[Dictionary] = [
        {"id": &"rx7_fd3s", "label": "RX-7"},
        {"id": &"challenger_concept", "label": "Challenger"},
    ]
    var reports: Array[Dictionary] = []
    var failures: Array[String] = []

    for vehicle_case in vehicle_cases:
        var vehicle_id: StringName = vehicle_case["id"]
        var label := String(vehicle_case["label"])
        var report: Dictionary = await _run_vehicle_route_test(route_points, vehicle_id, label)
        reports.append(report)
        if not bool(report.get("success", false)):
            failures.append(label + ": " + String(report.get("failure_reason", "Full route test failed.")))

    print("ARCADE_RACING_FULL_ROUTE_DRIVE=" + JSON.stringify(reports))
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        get_tree().quit(1)
    else:
        print("ARCADE_RACING_FULL_ROUTE_DRIVE_PASS")
        get_tree().quit(0)


func _run_vehicle_route_test(
    route_points: Array[Vector3],
    vehicle_id: StringName,
    label: String
) -> Dictionary:
    GameSession.selected_vehicle_id = vehicle_id
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        return {"vehicle": label, "success": false, "failure_reason": "Race scene could not be loaded."}

    var race := race_scene.instantiate() as Node3D
    add_child(race)
    await get_tree().process_frame
    await get_tree().physics_frame

    var vehicle := race.get_node_or_null(String(vehicle_id)) as VehicleController
    if vehicle == null:
        race.queue_free()
        await get_tree().process_frame
        return {"vehicle": label, "success": false, "failure_reason": "Selected vehicle did not spawn."}
    vehicle.input_enabled = false

    var waypoint_index := 0
    var stuck_frames := 0
    var recovery_frames_remaining := 0
    var recovery_attempts := 0
    var previous_position := vehicle.global_position
    var initial_forward_direction := -vehicle.global_transform.basis.z
    var initial_route_direction := (route_points[1] - route_points[0]).normalized()
    var initial_heading_alignment := initial_forward_direction.normalized().dot(initial_route_direction)
    var maximum_speed_kmh := 0.0
    var maximum_lateral_error_m := 0.0
    var minimum_wheel_contacts := 4
    var low_contact_frames := 0
    var maximum_consecutive_low_contact_frames := 0
    var consecutive_low_contact_frames := 0
    var reached_finish := false
    var left_collision_surface := false
    var frames_used := 0
    var last_control_report: Dictionary = {}

    for frame_index in range(MAX_ROUTE_FRAMES):
        frames_used = frame_index + 1
        var position := vehicle.global_position
        var horizontal_position := Vector2(position.x, position.z)

        var previous_waypoint_index := waypoint_index
        while waypoint_index < route_points.size() - 1:
            var waypoint_position := route_points[waypoint_index]
            var waypoint_horizontal := Vector2(waypoint_position.x, waypoint_position.z)
            if horizontal_position.distance_to(waypoint_horizontal) > WAYPOINT_REACH_DISTANCE_M:
                break
            waypoint_index += 1

        var current_telemetry := vehicle.get_telemetry()
        var speed_kmh := float(current_telemetry.get("speed_kmh", 0.0))
        var speed_mps := absf(float(current_telemetry.get("speed_mps", 0.0)))
        var lookahead_distance := clampf(40.0 + speed_kmh / 3.6 * 0.35, 40.0, 55.0)
        var target := _get_lookahead_point(route_points, waypoint_index, position, lookahead_distance)
        var target_index := waypoint_index
        var vehicle_basis := vehicle.global_transform.basis.orthonormalized()
        var local_target: Vector3 = vehicle_basis.inverse() * (target - position)
        var alpha := atan2(local_target.x, -local_target.z)
        var pure_pursuit_angle := atan2(
            2.0 * vehicle.config.wheelbase_m * sin(alpha),
            lookahead_distance
        )
        var nearest_route_point := _get_nearest_route_point(route_points, waypoint_index, position)
        var local_path_offset := vehicle_basis.inverse() * (nearest_route_point - position)
        var cross_track_error_m := local_path_offset.x
        maximum_lateral_error_m = maxf(maximum_lateral_error_m, absf(cross_track_error_m))
        var cross_track_correction := atan2(cross_track_error_m * 0.10, speed_mps + 8.0)
        maximum_speed_kmh = maxf(maximum_speed_kmh, speed_kmh)

        var target_speed_kmh := _get_route_speed_limit(route_points, waypoint_index)
        var slip_angle_abs := absf(float(current_telemetry.get("slip_angle_deg", 0.0)))
        if slip_angle_abs > 10.0:
            target_speed_kmh = minf(target_speed_kmh, maxf(40.0, 65.0 - (slip_angle_abs - 10.0) * 0.8))
        var effective_steer_limit := lerpf(
            vehicle.config.max_steer_angle_rad,
            vehicle.config.max_steer_angle_rad * vehicle.config.high_speed_steer_factor,
            clampf(speed_kmh / 270.0, 0.0, 1.0)
        )
        var desired_steer_angle := pure_pursuit_angle + cross_track_correction
        var steering := clampf(desired_steer_angle / maxf(effective_steer_limit, 0.05), -1.0, 1.0)

        var speed_error := target_speed_kmh - speed_kmh
        var throttle := clampf(0.22 + speed_error / 65.0, 0.0, 0.72)
        var brake := clampf(-speed_error / 24.0, 0.0, 0.9)
        if brake > 0.05:
            throttle = 0.0

        var recovery_active := false
        if stuck_frames > 180 and recovery_frames_remaining <= 0 and recovery_attempts < 3:
            recovery_frames_remaining = 180
            recovery_attempts += 1
        if recovery_frames_remaining > 0:
            vehicle.set_controls(0.0, 0.65, clampf(-steering * 0.5, -0.5, 0.5), 0.0)
            recovery_frames_remaining -= 1
            recovery_active = true
        else:
            vehicle.set_controls(throttle, brake, steering, 0.0)

        last_control_report = {
            "waypoint": waypoint_index,
            "yaw_rate": float(current_telemetry.get("yaw_rate", 0.0)),
            "body_slip_angle_deg": float(current_telemetry.get("slip_angle_deg", 0.0)),
            "average_driven_slip_ratio": float(current_telemetry.get("average_driven_slip_ratio", 0.0)),
            "traction_control_scale": float(current_telemetry.get("traction_control_scale", 1.0)),
            "signed_speed_mps": float(current_telemetry.get("speed_mps", 0.0)),
            "recovery_active": recovery_active,
            "recovery_attempts": recovery_attempts,
            "forward_direction": -vehicle.global_transform.basis.z,
            "cross_track_error_m": cross_track_error_m,
            "cross_track_correction_deg": rad_to_deg(cross_track_correction),
            "target_index": target_index,
            "target_speed_kmh": target_speed_kmh,
            "slip_angle_deg": float(current_telemetry.get("slip_angle_deg", 0.0)),
            "lookahead_distance_m": lookahead_distance,
            "speed_kmh": speed_kmh,
            "heading_error_deg": rad_to_deg(alpha),
            "steering": steering,
            "throttle": throttle,
            "brake": brake,
        }

        var telemetry := vehicle.get_telemetry()
        var wheel_contacts := int(telemetry.get("wheel_contacts", 0))
        minimum_wheel_contacts = mini(minimum_wheel_contacts, wheel_contacts)
        if wheel_contacts < 3:
            low_contact_frames += 1
            consecutive_low_contact_frames += 1
            maximum_consecutive_low_contact_frames = maxi(
                maximum_consecutive_low_contact_frames,
                consecutive_low_contact_frames
            )
        else:
            consecutive_low_contact_frames = 0

        if waypoint_index != previous_waypoint_index:
            print("ARCADE_RACING_ROUTE_PROGRESS=" + JSON.stringify({
                "vehicle": label,
                "waypoint": waypoint_index,
                "position": position,
                "speed_kmh": speed_kmh,
                "target_speed_kmh": target_speed_kmh,
                "steering": steering,
                "heading_error_deg": rad_to_deg(alpha),
                "cross_track_error_m": cross_track_error_m,
            }))

        if position.y < -20.0:
            left_collision_surface = true
            push_warning(label + " left the canyon collision surface at " + str(position))
            break
        if race.call("is_race_finished"):
            reached_finish = true
            break

        if speed_kmh < 2.0 and position.distance_to(previous_position) < 0.035 and waypoint_index < route_points.size() - 1:
            stuck_frames += 1
        else:
            stuck_frames = 0
        previous_position = position
        if stuck_frames > STUCK_FRAME_LIMIT:
            break

        await get_tree().physics_frame

    var contact_ratio := 1.0 - float(low_contact_frames) / maxf(float(frames_used), 1.0)
    var final_telemetry := vehicle.get_telemetry()
    var colliding_body_names: Array[String] = []
    var colliding_body_paths: Array[String] = []
    for colliding_body in vehicle.get_colliding_bodies():
        colliding_body_names.append(String(colliding_body.name))
        colliding_body_paths.append(String(colliding_body.get_path()))

    var success := (
        reached_finish
        and waypoint_index >= route_points.size() - 2
        and contact_ratio >= 1.0 - MAX_ALLOWED_LOW_CONTACT_RATIO
        and maximum_consecutive_low_contact_frames <= MAX_CONSECUTIVE_LOW_CONTACT_FRAMES
        and maximum_lateral_error_m <= MAX_LATERAL_ERROR_M
        and initial_heading_alignment >= 0.8
        and not left_collision_surface
    )
    var report := {
        "vehicle": label,
        "success": success,
        "route_marker_count": markers.size(),
        "route_centerline_waypoint_count": route_points.size(),
        "waypoints_reached": waypoint_index,
        "frames_used": frames_used,
        "simulated_seconds": float(frames_used) / float(Engine.physics_ticks_per_second),
        "maximum_speed_kmh": maximum_speed_kmh,
        "maximum_lateral_error_m": maximum_lateral_error_m,
        "minimum_wheel_contacts": minimum_wheel_contacts,
        "contact_ratio": contact_ratio,
        "maximum_consecutive_low_contact_frames": maximum_consecutive_low_contact_frames,
        "finish_triggered": reached_finish,
        "left_collision_surface": left_collision_surface,
        "final_position": vehicle.global_position,
        "final_speed_kmh": float(final_telemetry.get("speed_kmh", 0.0)),
        "final_slip_angle_deg": float(final_telemetry.get("slip_angle_deg", 0.0)),
        "final_yaw_rate": float(final_telemetry.get("yaw_rate", 0.0)),
        "initial_forward_direction": initial_forward_direction,
        "initial_route_direction": initial_route_direction,
        "initial_heading_alignment": initial_heading_alignment,
        "final_forward_direction": -vehicle.global_transform.basis.z,
        "final_gear": final_telemetry.get("gear", ""),
        "final_drive_torque_nm": float(final_telemetry.get("drive_torque_nm", 0.0)),
        "final_reverse_latched": bool(final_telemetry.get("reverse_latched", false)),
        "final_wheel_contact_details": final_telemetry.get("wheel_contact_details", []),
        "final_colliding_bodies": colliding_body_names,
        "final_colliding_body_paths": colliding_body_paths,
        "recovery_attempts": recovery_attempts,
        "stuck_frames": stuck_frames,
        "last_controls": last_control_report,
    }
    if not success:
        report["failure_reason"] = "Vehicle did not complete the entire route while remaining on the drivable surface."
    print("ARCADE_RACING_ROUTE_VEHICLE_RESULT=" + JSON.stringify(report))

    race.queue_free()
    await get_tree().process_frame
    return report


func _get_route_speed_limit(points: Array[Vector3], index: int) -> float:
    const MAX_TEST_SPEED_KMH := 65.0
    const TEST_LATERAL_ACCEL_G := 0.4
    var safe_speed := MAX_TEST_SPEED_KMH
    var last_curve_index := mini(index + 5, points.size() - 3)
    if last_curve_index < index:
        return MAX_TEST_SPEED_KMH
    for curve_index in range(index, last_curve_index + 1):
        var first := Vector2(points[curve_index].x, points[curve_index].z)
        var middle := Vector2(points[curve_index + 1].x, points[curve_index + 1].z)
        var last := Vector2(points[curve_index + 2].x, points[curve_index + 2].z)
        var segment_a := middle - first
        var segment_b := last - middle
        var chord := last - first
        var twice_area := absf(segment_a.cross(segment_b))
        if twice_area < 0.05:
            continue
        var radius := segment_a.length() * segment_b.length() * chord.length() / (2.0 * twice_area)
        var curve_safe_speed := sqrt(TEST_LATERAL_ACCEL_G * 9.81 * radius) * 3.6 * 0.9
        safe_speed = minf(safe_speed, curve_safe_speed)
    return clampf(safe_speed, 45.0, MAX_TEST_SPEED_KMH)


func _get_lookahead_point(
    points: Array[Vector3],
    progress_index: int,
    position: Vector3,
    lookahead_distance: float
) -> Vector3:
    var search_start := maxi(progress_index - 1, 0)
    var search_end := mini(progress_index + 1, points.size() - 2)
    var position_xz := Vector2(position.x, position.z)
    var nearest_segment := search_start
    var nearest_t := 0.0
    var nearest_distance_squared := INF

    for segment_index in range(search_start, search_end + 1):
        var segment_start := Vector2(points[segment_index].x, points[segment_index].z)
        var segment_end := Vector2(points[segment_index + 1].x, points[segment_index + 1].z)
        var segment := segment_end - segment_start
        var t := clampf(
            (position_xz - segment_start).dot(segment) / maxf(segment.length_squared(), 0.001),
            0.0,
            1.0
        )
        var projected := segment_start + segment * t
        var distance_squared := position_xz.distance_squared_to(projected)
        if distance_squared < nearest_distance_squared:
            nearest_distance_squared = distance_squared
            nearest_segment = segment_index
            nearest_t = t

    var cursor := points[nearest_segment].lerp(points[nearest_segment + 1], nearest_t)
    var remaining := lookahead_distance
    var segment_index := nearest_segment
    while segment_index < points.size() - 1:
        var endpoint := points[segment_index + 1]
        var segment_length := Vector2(endpoint.x - cursor.x, endpoint.z - cursor.z).length()
        if segment_length >= remaining:
            return cursor.lerp(endpoint, remaining / maxf(segment_length, 0.001))
        remaining -= segment_length
        cursor = endpoint
        segment_index += 1
    return points.back()


func _get_nearest_route_point(points: Array[Vector3], progress_index: int, position: Vector3) -> Vector3:
    var search_start := maxi(progress_index - 1, 0)
    var search_end := mini(progress_index + 1, points.size() - 2)
    var position_xz := Vector2(position.x, position.z)
    var nearest_segment := search_start
    var nearest_t := 0.0
    var nearest_distance_squared := INF
    for segment_index in range(search_start, search_end + 1):
        var segment_start := Vector2(points[segment_index].x, points[segment_index].z)
        var segment_end := Vector2(points[segment_index + 1].x, points[segment_index + 1].z)
        var segment := segment_end - segment_start
        var t := clampf((position_xz - segment_start).dot(segment) / maxf(segment.length_squared(), 0.001), 0.0, 1.0)
        var projected := segment_start + segment * t
        var distance_squared := position_xz.distance_squared_to(projected)
        if distance_squared < nearest_distance_squared:
            nearest_distance_squared = distance_squared
            nearest_segment = segment_index
            nearest_t = t
    return points[nearest_segment].lerp(points[nearest_segment + 1], nearest_t)
