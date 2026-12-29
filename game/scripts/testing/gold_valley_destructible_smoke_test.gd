extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    var race_scene := load("res://game/scenes/race.tscn") as PackedScene
    if race_scene == null:
        _failures.append("Race scene could not be loaded.")
        _finish()
        return

    var race := race_scene.instantiate() as Node3D
    race.set("track_scene_path", "res://GoldValleyRun/GoldValleyRaceTrack.tscn")
    root.add_child(race)
    await process_frame
    await physics_frame
    await process_frame

    var props: Array[Node] = []
    var signs: Array[Node] = []
    var fences: Array[Node] = []
    var total_collision_patches := 0

    for node in race.find_children("*", "RigidBody3D", true, false):
        if not node.has_method("receive_vehicle_impact"):
            continue
        var prop := node as RigidBody3D
        props.append(prop)

        if StringName(prop.get("prop_kind")) == &"sign":
            signs.append(prop)
        elif StringName(prop.get("prop_kind")) == &"fence":
            fences.append(prop)

        if not prop.freeze:
            _failures.append("A destructible prop was not initially frozen: " + prop.name)
        if prop.collision_layer != 8 or prop.collision_mask != 5:
            _failures.append("A destructible prop must physically collide with vehicles and the track: " + prop.name)
        if prop.get_node_or_null("ImpactSensor") != null:
            _failures.append("A destructible prop must not depend on an Area3D impact sensor: " + prop.name)

        var visual := prop.get_node_or_null("PropVisual") as MeshInstance3D
        if visual == null or visual.mesh == null:
            _failures.append("A destructible prop has no visual mesh: " + prop.name)
            continue

        var mesh_triangles := _mesh_triangles(visual.mesh)
        if mesh_triangles.is_empty():
            _failures.append("A destructible prop has no readable source triangles: " + prop.name)
            continue

        var physical_shapes: Array[CollisionShape3D] = []
        for child in prop.get_children():
            if child is CollisionShape3D:
                physical_shapes.append(child as CollisionShape3D)
        if physical_shapes.is_empty():
            _failures.append("A destructible prop has no physical collision shapes: " + prop.name)

        for collision in physical_shapes:
            total_collision_patches += 1
            if not collision.shape is ConvexPolygonShape3D:
                _failures.append("A destructible prop is not using convex geometry patches: " + prop.name)
                continue

            var convex := collision.shape as ConvexPolygonShape3D
            var impact_normal: Vector3 = collision.get_meta("impact_normal", Vector3.ZERO)
            if impact_normal.length_squared() < 0.5:
                _failures.append("A physical collision patch has no usable impact normal: " + prop.name)
            if convex.margin > 0.0021:
                _failures.append("A destructible collision has an oversized margin: " + prop.name)

            var points := convex.get_points()
            if points.size() < 4:
                _failures.append("A collision patch has too few points: " + prop.name)
                continue

            var centroid := Vector3.ZERO
            var point_error := false
            for point in points:
                centroid += point
                if _distance_squared_to_mesh(point, mesh_triangles) > 0.0009:
                    point_error = true
                    break
            if point_error:
                _failures.append("Collision vertices do not follow the visible mesh surface: " + prop.name)
            else:
                centroid /= float(points.size())
                if _distance_squared_to_mesh(centroid, mesh_triangles) > 0.0144:
                    _failures.append("A convex collision hull bridges a visible gap: " + prop.name)



    if signs.size() != 157:
        _failures.append("Expected 157 individual signs, found " + str(signs.size()) + ".")
    if fences.size() != 282:
        _failures.append("Expected 282 fence sections, found " + str(fences.size()) + ".")
    if total_collision_patches <= props.size():
        _failures.append("Collision geometry was not split into compact patches: " + str(total_collision_patches))

    for sign_prop in signs:
        if absf(float(sign_prop.get("minimum_impact_speed_mps")) - 2.4) > 0.001:
            _failures.append("Sign impact threshold is not 2.4 m/s: " + sign_prop.name)
        if absf((sign_prop as RigidBody3D).mass - 0.6) > 0.001:
            _failures.append("Sign mass is not 0.6 kg: " + sign_prop.name)

    for fence_prop in fences:
        if absf(float(fence_prop.get("minimum_impact_speed_mps")) - 1.8) > 0.001:
            _failures.append("Fence impact threshold is not 1.8 m/s: " + fence_prop.name)
        if absf((fence_prop as RigidBody3D).mass - 2.0) > 0.001:
            _failures.append("Fence mass is not 2.0 kg: " + fence_prop.name)

    var manager := race.find_child("DestructibleEnvironment", true, false)
    var report: Dictionary = manager.get_meta("build_report", {}) if manager != null else {}
    var expected_removed := int(report.get("source_sign_triangles", 0)) + int(report.get("source_fence_triangles", 0))
    var removed_triangles := int(report.get("collision_triangles_removed", 0))
    var minimum_removed := ceili(float(expected_removed) * 0.8)
    var maximum_removed := ceili(float(expected_removed) * 1.25)
    if expected_removed <= 0 or removed_triangles < minimum_removed or removed_triangles > maximum_removed:
        _failures.append("Static collision filtering did not remove enough target-surface geometry: " + JSON.stringify(report))
    if int(report.get("collision_triangles_unmatched_near_props", 0)) > 0:
        _failures.append("Static collision triangles remain near destructible prop surfaces: " + JSON.stringify(report))
    if int(report.get("collision_patches", 0)) != total_collision_patches:
        _failures.append("Collision patch count does not match the build report: " + JSON.stringify(report))

    var vehicle := race.get_node_or_null("rx7_fd3s") as VehicleController
    if vehicle == null:
        _failures.append("RX-7 vehicle was not spawned in the Gold Valley race.")
    else:
        vehicle.input_enabled = false
        vehicle.set_controls(0.0, 0.0, 0.0, 0.0)
        if (vehicle.collision_mask & 8) == 0:
            _failures.append("RX-7 is not configured to physically collide with destructible props.")

        if signs.size() > 1:
            var tangential_sign := signs[1] as RigidBody3D
            var tangential_shape := _find_horizontal_collision_shape(tangential_sign)
            if tangential_shape == null:
                _failures.append("No horizontal impact sensor patch was available for tangential-touch testing.")
            else:
                var normal: Vector3 = tangential_shape.get_meta("impact_normal", Vector3.ZERO)
                var tangent := Vector3.UP.cross(Vector3(normal.x, 0.0, normal.z)).normalized()
                if tangent.length_squared() < 0.5:
                    tangent = Vector3.FORWARD
                vehicle.linear_velocity = tangent * 8.0
                var tangent_velocity := tangent * 8.0
                tangential_sign.call("receive_vehicle_impact", vehicle, normal, tangent_velocity)
                if not tangential_sign.freeze:
                    _failures.append("A tangential 8 m/s scrape incorrectly activated a road sign.")

        if signs.size() > 5 and fences.size() > 5:
            await _test_vehicle_physical_collision(vehicle, props, signs[4] as RigidBody3D, 8.0)
            await _test_vehicle_physical_collision(vehicle, props, fences[4] as RigidBody3D, 8.0)
            vehicle.collision_layer = 0

            var challenger := VehicleFactory.create_vehicle(&"challenger_concept", false)
            if challenger == null:
                _failures.append("Challenger could not be instantiated for destructible-impact testing.")
            else:
                race.add_child(challenger)
                await process_frame
                await physics_frame
                challenger.input_enabled = false
                challenger.set_controls(0.0, 0.0, 0.0, 0.0)
                await _test_vehicle_physical_collision(challenger, props, signs[5] as RigidBody3D, 8.0)
                await _test_vehicle_physical_collision(challenger, props, fences[5] as RigidBody3D, 8.0)

    race.queue_free()
    await process_frame
    await physics_frame

    if _failures.is_empty():
        print("GOLD_VALLEY_DESTRUCTIBLE_SMOKE_TEST_PASS signs=" + str(signs.size()) + " fence_sections=" + str(fences.size()) + " collision_patches=" + str(total_collision_patches))
        quit(0)
    else:
        _finish()


