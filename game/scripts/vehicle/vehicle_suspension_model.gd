class_name VehicleSuspensionModel
extends RefCounted

const QUERY_MARGIN_M := 0.18
var _queries: Array[PhysicsRayQueryParameters3D] = []

func initialize(body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary]) -> void:
    _queries.clear()
    for _wheel in wheel_states:
        var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, config.wheel_query_collision_mask, [body.get_rid()])
        query.hit_back_faces = true
        _queries.append(query)

func update(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, wheel_states: Array[Dictionary], steering_angle_rad: float) -> void:
    if wheel_states.size() != 4 or _queries.size() != 4:
        return
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var space := body.get_world_3d().direct_space_state
    for index in range(4):
        var wheel: Dictionary = wheel_states[index]
        var anchor: Vector3 = wheel.get("anchor_local", Vector3.ZERO)
        var mount_world := state.transform * (anchor + Vector3.UP * config.suspension_rest_length)
        var ray_length := config.suspension_rest_length + config.suspension_rebound_travel_m + config.wheel_radius + QUERY_MARGIN_M
        var query := _queries[index]
        query.from = mount_world
        query.to = mount_world - up * ray_length
        var hit := space.intersect_ray(query)
        wheel["contact"] = not hit.is_empty()
        wheel["normal_load"] = 0.0
        wheel["suspension_force"] = 0.0
        wheel["compression"] = 0.0
        wheel["contact_point"] = Vector3.ZERO
        wheel["contact_normal"] = up
        wheel["collider"] = null
        wheel["longitudinal_speed"] = 0.0
        wheel["lateral_speed"] = 0.0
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
        if bool(wheel.get("suspension_velocity_initialized", false)) and state.step > 0.0:
            var raw_velocity := (raw_compression - float(wheel.get("previous_raw_compression", raw_compression))) / state.step
            compression_velocity = lerpf(float(wheel.get("suspension_compression_velocity", 0.0)), raw_velocity, clampf(state.step / (0.025 + state.step), 0.0, 1.0))
        var spring_force := config.suspension_spring_stiffness_n_m * maxf(compression, 0.0)
        var damper_force := config.suspension_damping_n_s_m * compression_velocity
        var max_force := config.mass_kg * PhysicsRuntimeConfig.gravity_mps2 * config.suspension_force_limit_multiplier / 2.0
        var support_force := clampf(spring_force + damper_force, 0.0, max_force)
        if support_force > 0.1:
            state.apply_force(normal * support_force, mount_world - state.transform.origin)
        var wheel_forward := forward
        if bool(wheel.get("is_front", false)):
            wheel_forward = forward.rotated(up, steering_angle_rad)
        wheel_forward = wheel_forward.slide(normal).normalized()
        if wheel_forward.length_squared() < 0.5:
            wheel_forward = forward
        var wheel_right := wheel_forward.cross(normal).normalized()
        var offset := point - state.transform.origin
        var contact_velocity := state.linear_velocity + state.angular_velocity.cross(offset)
        var alignment := maxf(normal.dot(up), 0.15)
        var collider := hit.get("collider") as Node
        var friction := 1.0
        if collider != null and collider.has_meta("surface_friction"):
            friction = clampf(float(collider.get_meta("surface_friction")), 0.05, 2.0)
        wheel["normal_load"] = support_force * alignment
        wheel["suspension_force"] = support_force
        wheel["compression"] = compression
        wheel["previous_raw_compression"] = raw_compression
        wheel["suspension_compression_velocity"] = compression_velocity
        wheel["suspension_velocity_initialized"] = true
        wheel["contact_point"] = point
        wheel["contact_normal"] = normal
        wheel["collider"] = collider
        wheel["contact_offset"] = offset
        wheel["wheel_forward"] = wheel_forward
        wheel["wheel_right"] = wheel_right
        wheel["longitudinal_speed"] = contact_velocity.dot(wheel_forward)
        wheel["lateral_speed"] = contact_velocity.dot(wheel_right)
        wheel["surface_friction"] = friction
        wheel["visual_center_world"] = point + normal * config.wheel_radius
        wheel_states[index] = wheel
