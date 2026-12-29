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
        if prop.collision_layer != 0 or prop.collision_mask != 1:
            _failures.append("A physical prop body must stay outside vehicle layers and collide only with the track: " + prop.name)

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

        var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
        if sensor == null:
            _failures.append("A destructible prop has no impact sensor: " + prop.name)
        else:
            if sensor.collision_layer != 8 or sensor.collision_mask != 4 or not sensor.monitoring:
                _failures.append("A destructible impact sensor has incorrect layers or monitoring: " + prop.name)
            var sensor_shapes := sensor.find_children("*", "CollisionShape3D", false, false)
            if sensor_shapes.size() != physical_shapes.size():
                _failures.append("Impact sensor and physical collision patch counts differ: " + prop.name)
            for sensor_shape_node in sensor_shapes:
                var sensor_shape := sensor_shape_node as CollisionShape3D
                var normal: Vector3 = sensor_shape.get_meta("impact_normal", Vector3.ZERO)
                if normal.length_squared() < 0.5:
                    _failures.append("An impact sensor patch has no usable surface normal: " + prop.name)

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
        if absf(float(fence_prop.get("minimum_impact_speed_mps")) - 2.0) > 0.001:
            _failures.append("Fence impact threshold is not 2.0 m/s: " + fence_prop.name)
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
            _failures.append("RX-7 is not configured to detect destructible impact areas.")

        if signs.size() > 1:
            var tangential_sign := signs[1] as RigidBody3D
            var tangential_shape := _find_horizontal_sensor_shape(tangential_sign)
            if tangential_shape == null:
                _failures.append("No horizontal impact sensor patch was available for tangential-touch testing.")
            else:
                var normal: Vector3 = tangential_shape.get_meta("impact_normal", Vector3.ZERO)
                var tangent := Vector3.UP.cross(Vector3(normal.x, 0.0, normal.z)).normalized()
                if tangent.length_squared() < 0.5:
                    tangent = Vector3.FORWARD
                vehicle.linear_velocity = tangent * 8.0
                tangential_sign.call("receive_vehicle_impact", vehicle, normal)
                if not tangential_sign.freeze:
                    _failures.append("A tangential 8 m/s scrape incorrectly activated a road sign.")

        if signs.size() > 0 and fences.size() > 0:
            await _test_physical_impact(vehicle, props, signs[0] as RigidBody3D, 8.0)
            await _test_physical_impact(vehicle, props, fences[0] as RigidBody3D, 8.0)

            var challenger := VehicleFactory.create_vehicle(&"challenger_concept", false)
            if challenger == null:
                _failures.append("Challenger could not be instantiated for destructible-impact testing.")
            else:
                race.add_child(challenger)
                await process_frame
                await physics_frame
                challenger.input_enabled = false
                challenger.set_controls(0.0, 0.0, 0.0, 0.0)
                await _test_physical_impact(challenger, props, signs[2] as RigidBody3D, 8.0)
                await _test_physical_impact(challenger, props, fences[1] as RigidBody3D, 8.0)
                await _test_vehicle_physical_collision(challenger, props, signs[5] as RigidBody3D, 8.0)
                await _test_vehicle_physical_collision(challenger, props, fences[5] as RigidBody3D, 8.0)
                await _test_nonblocking_probe(props, fences[2] as RigidBody3D, 8.0)
                await _test_physical_collision_probe(signs[3] as RigidBody3D, 8.0)
                await _test_physical_collision_probe(fences[3] as RigidBody3D, 8.0)
                await _test_vehicle_physical_collision(vehicle, props, signs[4] as RigidBody3D, 8.0)
                await _test_vehicle_physical_collision(vehicle, props, fences[4] as RigidBody3D, 8.0)

    race.queue_free()
    await process_frame
    await physics_frame

    if _failures.is_empty():
        print("GOLD_VALLEY_DESTRUCTIBLE_SMOKE_TEST_PASS signs=" + str(signs.size()) + " fence_sections=" + str(fences.size()) + " collision_patches=" + str(total_collision_patches))
        quit(0)
    else:
        _finish()