func _test_vehicle_physical_collision(
    vehicle: VehicleController,
    props: Array[Node],
    prop: RigidBody3D,
    impact_speed: float
) -> void:
    if vehicle == null or prop == null:
        _failures.append("Vehicle physical collision test received a missing vehicle or prop.")
        return

    var selected_shape := _find_horizontal_collision_shape(prop)
    if selected_shape == null:
        _failures.append("Vehicle physical collision test found no horizontal collision patch: " + prop.name)
        return

    var direction: Vector3 = selected_shape.get_meta("impact_normal", Vector3.ZERO)
    direction = Vector3(direction.x, 0.0, direction.z).normalized()
    if direction.length_squared() < 0.5:
        _failures.append("Vehicle physical collision test found an invalid impact normal: " + prop.name)
        return

    var points := (selected_shape.shape as ConvexPolygonShape3D).get_points()
    if points.is_empty():
        _failures.append("Vehicle physical collision test selected an empty shape: " + prop.name)
        return

    var local_center := Vector3.ZERO
    for point in points:
        local_center += point
    local_center /= float(points.size())
    var target_center := prop.global_transform * (selected_shape.position + local_center)

    for other in props:
        if other != prop:
            (other as RigidBody3D).collision_layer = 0
    prop.collision_layer = 8
    prop.collision_mask = 5

    vehicle.collision_layer = 4
    vehicle.collision_mask = 8
    vehicle.gravity_scale = 0.0
    vehicle.linear_damp = 0.0
    vehicle.angular_damp = 0.0
    vehicle.input_enabled = false
    vehicle.set_controls(1.0, 0.0, 0.0, 0.0)

    var chassis := vehicle.get_node_or_null("ChassisCollision") as CollisionShape3D
    var chassis_offset := chassis.position if chassis != null else Vector3.ZERO
    var basis := Basis.looking_at(-direction, Vector3.UP)
    var start := target_center + direction * 1.5 - basis * chassis_offset

    vehicle.freeze = true
    vehicle.global_transform = Transform3D(basis, start)
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.freeze = false
    vehicle.linear_velocity = -direction * impact_speed
    vehicle.last_significant_velocity = -direction * impact_speed
    vehicle.last_significant_velocity_age = 0.0
    vehicle.sleeping = false

    for _frame in range(16):
        await physics_frame
        if not prop.freeze:
            break

    if prop.freeze:
        var contacts: Array[String] = []
        for body in vehicle.get_colliding_bodies():
            contacts.append(body.name)
        _failures.append(
            "Actual vehicle did not activate " + prop.name
            + "; pre_collision_velocity=" + str(vehicle.last_significant_velocity)
            + "; vehicle_velocity=" + str(vehicle.linear_velocity)
            + "; contacts=" + str(contacts)
            + "; prop_callbacks=" + str(prop.impact_callback_count)
            + "; impact_speed=" + str(prop.last_impact_speed_mps)
            + "; impact_normal=" + str(prop.last_impact_normal)
            + "; impact_velocity=" + str(prop.last_impact_velocity)
        )
    else:
        if prop.linear_velocity.length() < 0.5:
            _failures.append("Actual vehicle collision did not launch " + prop.name)
        var remaining_speed := absf(vehicle.linear_velocity.dot(-direction))
        if remaining_speed < impact_speed * 0.6:
            _failures.append("Actual vehicle lost too much speed hitting " + prop.name + ": " + str(remaining_speed))


