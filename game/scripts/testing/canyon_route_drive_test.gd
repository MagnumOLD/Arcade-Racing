extends Node


const MAX_ROUTE_FRAMES := 18000
const WAYPOINT_REACH_DISTANCE_M := 18.0
const STUCK_FRAME_LIMIT := 900


func _ready() -> void:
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

    var route_points: Array[Vector3] = []
    for marker_index in path_order:
        var marker: Dictionary = markers[int(marker_index)]
        var source_position: Array = marker.get("position", [])
        route_points.append(Vector3(
            float(source_position[0]),
            float(source_position[2]),
            -float(source_position[1])
        ))

    GameSession.selected_vehicle_id = &"rx7_fd3s"
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        push_error("Race scene could not be loaded for route drive test.")
        get_tree().quit(1)
        return
    var race := race_scene.instantiate() as Node3D
    add_child(race)
    await get_tree().process_frame
    await get_tree().physics_frame

    var vehicle := race.get_node_or_null("rx7_fd3s") as VehicleController
    if vehicle == null:
        push_error("RX-7 did not spawn for full canyon route drive test.")
        get_tree().quit(1)
        return
    vehicle.input_enabled = false

    var waypoint_index := 0
    var stuck_frames := 0
    var previous_position := vehicle.global_position
    var maximum_speed_kmh := 0.0
    var minimum_wheel_contacts := 4
    var reached_finish := false
    var frames_used := 0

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
        if waypoint_index != previous_waypoint_index:
            print("ARCADE_RACING_ROUTE_PROGRESS=" + JSON.stringify({
                "waypoint": waypoint_index,
                "position": position,
                "speed_kmh": float(vehicle.get_telemetry().get("speed_kmh", 0.0)),
                "distance_to_next_m": horizontal_position.distance_to(Vector2(route_points[mini(waypoint_index + 1, route_points.size() - 1)].x, route_points[mini(waypoint_index + 1, route_points.size() - 1)].z)),
            }))

        var target_index := mini(waypoint_index + 1, route_points.size() - 1)
        var target := route_points[target_index]
        var target_direction := Vector3(target.x - position.x, 0.0, target.z - position.z).normalized()
        var forward := -vehicle.global_transform.basis.z
        forward.y = 0.0
        forward = forward.normalized()
        var heading_error := atan2(forward.cross(target_direction).y, forward.dot(target_direction))
        var steering := clampf(-heading_error * 1.65, -1.0, 1.0)
        var speed_kmh := float(vehicle.get_telemetry().get("speed_kmh", 0.0))
        maximum_speed_kmh = maxf(maximum_speed_kmh, speed_kmh)

        var throttle := 0.88
        var brake := 0.0
        if absf(heading_error) > 0.95:
            throttle = 0.12
            brake = 0.55
        elif absf(heading_error) > 0.62:
            throttle = 0.35
            brake = 0.25
        elif absf(heading_error) > 0.38:
            throttle = 0.58
        if speed_kmh > 145.0:
            throttle = minf(throttle, 0.35)
        vehicle.set_controls(throttle, steering, brake, 0.0)

        var telemetry := vehicle.get_telemetry()
        minimum_wheel_contacts = mini(minimum_wheel_contacts, int(telemetry.get("wheel_contacts", 0)))
        if position.y < -20.0:
            push_warning("Route drive left the canyon collision surface at " + str(position))
            break
        if race.call("is_race_finished"):
            reached_finish = true
            break

        if position.distance_to(previous_position) < 0.035 and waypoint_index < route_points.size() - 1:
            stuck_frames += 1
        else:
            stuck_frames = 0
        previous_position = position
        if stuck_frames > STUCK_FRAME_LIMIT:
            break

        if frame_index % 120 == 119:
            await get_tree().physics_frame
        else:
            await get_tree().physics_frame

    var report := {
        "route_marker_count": route_points.size(),
        "waypoints_reached": waypoint_index,
        "frames_used": frames_used,
        "simulated_seconds": float(frames_used) / 120.0,
        "maximum_speed_kmh": maximum_speed_kmh,
        "minimum_wheel_contacts": minimum_wheel_contacts,
        "finish_triggered": reached_finish,
        "final_position": vehicle.global_position,
        "stuck_frames": stuck_frames,
    }
    print("ARCADE_RACING_FULL_ROUTE_DRIVE=" + JSON.stringify(report))
    race.queue_free()
    await get_tree().process_frame
    if not reached_finish or waypoint_index < route_points.size() - 2 or minimum_wheel_contacts < 3:
        push_error("RX-7 did not complete the entire canyon route under its own power.")
        get_tree().quit(1)
    else:
        print("ARCADE_RACING_FULL_ROUTE_DRIVE_PASS")
        get_tree().quit(0)
