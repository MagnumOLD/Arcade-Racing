class_name ArcadeRoadContact
extends RefCounted

const QUERY_MARGIN_M := 0.18

var wheel_queries: Array[PhysicsRayQueryParameters3D] = []

func reset() -> void:
    wheel_queries.clear()

func add_wheel_query(body: RigidBody3D, config: VehicleConfig) -> void:
    var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, config.wheel_query_collision_mask, [body.get_rid()])
    query.hit_back_faces = true
    wheel_queries.append(query)

func update(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary], steer_angle_rad: float) -> void:
    if wheel_states.size() != 4 or wheel_queries.size() != 4:
        return
    var dt := state.step
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var space := body.get_world_3d().direct_space_state
    for index in range(4):
        var wheel: Dictionary = wheel_states[index]
        var anchor_local: Vector3 = wheel["anchor_local"]
        var mount_local := anchor_local + Vector3.UP * config.suspension_rest_length
        var mount_world: Vector3 = state.transform * mount_local
        var ray_length := config.suspension_rest_length + config.suspension_rebound_travel_m + config.wheel_radius + QUERY_MARGIN_M
        var query := wheel_queries[index]
        query.from = mount_world
        query.to = mount_world - up * ray_length
        var hit := space.intersect_ray(query)

        wheel["contact"] = not hit.is_empty()
        wheel["normal_load"] = 0.0
        wheel["suspension_force"] = 0.0
        wheel["compression"] = 0.0
        wheel["raw_compression"] = 0.0
        wheel["road_height_m"] = 0.0
        wheel["contact_point"] = Vector3.ZERO
        wheel["contact_normal"] = up
        wheel["collider"] = null
        wheel["contact_offset"] = Vector3.ZERO
        wheel["longitudinal_speed"] = 0.0
        wheel["lateral_speed"] = 0.0
        wheel["wheel_forward"] = forward
        wheel["wheel_right"] = basis.x.normalized()
        wheel["surface_friction"] = 1.0

        if hit.is_empty():
            wheel["suspension_velocity_initialized"] = false
            wheel["visual_center_world"] = mount_world - up * (config.suspension_rest_length + config.suspension_rebound_travel_m)
            wheel_states[index] = wheel
            continue

        var point: Vector3 = hit["position"]
        var normal: Vector3 = (hit["normal"] as Vector3).normalized()
        var suspension_length := mount_world.distance_to(point) - config.wheel_radius
        var raw_compression := config.suspension_rest_length - suspension_length
        var compression := clampf(raw_compression, -config.suspension_rebound_travel_m, config.suspension_compression_travel_m)
        var compression_velocity := 0.0
        if bool(wheel["suspension_velocity_initialized"]) and dt > 0.0:
            var raw_velocity := (raw_compression - float(wheel["previous_raw_compression"])) / dt
            compression_velocity = lerpf(float(wheel["suspension_compression_velocity"]), raw_velocity, clampf(dt / (0.025 + dt), 0.0, 1.0))
        var spring_force := config.suspension_spring_stiffness_n_m * maxf(compression, 0.0)
        var damper_force := config.suspension_damping_n_s_m * compression_velocity
        var force_limit := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * config.suspension_force_limit_multiplier / 4.0
        var support_force := clampf(spring_force + damper_force, 0.0, force_limit)
        if support_force > 0.1:
            state.apply_force(up * support_force, mount_world - state.transform.origin)

        var wheel_forward := forward
        if bool(wheel["is_front"]):
            wheel_forward = forward.rotated(up, steer_angle_rad)
        wheel_forward = wheel_forward.slide(normal).normalized()
        if wheel_forward.length_squared() < 0.5:
            wheel_forward = forward
        var wheel_right := wheel_forward.cross(normal).normalized()
        var contact_offset := point - state.transform.origin
        var contact_velocity := state.linear_velocity + state.angular_velocity.cross(contact_offset)
        var alignment := maxf(normal.dot(up), 0.2)

        wheel["normal_load"] = support_force * alignment
        wheel["suspension_force"] = support_force
        wheel["compression"] = compression
        wheel["raw_compression"] = raw_compression
        wheel["previous_raw_compression"] = raw_compression
        wheel["suspension_compression_velocity"] = compression_velocity
        wheel["suspension_velocity_initialized"] = true
        wheel["road_height_m"] = point.y
        wheel["contact_point"] = point
        wheel["contact_normal"] = normal
        wheel["collider"] = hit.get("collider", null)
        wheel["contact_offset"] = contact_offset
        wheel["wheel_forward"] = wheel_forward
        wheel["wheel_right"] = wheel_right
        wheel["longitudinal_speed"] = contact_velocity.dot(wheel_forward)
        wheel["lateral_speed"] = contact_velocity.dot(wheel_right)
        wheel["visual_center_world"] = point + normal * config.wheel_radius
        wheel_states[index] = wheel