func _find_horizontal_collision_shape(prop: RigidBody3D) -> CollisionShape3D:
    for child in prop.get_children():
        if not child is CollisionShape3D:
            continue
        var collision := child as CollisionShape3D
        var normal: Vector3 = collision.get_meta("impact_normal", Vector3.ZERO)
        if Vector3(normal.x, 0.0, normal.z).length_squared() > 0.5:
            return collision
    return null


func _mesh_triangles(mesh: Mesh) -> Array[PackedVector3Array]:
    var output: Array[PackedVector3Array] = []
    for surface_index in range(mesh.get_surface_count()):
        var arrays := mesh.surface_get_arrays(surface_index)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var indices_variant: Variant = arrays[Mesh.ARRAY_INDEX]
        var indices := PackedInt32Array()
        if indices_variant is PackedInt32Array:
            indices = indices_variant
        if indices.is_empty():
            for index in range(0, vertices.size() - 2, 3):
                output.append(PackedVector3Array([vertices[index], vertices[index + 1], vertices[index + 2]]))
        else:
            for index in range(0, indices.size() - 2, 3):
                output.append(PackedVector3Array([
                    vertices[indices[index]],
                    vertices[indices[index + 1]],
                    vertices[indices[index + 2]],
                ]))
    return output


func _distance_squared_to_mesh(point: Vector3, triangles: Array[PackedVector3Array]) -> float:
    var best := INF
    for triangle in triangles:
        best = minf(best, _distance_squared_to_triangle(point, triangle[0], triangle[1], triangle[2]))
        if best <= 0.000001:
            return best
    return best


func _distance_squared_to_triangle(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
    var ab := b - a
    var ac := c - a
    var normal := ab.cross(ac)
    var normal_length_squared := normal.length_squared()
    if normal_length_squared < 0.0000001:
        return minf(
            _distance_squared_to_segment(point, a, b),
            minf(_distance_squared_to_segment(point, b, c), _distance_squared_to_segment(point, c, a))
        )

    var projected := point - normal * (normal.dot(point - a) / normal_length_squared)
    var v0 := ab
    var v1 := ac
    var v2 := projected - a
    var dot00 := v0.dot(v0)
    var dot01 := v0.dot(v1)
    var dot02 := v0.dot(v2)
    var dot11 := v1.dot(v1)
    var dot12 := v1.dot(v2)
    var denominator := dot00 * dot11 - dot01 * dot01
    if absf(denominator) > 0.0000001:
        var u := (dot11 * dot02 - dot01 * dot12) / denominator
        var v := (dot00 * dot12 - dot01 * dot02) / denominator
        if u >= 0.0 and v >= 0.0 and u + v <= 1.0:
            return point.distance_squared_to(projected)

    return minf(
        _distance_squared_to_segment(point, a, b),
        minf(_distance_squared_to_segment(point, b, c), _distance_squared_to_segment(point, c, a))
    )


func _distance_squared_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
    var segment := b - a
    var length_squared := segment.length_squared()
    if length_squared < 0.0000001:
        return point.distance_squared_to(a)
    var t := clampf((point - a).dot(segment) / length_squared, 0.0, 1.0)
    return point.distance_squared_to(a + segment * t)


func _finish() -> void:
    for failure in _failures:
        push_error(failure)
    quit(1)
