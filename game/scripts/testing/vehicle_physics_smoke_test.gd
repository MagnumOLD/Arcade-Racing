extends SceneTree

var _vehicle: VehicleController
var _test_root: Node3D


func _initialize() -> void:
    call_deferred("_run_test")


func _run_test() -> void:
    _test_root = Node3D.new()
    _test_root.name = "VehiclePhysicsTestRoot"
    root.add_child(_test_root)

    var ground := StaticBody3D.new()
    ground.name = "TestGround"
    ground.collision_layer = 1
    ground.collision_mask = 0
    var ground_shape := CollisionShape3D.new()
    var plane_shape := BoxShape3D.new()
    plane_shape.size = Vector3(200.0, 1.0, 200.0)
    ground_shape.shape = plane_shape
    ground_shape.position.y = -0.5
    ground.add_child(ground_shape)
    _test_root.add_child(ground)

    var config := load("res://game/resources/vehicles/rx7_fd3s.tres") as VehicleConfig
    var model := load("res://assets/vehicles/mazda_rx7/RX7.glb") as PackedScene
    if config == null or model == null:
        push_error("RX-7 config or model missing from assembled game package.")
        quit(2)
        return

    _vehicle = VehicleController.new()
    _vehicle.name = "PhysicsTestRX7"
    _vehicle.config = config
    _vehicle.model_scene = model
    _vehicle.input_enabled = false
    _vehicle.position = Vector3(0.0, 2.0, 0.0)
    _test_root.add_child(_vehicle)

    for _frame in range(240):
        await physics_frame
    var settled := _vehicle.get_telemetry()

    _vehicle.set_controls(1.0, 0.0, 0.0, 0.0)
    for _frame in range(600):
        await physics_frame
    var acceleration := _vehicle.get_telemetry()
    var accelerated_speed := float(acceleration.get("speed_kmh", 0.0))

    _vehicle.set_controls(0.0, 1.0, 0.0, 0.0)
    for _frame in range(240):
        await physics_frame
    var braking := _vehicle.get_telemetry()
    var braked_speed := float(braking.get("speed_kmh", 0.0))

    _vehicle.set_controls(0.55, 0.0, 0.65, 0.0)
    for _frame in range(240):
        await physics_frame
    var steering := _vehicle.get_telemetry()

    var report := {
        "settled_contacts": int(settled.get("wheel_contacts", 0)),
        "settled_y": _vehicle.global_position.y,
        "acceleration_speed_kmh": accelerated_speed,
        "braking_speed_kmh": braked_speed,
        "steering_yaw_rate": float(steering.get("yaw_rate", 0.0)),
        "steering_slip_angle_deg": float(steering.get("slip_angle_deg", 0.0)),
        "engine_rpm": float(steering.get("engine_rpm", 0.0)),
        "position_finite": _is_finite_vector(_vehicle.global_position),
        "velocity_finite": _is_finite_vector(_vehicle.linear_velocity),
    }
    print("VEHICLE_PHYSICS_SMOKE_TEST=" + JSON.stringify(report))

    var failures: Array[String] = []
    if report["settled_contacts"] < 3:
        failures.append("Vehicle did not settle on at least three wheels.")
    if float(report["settled_y"]) < 0.35 or float(report["settled_y"]) > 1.0:
        failures.append("Suspension ride height is outside the expected static range.")
    if accelerated_speed < 10.0:
        failures.append("Vehicle acceleration was too weak.")
    if braked_speed >= accelerated_speed:
        failures.append("Service brakes did not reduce speed.")
    if absf(float(report["steering_yaw_rate"])) < 0.03:
        failures.append("Steering did not produce a measurable yaw response.")
    if not bool(report["position_finite"]) or not bool(report["velocity_finite"]):
        failures.append("Vehicle physics produced a non-finite transform or velocity.")

    _vehicle.queue_free()
    ground.queue_free()
    await process_frame
    if not failures.is_empty():
        for failure in failures:
            push_error(failure)
        quit(1)
    else:
        print("VEHICLE_PHYSICS_SMOKE_TEST_PASS")
        quit(0)


func _is_finite_vector(value: Vector3) -> bool:
    return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
