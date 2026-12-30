class_name VehicleSuspension
extends RefCounted

const SUSPENSION_QUERY_MARGIN_M: float = 0.15

var wheel_queries: Array[PhysicsRayQueryParameters3D] = []
var _ride_height_initialized: bool = false


func reset() -> void:
    wheel_queries.clear()
    _ride_height_initialized = false


func add_wheel_query(body: RigidBody3D, config: VehicleConfig) -> void:
    var query := PhysicsRayQueryParameters3D.create(
        Vector3.ZERO,
        Vector3.DOWN,
        config.wheel_query_collision_mask,
        [body.get_rid()]
    )
    query.hit_back_faces = true
    wheel_queries.append(query)


func update(
    state: PhysicsDirectBodyState3D,
    body: RigidBody3D,
    config: VehicleConfig,
    wheel_states: Array[Dictionary],
    steering_angle_rad: float
) -> float:
    if wheel_states.size() != 4 or wheel_queries.size() != 4:
        return 0.0
    var dt := state.step
    var body_basis := state.transform.basis.orthonormalized()
    var up := body_basis.y.normalized()
    var forward := -body_basis.z.normalized()
    var right := body_basis.x.normalized()
    var steer_angle := steering_angle_rad
        var space_state := body.get_world_3d().direct_space_state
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
    
    
    return driven_omega_sum / maxf(float(driven_wheel_count), 1.0)
