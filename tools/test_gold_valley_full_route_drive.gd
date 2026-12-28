extends SceneTree

const RACE_SCENE := "res://game/scenes/gold_valley_race_test.tscn"
const TARGET_SPEED_MAX_KMH := 48.0
const TARGET_SPEED_MIN_KMH := 26.0
const MAX_FRAMES_PER_CAR := 60 * 60 * 12
const DEBUG_START_PROGRESS_M := 5000.0
const VEHICLES_TO_TEST := ["rx7_fd3s"]
const LOOKAHEAD_MIN_M := 12.0
const LOOKAHEAD_MAX_M := 24.0
const WHEELBASE_M := 3.0
const MAX_STEER_ANGLE_RAD := 0.61

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var results: Array[Dictionary] = []
    for vehicle_id in VEHICLES_TO_TEST:
        var result: Dictionary = await _drive_vehicle(vehicle_id)
        results.append(result)
        if not bool(result.get("passed", false)):
            print("GOLD_VALLEY_FULL_DRIVE_FAILURE_DETAILS=%s" % JSON.stringify(result))
            print("GOLD_VALLEY_FULL_DRIVE_FAIL_VEHICLE=%s" % str(result.get("vehicle", vehicle_id)))
            quit(1)
            return
    print("GOLD_VALLEY_FULL_DRIVE_RESULTS=%s" % JSON.stringify(results))
    print("GOLD_VALLEY_FULL_ROUTE_DRIVE_PASS")
    quit(0)

