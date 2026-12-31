extends RefCounted

static func update_ground(
    space_state: PhysicsDirectSpaceState3D,
    body_transform: Transform3D,
    body_rid: RID,
    config: VehicleConfig,
    vertical_speed: float,
    delta: float
) -> Dictionary:
    var origin := body_transform.origin
    var query := PhysicsRayQueryParameters3D.create(
        origin + Vector3.UP * 1.25,
        origin - Vector3.UP * config.ground_probe_distance_m,
        config.ground_collision_mask,
        [body_rid]
    )
    query.hit_back_faces = true
    var hit := space_state.intersect_ray(query)
    if hit.is_empty() or vertical_speed > config.airborne_follow_limit_mps:
        return {"grounded": false, "height_y": origin.y, "vertical_speed": vertical_speed}

    var target_y := float((hit["position"] as Vector3).y) + config.ride_height_m
    var corrected_y := move_toward(origin.y, target_y, config.suspension_height_follow_speed_mps * delta)
    var corrected_speed := (corrected_y - origin.y) / maxf(delta, 0.0001)
    return {"grounded": true, "height_y": corrected_y, "vertical_speed": corrected_speed}


static func update_visual(
    model_root: Node3D,
    config: VehicleConfig,
    steering: float,
    speed_mps: float,
    throttle: float,
    brake: float,
    delta: float,
    visual_state: Dictionary
) -> Dictionary:
    if model_root == null:
        return visual_state

    var speed_factor := clampf(absf(speed_mps) / 35.0, 0.0, 1.0)
    var target_roll := -steering * deg_to_rad(config.visual_roll_degrees) * speed_factor
    var target_pitch := (brake - throttle) * deg_to_rad(config.visual_pitch_degrees)
    var response := clampf(delta * config.visual_suspension_response, 0.0, 1.0)

    var roll := lerpf(float(visual_state.get("roll", 0.0)), target_roll, response)
    var pitch := lerpf(float(visual_state.get("pitch", 0.0)), target_pitch, response)
    visual_state["roll"] = roll
    visual_state["pitch"] = pitch

    model_root.position = config.model_offset
    model_root.rotation = Vector3(pitch, config.model_yaw_offset, roll)
    return visual_state