func _test_physical_impact(
    vehicle: VehicleController,
    props: Array[Node],
    prop: RigidBody3D,
    impact_speed: float
) -> void:
    if prop == null:
        _failures.append("Physical impact test received a missing prop.")
        return

    var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
    var selected_shape := _find_horizontal_sensor_shape(prop)
    if sensor == null or selected_shape == null:
        _failures.append("Physical impact test could not find a horizontal sensor patch: " + prop.name)
        return

    for other in props:
        var other_sensor := other.get_node_or_null("ImpactSensor") as Area3D
        if other_sensor != null:
            other_sensor.monitoring = false

    for child in sensor.get_children():
        if child is CollisionShape3D:
            (child as CollisionShape3D).disabled = child != selected_shape
    selected_shape.disabled = false
    sensor.monitoring = false

    var normal: Vector3 = selected_shape.get_meta("impact_normal", Vector3.ZERO)
    var direction := Vector3(normal.x, 0.0, normal.z).normalized()
    if direction.length_squared() < 0.5:
        _failures.append("Selected impact sensor has no horizontal normal: " + prop.name)
        return

    var shape_center := Vector3.ZERO
    var shape_points := (selected_shape.shape as ConvexPolygonShape3D).get_points()
    for point in shape_points:
        shape_center += point
    if not shape_points.is_empty():
        shape_center /= float(shape_points.size())

    var basis := Basis.looking_at(-direction, Vector3.UP)
    var chassis := vehicle.get_node_or_null("ChassisCollision") as CollisionShape3D
    var chassis_offset := chassis.position if chassis != null else Vector3.ZERO
    var target_center := prop.global_transform * shape_center
    var start := target_center + direction * 0.1 - basis * chassis_offset

    vehicle.freeze = true
    vehicle.global_transform = Transform3D(basis, start)
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.freeze = false
    vehicle.linear_velocity = -direction * impact_speed
    vehicle.sleeping = false
    sensor.monitoring = true

    for _frame in range(6):
        await physics_frame
        if not prop.freeze:
            break

    if prop.freeze:
        var overlaps := sensor.get_overlapping_bodies()
        _failures.append(
            "The Area3D sensor did not activate " + prop.name
            + "; vehicle_overlapping=" + str(overlaps.has(vehicle))
            + "; overlap_count=" + str(overlaps.size())
        )
        sensor.monitoring = false
        return

    if prop.linear_velocity.length() < 0.5:
        _failures.append("A direct vehicle hit did not launch the prop: " + prop.name)



func _test_nonblocking_probe(props: Array[Node], prop: RigidBody3D, impact_speed: float) -> void:
    if prop == null:
        _failures.append("Non-blocking probe test received a missing prop.")
        return

    var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
    var selected_shape := _find_horizontal_sensor_shape(prop)
    if sensor == null or selected_shape == null:
        _failures.append("Non-blocking probe could not find a horizontal impact sensor patch: " + prop.name)
        return

    for other in props:
        var other_sensor := other.get_node_or_null("ImpactSensor") as Area3D
        if other_sensor != null:
            other_sensor.monitoring = false
    for child in sensor.get_children():
        if child is CollisionShape3D:
            (child as CollisionShape3D).disabled = child != selected_shape
    selected_shape.disabled = false
    sensor.monitoring = false

    var normal: Vector3 = selected_shape.get_meta("impact_normal", Vector3.ZERO)
    var direction := Vector3(normal.x, 0.0, normal.z).normalized()
    if direction.length_squared() < 0.5:
        _failures.append("Non-blocking probe sensor has no horizontal normal: " + prop.name)
        return

    var shape_center := Vector3.ZERO
    var shape_points := (selected_shape.shape as ConvexPolygonShape3D).get_points()
    for point in shape_points:
        shape_center += point
    if not shape_points.is_empty():
        shape_center /= float(shape_points.size())

    var probe := RigidBody3D.new()
    probe.name = "DestructibleImpactProbe"
    probe.mass = 1000.0
    probe.gravity_scale = 0.0
    probe.linear_damp = 0.0
    probe.angular_damp = 0.0
    probe.collision_layer = 4
    probe.collision_mask = 0
    probe.continuous_cd = true
    var probe_shape := CollisionShape3D.new()
    var box_shape := BoxShape3D.new()
    box_shape.size = Vector3(1.8, 1.2, 3.8)
    probe_shape.shape = box_shape
    probe.add_child(probe_shape)
    prop.get_parent().add_child(probe)

    var basis := Basis.looking_at(-direction, Vector3.UP)
    var target_center := prop.global_transform * shape_center
    probe.global_transform = Transform3D(basis, target_center + direction * 0.1)
    probe.linear_velocity = -direction * impact_speed
    sensor.monitoring = true

    for _frame in range(4):
        await physics_frame
        if not prop.freeze:
            break

    if prop.freeze:
        var overlaps := sensor.get_overlapping_bodies()
        _failures.append(
            "Non-blocking probe did not activate " + prop.name
            + "; overlapping=" + str(overlaps.has(probe))
        )
    else:
        var remaining_speed := absf(probe.linear_velocity.dot(-direction))
        if remaining_speed < impact_speed * 0.9:
            _failures.append("A destructible prop physically slowed the probe: " + str(remaining_speed))
        if prop.linear_velocity.length() < 0.5:
            _failures.append("Non-blocking probe did not launch the prop: " + prop.name)

    probe.queue_free()
    await process_frame