func _drive_vehicle(vehicle_id: String) -> Dictionary:
    var game_session := root.get_node_or_null("GameSession")
    if game_session == null:
        return {"vehicle": vehicle_id, "passed": false, "reason": "GameSession autoload is unavailable."}
    game_session.set("selected_vehicle_id", vehicle_id)
    var packed := load(RACE_SCENE) as PackedScene
    if packed == null:
        return {"vehicle": vehicle_id, "passed": false, "reason": "Gold Valley race test scene could not load."}

    var race := packed.instantiate() as Node3D
    root.add_child(race)
    for i in range(180):
        await physics_frame
        if race.get_node_or_null("PlayerVehicle") != null and race.get_node_or_null("GoldValleyRun") != null:
            break

    var vehicle := race.find_child(vehicle_id, true, false) as Node3D
    var track := race.find_child("GoldValleyRun", true, false) as Node3D
    if vehicle == null or track == null:
        var child_names: Array[String] = []
        for child in race.get_children():
            child_names.append(child.name)
        var configured_track_path := str(race.get("track_scene_path"))
        var track_class := "missing"
        var track_candidate := race.find_child("GoldValleyRun", true, false)
        if track_candidate != null:
            track_class = track_candidate.get_class()
        race.queue_free()
        await process_frame
        return {
            "vehicle": vehicle_id,
            "passed": false,
            "reason": "Vehicle or GoldValleyRun node missing.",
            "vehicle_exists": vehicle != null,
            "track_exists": track != null,
            "track_scene_path": configured_track_path,
            "track_class": track_class,
            "race_children": child_names
        }

    var path := track.get_node_or_null("RoadCenterline") as Path3D
    if path == null or path.curve == null:
        race.queue_free()
        await process_frame
        return {"vehicle": vehicle_id, "passed": false, "reason": "RoadCenterline Path3D missing."}

    vehicle.set("input_enabled", false)
    for i in range(240):
        vehicle.call("set_controls", 0.0, 0.0, 0.0, 0.0)
        await physics_frame

    if float(race.call("get_elapsed_race_seconds")) <= 0.0:
        race.queue_free()
        await process_frame
        return {"vehicle": vehicle_id, "passed": false, "reason": "Race timer did not start."}

    if DEBUG_START_PROGRESS_M > 0.0:
        var debug_curve: Curve3D = path.curve
        var debug_offset := minf(float(track.get_node("RoadCenterline").get_meta("race_start_distance_m", 0.0)) + DEBUG_START_PROGRESS_M, debug_curve.get_baked_length() - 30.0)
        var debug_local_position := debug_curve.sample_baked(debug_offset)
        var debug_tangent := debug_curve.sample_baked(debug_offset + 2.0) - debug_curve.sample_baked(debug_offset - 2.0)
        var debug_yaw := atan2(-debug_tangent.x, -debug_tangent.z)
        var debug_body := vehicle as RigidBody3D
        debug_body.global_transform = Transform3D(Basis(Vector3.UP, debug_yaw), path.to_global(debug_local_position) + Vector3.UP * 0.8)
        debug_body.linear_velocity = Vector3.ZERO
        debug_body.angular_velocity = Vector3.ZERO
        debug_body.sleeping = false
        for i in range(120):
            await physics_frame

    var telemetry: Dictionary = vehicle.call("get_telemetry")
    if int(telemetry.get("wheel_contacts", 0)) < 4:
        race.queue_free()
        await process_frame
        return {"vehicle": vehicle_id, "passed": false, "reason": "Vehicle did not settle on four wheels."}

    var curve: Curve3D = path.curve
    var route_length := curve.get_baked_length()
    var progress := maxf(float(telemetry.get("route_progress_m", 0.0)), curve.get_closest_offset(path.to_local(vehicle.global_position)))
    var start_progress := progress
    var max_lateral_error := 0.0
    var max_speed := 0.0
    var off_track_frames := 0
    var stalled_frames := 0
    var previous_progress := progress
    var frames := 0
    var max_height_deviation := 0.0

    print("GOLD_VALLEY_FULL_DRIVE_START vehicle=%s progress=%.1f route=%.1f" % [vehicle_id, progress, route_length])

    while frames < MAX_FRAMES_PER_CAR:
        var local_vehicle := path.to_local(vehicle.global_position)
        var closest_offset := curve.get_closest_offset(local_vehicle)
        if closest_offset >= progress - 20.0 and closest_offset <= progress + 60.0:
            progress = maxf(progress, closest_offset)

        var current_speed := float(vehicle.call("get_telemetry").get("speed_kmh", 0.0))
        var lookahead := clampf(LOOKAHEAD_MIN_M + current_speed * 0.18, LOOKAHEAD_MIN_M, LOOKAHEAD_MAX_M)
        var target_offset := minf(progress + lookahead, route_length)
        var target_local_curve := curve.sample_baked(target_offset)
        var target_global := path.to_global(target_local_curve)
        var target_vehicle_local := vehicle.to_local(target_global)
        var lookahead_distance := maxf(Vector2(target_vehicle_local.x, target_vehicle_local.z).length(), 1.0)
        var alpha := atan2(target_vehicle_local.x, -target_vehicle_local.z)
        var curvature := 2.0 * sin(alpha) / lookahead_distance
        var steer_angle := atan(WHEELBASE_M * curvature)
        var steering := clampf(steer_angle / MAX_STEER_ANGLE_RAD, -1.0, 1.0)

        var p0 := curve.sample_baked(minf(progress + 5.0, route_length))
        var p1 := curve.sample_baked(minf(progress + 25.0, route_length))
        var p2 := curve.sample_baked(minf(progress + 45.0, route_length))
        var v1 := Vector2(p1.x - p0.x, p1.z - p0.z).normalized()
        var v2 := Vector2(p2.x - p1.x, p2.z - p1.z).normalized()
        var turn_cross := v1.x * v2.y - v1.y * v2.x
        var turn_angle := absf(atan2(turn_cross, v1.dot(v2)))
        var target_speed := clampf(TARGET_SPEED_MAX_KMH - turn_angle * 20.0, TARGET_SPEED_MIN_KMH, TARGET_SPEED_MAX_KMH)

        var speed_error := target_speed - current_speed
        var throttle := clampf(speed_error / 18.0, 0.0, 1.0)
        var brake := clampf(-speed_error / 14.0, 0.0, 1.0)
        vehicle.call("set_controls", throttle, brake, steering, 0.0)

        var nearest_global := path.to_global(curve.sample_baked(progress))
        var lateral_error := Vector2(
            vehicle.global_position.x - nearest_global.x,
            vehicle.global_position.z - nearest_global.z
        ).length()
        max_lateral_error = maxf(max_lateral_error, lateral_error)
        max_speed = maxf(max_speed, current_speed)
        var height_deviation := absf(vehicle.global_position.y - nearest_global.y)
        max_height_deviation = maxf(max_height_deviation, height_deviation)

        if lateral_error > 12.0:
            off_track_frames += 1
        else:
            off_track_frames = 0
        if progress - previous_progress < 0.1:
            stalled_frames += 1
        else:
            stalled_frames = 0
        previous_progress = progress

        if frames % 600 == 0:
            var progress_telemetry: Dictionary = vehicle.call("get_telemetry")
            print("GOLD_VALLEY_FULL_DRIVE_PROGRESS vehicle=%s progress=%.1f/%.1f speed=%.1f lateral=%.2f height=%.2f wheels=%d rpm=%.0f gear=%s throttle=%.2f brake=%.2f steer=%.2f target=%.1f" % [
                vehicle_id, progress - start_progress, route_length - start_progress,
                current_speed, lateral_error, height_deviation,
                int(progress_telemetry.get("wheel_contacts", 0)),
                float(progress_telemetry.get("engine_rpm", 0.0)),
                str(progress_telemetry.get("gear", "")),
                float(progress_telemetry.get("throttle", 0.0)),
                float(progress_telemetry.get("brake", 0.0)),
                float(progress_telemetry.get("steering", 0.0)),
                target_speed
            ])

        if bool(race.call("is_race_finished")):
            var final_telemetry: Dictionary = vehicle.call("get_telemetry")
            var result := {
                "vehicle": vehicle_id,
                "passed": true,
                "progress_m": snappedf(progress - start_progress, 0.1),
                "route_m": snappedf(route_length - start_progress, 0.1),
                "max_speed_kmh": snappedf(max_speed, 0.1),
                "max_lateral_error_m": snappedf(max_lateral_error, 0.01),
                "max_height_deviation_m": snappedf(max_height_deviation, 0.01),
                "finish_time_s": float(race.call("get_elapsed_race_seconds")),
                "finish_triggered": true,
                "wheel_contacts_at_finish": int(final_telemetry.get("wheel_contacts", 0))
            }
            print("GOLD_VALLEY_FULL_DRIVE_VEHICLE_PASS=%s" % JSON.stringify(result))
            race.queue_free()
            await process_frame
            return result

        if off_track_frames > 180:
            race.queue_free()
            await process_frame
            return {"vehicle": vehicle_id, "passed": false, "reason": "Vehicle stayed more than 12m from centreline for 3 seconds.", "progress_m": snappedf(progress - start_progress, 0.1), "max_lateral_error_m": snappedf(max_lateral_error, 0.01)}
        if stalled_frames > 60 * 30:
            var stuck_telemetry: Dictionary = vehicle.call("get_telemetry")
            var stuck_bodies: Array[String] = []
            for colliding_body in (vehicle as RigidBody3D).get_colliding_bodies():
                stuck_bodies.append(colliding_body.name)
            var wheel_summary: Array[Dictionary] = []
            for wheel_detail in stuck_telemetry.get("wheel_contact_details", []):
                var anchor: Vector3 = wheel_detail.get("anchor_local", Vector3.ZERO)
                wheel_summary.append({
                    "wheel": str(wheel_detail.get("wheel", "")),
                    "contact": bool(wheel_detail.get("contact", false)),
                    "collider": str(wheel_detail.get("collider_name", "")),
                    "anchor_local": [anchor.x, anchor.y, anchor.z]
                })
            var stuck_position := vehicle.global_position
            var stuck_nearest := path.to_global(curve.sample_baked(progress))
            var front_ray_hits: Array[Dictionary] = []
            var physics_world := vehicle.get_world_3d()
            if physics_world != null:
                var space := physics_world.direct_space_state
                var forward := -vehicle.global_transform.basis.z.normalized()
                for ray_height in [-0.2, 0.0, 0.2, 0.5, 0.8, 1.2, 1.5, 2.0]:
                    var ray_from: Vector3 = vehicle.global_position + forward * 1.5 + Vector3.UP * ray_height
                    var ray_to: Vector3 = vehicle.global_position + forward * 8.0 + Vector3.UP * ray_height
                    var ray_query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
                    var ray_hit := space.intersect_ray(ray_query)
                    if not ray_hit.is_empty():
                        var hit_position: Vector3 = ray_hit["position"]
                        var hit_normal: Vector3 = ray_hit["normal"]
                        front_ray_hits.append({
                            "height": ray_height,
                            "distance": snappedf(ray_from.distance_to(hit_position), 0.01),
                            "position": [hit_position.x, hit_position.y, hit_position.z],
                            "normal": [hit_normal.x, hit_normal.y, hit_normal.z],
                            "collider": str(ray_hit["collider"].name)
                        })
            var stuck_result := {
                "vehicle": vehicle_id,
                "passed": false,
                "reason": "Vehicle made no route progress for 30 seconds.",
                "progress_m": snappedf(progress - start_progress, 0.1),
                "max_lateral_error_m": snappedf(max_lateral_error, 0.01),
                "position": [stuck_position.x, stuck_position.y, stuck_position.z],
                "nearest_road": [stuck_nearest.x, stuck_nearest.y, stuck_nearest.z],
                "height_deviation_m": snappedf(absf(stuck_position.y - stuck_nearest.y), 0.01),
                "wheel_contacts": int(stuck_telemetry.get("wheel_contacts", 0)),
                "engine_rpm": float(stuck_telemetry.get("engine_rpm", 0.0)),
                "gear": str(stuck_telemetry.get("gear", "")),
                "throttle": float(stuck_telemetry.get("throttle", 0.0)),
                "brake": float(stuck_telemetry.get("brake", 0.0)),
                "steering": float(stuck_telemetry.get("steering", 0.0)),
                "slip_angle_deg": float(stuck_telemetry.get("slip_angle_deg", 0.0)),
                "yaw_rate": float(stuck_telemetry.get("yaw_rate", 0.0)),
                "handbrake": float(stuck_telemetry.get("handbrake", 0.0)),
                "reverse_latched": bool(stuck_telemetry.get("reverse_latched", false)),
                "drive_torque_nm": float(stuck_telemetry.get("drive_torque_nm", 0.0)),
                "average_driven_slip_ratio": float(stuck_telemetry.get("average_driven_slip_ratio", 0.0)),
                "traction_control_scale": float(stuck_telemetry.get("traction_control_scale", 0.0)),
                "body_forward": [
                    vehicle.global_transform.basis.xform(Vector3.FORWARD).x,
                    vehicle.global_transform.basis.xform(Vector3.FORWARD).y,
                    vehicle.global_transform.basis.xform(Vector3.FORWARD).z
                ],
                "colliding_bodies": stuck_bodies,
                "front_ray_hits": front_ray_hits,
                "wheel_details": wheel_summary
            }
            print("GOLD_VALLEY_FULL_DRIVE_STUCK_DETAILS=%s" % JSON.stringify(stuck_result))
            race.queue_free()
            await process_frame
            return stuck_result
        if height_deviation > 12.0 and off_track_frames > 60:
            race.queue_free()
            await process_frame
            return {"vehicle": vehicle_id, "passed": false, "reason": "Vehicle left the road and fell away from the route.", "progress_m": snappedf(progress - start_progress, 0.1), "max_height_deviation_m": snappedf(max_height_deviation, 0.01)}

        frames += 1
        await physics_frame

    race.queue_free()
    await process_frame
    return {"vehicle": vehicle_id, "passed": false, "reason": "Full-route drive timed out.", "progress_m": snappedf(progress - start_progress, 0.1), "max_lateral_error_m": snappedf(max_lateral_error, 0.01)}

func _fail(message: String) -> void:
    push_error(message)
    print("GOLD_VALLEY_FULL_ROUTE_DRIVE_FAIL")
    quit(1)
