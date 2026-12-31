extends RefCounted

static func get_ground_height(
    space_state: PhysicsDirectSpaceState3D,
    body_transform: Transform3D,
    body_rid: RID,
    config: VehicleConfig,
    vertical_speed: float
) -> float:
    if vertical_speed > 1.5:
        return NAN

    var origin := body_transform.origin
    var query := PhysicsRayQueryParameters3D.create(
        origin + Vector3.UP * 1.25,
        origin - Vector3.UP * config.ground_probe_distance_m,
        config.ground_collision_mask,
        [body_rid]
    )
    query.hit_back_faces = true
    var hit := space_state.intersect_ray(query)
    if hit.is_empty():
        return NAN
    return float((hit["position"] as Vector3).y) + config.ride_height_m


static func update_visual(
    model_root: Node3D,
    config: VehicleConfig,
    steering: float,
    speed_mps: float,
    throttle: float,
    brake: float,
    delta: float,
    visual_state: Vector2
) -> Vector2:
    if model_root == null:
        return visual_state

    var speed_factor := clampf(absf(speed_mps) / 35.0, 0.0, 1.0)
    var target_roll := -steering * deg_to_rad(config.visual_roll_degrees) * speed_factor
    var target_pitch := (brake - throttle) * deg_to_rad(config.visual_pitch_degrees)
    var response := clampf(delta * config.visual_suspension_response, 0.0, 1.0)

    visual_state.x = lerpf(visual_state.x, target_roll, response)
    visual_state.y = lerpf(visual_state.y, target_pitch, response)
    model_root.position = config.model_offset
    model_root.rotation = Vector3(visual_state.y, config.model_yaw_offset, visual_state.x)
    return visual_state