func _test_physical_collision_probe(prop: RigidBody3D, impact_speed: float) -> void:
    if prop == null:
        _failures.append("Physical collision probe received a missing prop.")
        return

    var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
    if sensor == null:
        _failures.append("Physical collision probe could not find the sensor geometry: " + prop.name)
        return

    var sensor_shapes := sensor.find_children("*", "CollisionShape3D", false, false)
    var physical_shapes: Array[CollisionShape3D] = []
    for child in prop.get_children():
        if child is CollisionShape3D:
            physical_shapes.append(child as CollisionShape3D)
    if sensor_shapes.size() != physical_shapes.size():
        _failures.append("Physical collision probe found mismatched physical and sensor shapes: " + prop.name)
        return

    var selected_index := -1
    var normal := Vector3.ZERO
    for index in range(sensor_shapes.size()):
        var sensor_shape := sensor_shapes[index] as CollisionShape3D
        var candidate: Vector3 = sensor_shape.get_meta("impact_normal", Vector3.ZERO)
        candidate = Vector3(candidate.x, 0.0, candidate.z).normalized()
        if candidate.length_squared() > 0.5:
            selected_index = index
            normal = candidate
            break
    if selected_index < 0:
        _failures.append("Physical collision probe found no horizontal collision patch: " + prop.name)
        return

    var physical_shape := physical_shapes[selected_index]
    if not physical_shape.shape is ConvexPolygonShape3D:
        _failures.append("Physical collision probe selected a non-convex shape: " + prop.name)
        return
    var points := (physical_shape.shape as ConvexPolygonShape3D).get_points()
    if points.is_empty():
        _failures.append("Physical collision probe selected an empty shape: " + prop.name)
        return

    var local_center := Vector3.ZERO
    for point in points:
        local_center += point
    local_center /= float(points.size())
    var target_center := prop.global_transform * (physical_shape.position + local_center)
    var direction := normal.normalized()

    sensor.monitoring = false
    prop.collision_layer = 8
    prop.collision_mask = 5

    var probe := RigidBody3D.new()
    probe.name = "PhysicalDestructibleCollisionProbe"
    probe.mass = 1000.0
    probe.gravity_scale = 0.0
    probe.linear_damp = 0.0
    probe.angular_damp = 0.0
    probe.collision_layer = 4
    probe.collision_mask = 8
    probe.continuous_cd = true
    probe.contact_monitor = true
    probe.max_contacts_reported = 8
    var probe_shape := CollisionShape3D.new()
    var sphere_shape := SphereShape3D.new()
    sphere_shape.radius = 0.4
    probe_shape.shape = sphere_shape
    probe.add_child(probe_shape)
    probe.body_entered.connect(func(body: Node3D) -> void:
        if body == prop:
            prop.receive_vehicle_impact(probe, direction)
    )
    prop.get_parent().add_child(probe)

    probe.global_position = target_center + direction * 0.8
    probe.linear_velocity = -direction * impact_speed
    probe.sleeping = false

    for _frame in range(12):
        await physics_frame
        if not prop.freeze:
            break

    if prop.freeze:
        var contacts: Array[String] = []
        for body in probe.get_colliding_bodies():
            contacts.append(body.name)
        _failures.append(
            "A physical body collision did not activate " + prop.name
            + "; probe_velocity=" + str(probe.linear_velocity)
            + "; contacts=" + str(contacts)
            + "; prop_layer=" + str(prop.collision_layer)
            + "; probe_mask=" + str(probe.collision_mask)
        )
    elif prop.linear_velocity.length() < 0.5:
        _failures.append("A physical body collision did not launch " + prop.name)

    probe.queue_free()
    await process_frame



func _test_vehicle_physical_collision(
    vehicle: VehicleController,
    props: Array[Node],
    prop: RigidBody3D,
    impact_speed: float
) -> void:
    if vehicle == null or prop == null:
        _failures.append("Vehicle physical collision test received a missing vehicle or prop.")
        return

    var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
    if sensor == null:
        _failures.append("Vehicle physical collision test could not find the prop sensor geometry: " + prop.name)
        return
    var sensor_shapes := sensor.find_children("*", "CollisionShape3D", false, false)
    var physical_shapes: Array[CollisionShape3D] = []
    for child in prop.get_children():
        if child is CollisionShape3D:
            physical_shapes.append(child as CollisionShape3D)
    if sensor_shapes.size() != physical_shapes.size():
        _failures.append("Vehicle physical collision test found mismatched physical and sensor shapes: " + prop.name)
        return

    var selected_index := -1
    var direction := Vector3.ZERO
    for index in range(sensor_shapes.size()):
        var sensor_shape := sensor_shapes[index] as CollisionShape3D
        var normal: Vector3 = sensor_shape.get_meta("impact_normal", Vector3.ZERO)
        direction = Vector3(normal.x, 0.0, normal.z).normalized()
        if direction.length_squared() > 0.5:
            selected_index = index
            break
    if selected_index < 0:
        _failures.append("Vehicle physical collision test found no horizontal collision patch: " + prop.name)
        return

    var physical_shape := physical_shapes[selected_index]
    if not physical_shape.shape is ConvexPolygonShape3D:
        _failures.append("Vehicle physical collision test selected a non-convex shape: " + prop.name)
        return
    var points := (physical_shape.shape as ConvexPolygonShape3D).get_points()
    if points.is_empty():
        _failures.append("Vehicle physical collision test selected an empty shape: " + prop.name)
        return

    var local_center := Vector3.ZERO
    for point in points:
        local_center += point
    local_center /= float(points.size())
    var target_center := prop.global_transform * (physical_shape.position + local_center)

    for other in props:
        var other_sensor := other.get_node_or_null("ImpactSensor") as Area3D
        if other_sensor != null:
            other_sensor.monitoring = false
        if other != prop:
            (other as RigidBody3D).collision_layer = 0

    sensor.monitoring = false
    prop.collision_layer = 8
    prop.collision_mask = 5
    vehicle.collision_layer = 4
    vehicle.collision_mask = 8
    vehicle.gravity_scale = 0.0
    vehicle.input_enabled = false
    vehicle.set_controls(0.0, 0.0, 0.0, 0.0)

    var chassis := vehicle.get_node_or_null("ChassisCollision") as CollisionShape3D
    var chassis_offset := chassis.position if chassis != null else Vector3.ZERO
    var basis := Basis.looking_at(-direction, Vector3.UP)
    var start := target_center + direction * 2.5 - basis * chassis_offset

    vehicle.freeze = true
    vehicle.global_transform = Transform3D(basis, start)
    vehicle.linear_velocity = Vector3.ZERO
    vehicle.angular_velocity = Vector3.ZERO
    vehicle.freeze = false
    vehicle.linear_velocity = -direction * impact_speed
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
            + "; vehicle_velocity=" + str(vehicle.linear_velocity)
            + "; contacts=" + str(contacts)
        )
    else:
        if prop.linear_velocity.length() < 0.5:
            _failures.append("Actual vehicle collision did not launch " + prop.name)
        var remaining_speed := absf(vehicle.linear_velocity.dot(-direction))
        if remaining_speed < impact_speed * 0.6:
            _failures.append("Actual vehicle lost too much speed hitting " + prop.name + ": " + str(remaining_speed))


func _find_horizontal_sensor_shape(prop: RigidBody3D) -> CollisionShape3D:
    var sensor := prop.get_node_or_null("ImpactSensor") as Area3D
    if sensor == null:
        return null
    for child in sensor.get_children():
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
