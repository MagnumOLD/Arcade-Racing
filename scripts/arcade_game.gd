extends Node3D

const CAR_PRESETS: Array[Dictionary] = [
	{"name": "MAZDA RX-7 FD", "top_speed": 72.0, "accel": 29.0, "brake": 48.0, "steer": 1.95, "grip": 7.0, "drift": 1.0, "mass_label": "LIGHT / AGILE", "color": Color(0.72, 0.12, 0.09), "style": "rx7"},
	{"name": "DODGE CHALLENGER", "top_speed": 76.0, "accel": 27.0, "brake": 45.0, "steer": 1.48, "grip": 5.2, "drift": 0.82, "mass_label": "HEAVY / POWERFUL", "color": Color(0.12, 0.24, 0.72), "style": "challenger"},
	{"name": "BMW M3 GTR E46", "top_speed": 78.0, "accel": 28.0, "brake": 52.0, "steer": 1.72, "grip": 7.8, "drift": 0.9, "mass_label": "TRACK / BALANCED", "color": Color(0.78, 0.79, 0.76), "style": "bmw"}
]

const GRAVITY := 24.0
const TRACK_WIDTH := 13.5
const FINISH_PROGRESS := 0.985

var route_points: Array[Vector3] = []
var spawn_position := Vector3.ZERO
var spawn_yaw := 0.0
var canyon_instance: Node3D

var route_lengths: Array[float] = []
var route_total_length := 0.0
var car: CharacterBody3D
var car_mesh_root: Node3D
var camera: Camera3D
var wheel_nodes: Array[MeshInstance3D] = []
var current_preset: Dictionary = {}
var selected_car := 0
var yaw := 0.0
var started := false
var finished := false
var headless_test_mode := false
var headless_test_time := 0.0
var headless_movement_verified := false
var race_time := 0.0
var forward_speed := 0.0
var side_speed := 0.0
var throttle_amount := 0.0
var drift_amount := 0.0
var audio_phase := 0.0
var engine_player: AudioStreamPlayer
var tyre_player: AudioStreamPlayer
var engine_playback: AudioStreamGeneratorPlayback
var tyre_playback: AudioStreamGeneratorPlayback
var menu_layer: CanvasLayer
var menu_panel: PanelContainer
var hud_layer: CanvasLayer
var speed_label: Label
var gear_label: Label
var car_label: Label
var rpm_bar: ProgressBar
var race_label: Label
var progress_label: Label
var checkpoint_label: Label
var finish_label: Label
var menu_dim: ColorRect

func _ready() -> void:
	_setup_input()
	if not _load_canyon_route():
		push_error("Canyon03 route data is missing or invalid.")
		return
	_build_route_lengths()
	_create_world()
	if not _create_canyon():
		push_error("Could not initialize the recovered Canyon03 scene.")
		return
	_create_car()
	_create_camera()
	_create_audio()
	_create_ui()
	headless_test_mode = DisplayServer.get_name() == "headless"
	_show_menu()
	if headless_test_mode:
		_start_game(0)

func _process(_delta: float) -> void:
	_update_audio()

func _physics_process(delta: float) -> void:
	if not started or car == null or finished:
		return
	if headless_test_mode:
		headless_test_time += delta
		if not headless_movement_verified and headless_test_time >= 1.4:
			var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
			var displacement := Vector3(car.global_position.x - spawn_position.x, 0.0, car.global_position.z - spawn_position.z).dot(forward)
			if displacement < 1.0:
				headless_movement_verified = false
				push_error("Arcade driving smoke test failed: displacement=" + str(displacement) + ", position=" + str(car.global_position) + ", spawn=" + str(spawn_position) + ", velocity=" + str(car.velocity) + ", on_floor=" + str(car.is_on_floor()) + ", yaw=" + str(yaw) + ", test_time=" + str(headless_test_time))
			else:
				headless_movement_verified = true
				print("ARCADE_DRIVE_SMOKE_TEST_OK: car moved forward on Canyon03. Displacement: " + str(displacement))
	_drive(delta)
	_update_camera(delta)
	_update_race(delta)
	_update_hud()

func _setup_input() -> void:
	_add_key_action("accelerate", KEY_W)
	_add_key_action("accelerate", KEY_UP)
	_add_key_action("brake", KEY_S)
	_add_key_action("brake", KEY_DOWN)
	_add_key_action("steer_left", KEY_A)
	_add_key_action("steer_left", KEY_LEFT)
	_add_key_action("steer_right", KEY_D)
	_add_key_action("steer_right", KEY_RIGHT)
	_add_key_action("handbrake", KEY_SPACE)
	_add_key_action("reset_car", KEY_R)
	_add_key_action("pause_menu", KEY_ESCAPE)

func _add_key_action(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	InputMap.action_add_event(action, event)


func _load_canyon_route() -> bool:
	var route_path := "res://Canyon03RouteData.json"
	if not FileAccess.file_exists(route_path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(route_path))
	if not parsed is Dictionary:
		return false
	var points = parsed.get("route_centerline_points_godot", [])
	if not points is Array or points.size() < 2:
		return false
	route_points.clear()
	for point in points:
		if not point is Array or point.size() != 3:
			return false
		route_points.append(Vector3(float(point[0]), float(point[1]), float(point[2])))
	return route_points.size() >= 2

func _build_route_lengths() -> void:
	route_lengths.clear()
	route_total_length = 0.0
	route_lengths.append(0.0)
	for i in range(route_points.size() - 1):
		route_total_length += route_points[i].distance_to(route_points[i + 1])
		route_lengths.append(route_total_length)

func _create_world() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.10, 0.16, 0.25)
	sky_material.sky_horizon_color = Color(0.78, 0.48, 0.30)
	sky_material.ground_bottom_color = Color(0.055, 0.05, 0.045)
	sky_material.ground_horizon_color = Color(0.27, 0.18, 0.13)
	sky_material.sun_angle_max = 18.0
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.56, 0.52, 0.49)
	environment.ambient_light_energy = 0.72
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -32.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)


func _create_canyon() -> bool:
	var packed := load("res://CTTOUGED_candidate.tscn") as PackedScene
	if packed == null:
		push_error("Could not load recovered Canyon03 scene.")
		return false
	canyon_instance = packed.instantiate() as Node3D
	if canyon_instance == null:
		push_error("Recovered Canyon03 scene root is not Node3D.")
		return false
	for preview_name in ["Preview_Camera", "Preview_Sun", "Preview_Environment"]:
		var preview_node := canyon_instance.get_node_or_null(preview_name)
		if preview_node != null:
			preview_node.free()
	add_child(canyon_instance)
	var start_marker := canyon_instance.get_node_or_null("Route_Markers/RaceStart") as Marker3D
	if start_marker == null:
		push_error("Recovered Canyon03 scene has no RaceStart marker.")
		return false
	var forward := route_points[1] - route_points[0]
	forward.y = 0.0
	forward = forward.normalized()
	spawn_yaw = atan2(forward.x, -forward.z)
	yaw = spawn_yaw
	spawn_position = route_points[0] + forward * 2.0 + Vector3.UP * -0.66
	return true

func _create_track() -> void:
	var road_material := _material(Color(0.105, 0.11, 0.12), 0.96)
	var shoulder_material := _material(Color(0.42, 0.32, 0.25), 0.98)
	var rock_material := _material(Color(0.30, 0.22, 0.17), 1.0)
	var barrier_material := _material(Color(0.36, 0.39, 0.42), 0.72)
	var line_material := _material(Color(0.82, 0.77, 0.65), 0.9)

	for i in range(route_points.size() - 1):
		var a := route_points[i]
		var b := route_points[i + 1]
		var segment := b - a
		var length := segment.length()
		var angle := atan2(segment.x, segment.z)
		var center := (a + b) * 0.5
		var right := Vector3(cos(angle), 0.0, -sin(angle))

		_add_static_box(Vector3(TRACK_WIDTH, 0.7, length + 2.0), center + Vector3(0, -0.35, 0), Vector3(0, angle, 0), road_material)
		for side in [-1.0, 1.0]:
			var edge: Vector3 = center + right * float(side) * (TRACK_WIDTH * 0.5 + 0.8)
			_add_visual_box(Vector3(1.4, 0.12, length + 1.0), edge + Vector3(0, 0.02, 0), Vector3(0, angle, 0), shoulder_material)
			var cliff_center: Vector3 = center + right * float(side) * 29.0 + Vector3(0, 14.0, 0)
			_add_static_box(Vector3(24.0, 30.0, length + 3.0), cliff_center, Vector3(0, angle, 0), rock_material)
			# Intermittent barriers leave exposed sections where a missed corner can send the car over the edge.
			if (i + int(side)) % 4 != 0:
				var rail_center: Vector3 = center + right * float(side) * 9.55 + Vector3(0, 0.55, 0)
				_add_static_box(Vector3(0.28, 0.95, length * 0.72), rail_center, Vector3(0, angle, 0), barrier_material)
			# Rock outcrops add scale and make the canyon feel less like a corridor.
			var outcrop_center: Vector3 = center + right * float(side) * (42.0 + float(i % 3) * 4.0) + Vector3(0, 17.0, 0)
			_add_visual_box(Vector3(18.0 + float(i % 3) * 3.0, 34.0, length + 5.0), outcrop_center, Vector3(0, angle, 0), rock_material)

		# Broken center markings.
		if i % 2 == 0:
			_add_visual_box(Vector3(0.16, 0.025, minf(length * 0.45, 10.0)), center + Vector3(0, 0.015, 0), Vector3(0, angle, 0), line_material)

	# Start and finish markings.
	_add_visual_box(Vector3(TRACK_WIDTH - 1.0, 0.035, 1.1), Vector3(0, 0.025, 0), Vector3.ZERO, line_material)
	_add_visual_box(Vector3(TRACK_WIDTH - 1.0, 0.035, 1.1), Vector3(1.0, 0.025, -393.0), Vector3(0, -0.82, 0), line_material)
	_create_finish_gate()

func _create_finish_gate() -> void:
	var gate_material := _material(Color(0.78, 0.74, 0.62), 0.65)
	_add_visual_box(Vector3(0.5, 6.0, 0.5), Vector3(-9.0, 3.0, -393.0), Vector3.ZERO, gate_material)
	_add_visual_box(Vector3(0.5, 6.0, 0.5), Vector3(9.0, 3.0, -393.0), Vector3.ZERO, gate_material)
	_add_visual_box(Vector3(18.5, 0.5, 0.5), Vector3(0.0, 6.0, -393.0), Vector3.ZERO, gate_material)

func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.roughness = roughness
	return result

func _add_static_box(size: Vector3, pos: Vector3, rot: Vector3, material: Material) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation = rot
	add_child(body)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	body.add_child(mesh_instance)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

func _add_visual_box(size: Vector3, pos: Vector3, rot: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.rotation = rot
	instance.material_override = material
	add_child(instance)

func _create_car() -> void:
	car = CharacterBody3D.new()
	car.name = "PlayerCar"
	car.position = spawn_position
	car.collision_layer = 1
	car.collision_mask = 3
	car.floor_snap_length = 0.45
	car.floor_max_angle = deg_to_rad(48.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.85, 0.75, 4.2)
	collision.shape = shape
	collision.position.y = 0.45
	car.add_child(collision)
	add_child(car)
	_build_car_visual(CAR_PRESETS[0])
	current_preset = CAR_PRESETS[0]

func _build_car_visual(preset: Dictionary) -> void:
	if car_mesh_root != null:
		car_mesh_root.queue_free()
	car_mesh_root = Node3D.new()
	car_mesh_root.name = "CarVisual"
	car.add_child(car_mesh_root)

	wheel_nodes.clear()
	var body_color: Color = preset["color"]
	var dark_material := _material(Color(0.035, 0.045, 0.055), 0.38)
	var glass_material := _material(Color(0.035, 0.09, 0.13), 0.22)
	var light_material := _material(Color(0.92, 0.82, 0.58), 0.3)
	var red_material := _material(Color(0.78, 0.035, 0.025), 0.35)
	var body_material := _material(body_color, 0.32)
	var trim_material := _material(body_color.darkened(0.28), 0.48)

	var is_muscle: bool = preset["style"] == "challenger"
	var is_race: bool = preset["style"] == "bmw"
	var body_length := 4.35 if is_muscle else 4.0
	var body_width := 1.92 if is_muscle else 1.82

	_add_car_box(Vector3(body_width, 0.58, body_length), Vector3(0, 0.68, 0), body_material)
	_add_car_box(Vector3(body_width * 0.94, 0.22, 1.05), Vector3(0, 0.89, -1.43), body_material)
	_add_car_box(Vector3(body_width * 0.96, 0.20, 0.85), Vector3(0, 0.88, 1.48), body_material)
	_add_car_box(Vector3(body_width * 0.82, 0.62, 1.72), Vector3(0, 1.18, -0.12), glass_material)
	_add_car_box(Vector3(body_width * 0.86, 0.12, 1.82), Vector3(0, 1.50, -0.12), trim_material)
	_add_car_box(Vector3(body_width * 0.84, 0.10, 0.12), Vector3(0, 1.18, -1.0), body_material)
	_add_car_box(Vector3(body_width * 0.84, 0.10, 0.12), Vector3(0, 1.18, 0.76), body_material)

	# Front and rear bumpers, lamps and grille.
	_add_car_box(Vector3(body_width * 0.96, 0.20, 0.20), Vector3(0, 0.48, -2.05), dark_material)
	_add_car_box(Vector3(body_width * 0.96, 0.20, 0.20), Vector3(0, 0.48, 2.05), dark_material)
	for side in [-1.0, 1.0]:
		_add_car_box(Vector3(0.34, 0.13, 0.10), Vector3(side * 0.64, 0.76, -2.02), light_material)
		_add_car_box(Vector3(0.42, 0.14, 0.10), Vector3(side * 0.62, 0.76, 2.02), red_material)
		_add_car_box(Vector3(0.08, 0.10, 0.60), Vector3(side * (body_width * 0.5), 0.67, 0.0), trim_material)

	# Vehicle-specific visual cues.
	if is_race:
		_add_car_box(Vector3(1.85, 0.12, 0.22), Vector3(0, 1.63, 1.65), dark_material)
		_add_car_box(Vector3(0.12, 0.42, 0.12), Vector3(-0.63, 1.42, 1.64), dark_material)
		_add_car_box(Vector3(0.12, 0.42, 0.12), Vector3(0.63, 1.42, 1.64), dark_material)
		_add_car_box(Vector3(0.34, 0.16, 0.78), Vector3(0, 0.99, -1.72), trim_material)
	elif is_muscle:
		_add_car_box(Vector3(0.55, 0.12, 0.8), Vector3(0, 1.02, -1.65), trim_material)
	else:
		_add_car_box(Vector3(1.65, 0.12, 0.18), Vector3(0, 1.28, 1.72), body_material)
		_add_car_box(Vector3(0.10, 0.30, 0.10), Vector3(-0.62, 1.13, 1.72), trim_material)
		_add_car_box(Vector3(0.10, 0.30, 0.10), Vector3(0.62, 1.13, 1.72), trim_material)

	for x in [-1.0, 1.0]:
		for z in [-1.35, 1.35]:
			var wheel := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.39
			cylinder.bottom_radius = 0.39
			cylinder.height = 0.28
			cylinder.radial_segments = 20
			wheel.mesh = cylinder
			wheel.rotation.z = PI / 2.0
			wheel.position = Vector3(x * (body_width * 0.5 + 0.02), 0.455, z)
			wheel.material_override = dark_material
			car_mesh_root.add_child(wheel)
			wheel_nodes.append(wheel)
			var hub := MeshInstance3D.new()
			var hub_mesh := CylinderMesh.new()
			hub_mesh.top_radius = 0.19
			hub_mesh.bottom_radius = 0.19
			hub_mesh.height = 0.295
			hub_mesh.radial_segments = 16
			hub.mesh = hub_mesh
			hub.rotation.z = PI / 2.0
			hub.position = wheel.position
			hub.material_override = trim_material
			car_mesh_root.add_child(hub)
			wheel_nodes.append(hub)

func _add_car_box(size: Vector3, pos: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	car_mesh_root.add_child(instance)

func _create_camera() -> void:
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 76.0
	camera.near = 0.08
	camera.far = 1200.0
	add_child(camera)
	camera.global_position = Vector3(0, 4.5, 14.0)
	camera.look_at(Vector3(0, 1, 0), Vector3.UP)

func _drive(delta: float) -> void:
	if Input.is_action_just_pressed("reset_car"):
		_reset_car()

	var throttle := Input.get_action_strength("accelerate")
	if headless_test_mode:
		throttle = 1.0 if headless_test_time < 1.0 else 0.0
	var brake_input := Input.get_action_strength("brake")
	var steer_input := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var handbrake := Input.is_action_pressed("handbrake")
	throttle_amount = throttle

	var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, sin(yaw))
	forward_speed = Vector2(car.velocity.x, car.velocity.z).dot(Vector2(forward.x, forward.z))
	side_speed = Vector2(car.velocity.x, car.velocity.z).dot(Vector2(right.x, right.z))

	if throttle > 0.0:
		if forward_speed < -0.8:
			forward_speed = move_toward(forward_speed, 0.0, float(current_preset["brake"]) * delta)
		else:
			var accel_scale: float = 1.0 - clampf(forward_speed / float(current_preset["top_speed"]), 0.0, 0.82)
			forward_speed = move_toward(forward_speed, float(current_preset["top_speed"]), float(current_preset["accel"]) * maxf(accel_scale, 0.18) * delta)
	elif brake_input > 0.0:
		if forward_speed > 0.8:
			forward_speed = move_toward(forward_speed, 0.0, float(current_preset["brake"]) * delta)
		else:
			forward_speed = move_toward(forward_speed, -float(current_preset["top_speed"]) * 0.28, float(current_preset["accel"]) * 0.48 * delta)
	else:
		forward_speed = move_toward(forward_speed, 0.0, (2.4 + absf(forward_speed) * 0.045) * delta)

	var speed_factor := clampf(absf(forward_speed) / 18.0, 0.12, 1.0)
	var reverse_sign := -1.0 if forward_speed < -0.8 else 1.0
	var steer_authority := lerpf(0.48, 0.25, clampf(absf(forward_speed) / float(current_preset["top_speed"]), 0.0, 1.0))
	yaw += steer_input * float(current_preset["steer"]) * speed_factor * steer_authority * reverse_sign * delta

	forward = Vector3(sin(yaw), 0.0, -cos(yaw))
	right = Vector3(cos(yaw), 0.0, sin(yaw))
	var grip := float(current_preset["grip"])
	if handbrake:
		grip *= 0.22
	elif absf(steer_input) > 0.45 and speed_factor > 0.6:
		grip *= 0.82

	var lateral_recovery := grip * (5.0 if handbrake else 13.0) * delta
	side_speed = move_toward(side_speed, 0.0, lateral_recovery)
	if handbrake and absf(steer_input) > 0.08:
		side_speed += steer_input * speed_factor * 8.5 * float(current_preset["drift"]) * delta
	elif absf(steer_input) > 0.15 and absf(forward_speed) > 14.0:
		side_speed += steer_input * speed_factor * absf(forward_speed) * 0.055 * float(current_preset["drift"]) * delta

	drift_amount = absf(side_speed) / maxf(absf(forward_speed), 1.0)
	var planar_velocity := forward * forward_speed + right * side_speed
	car.velocity.x = planar_velocity.x
	car.velocity.z = planar_velocity.z
	car.velocity.y -= GRAVITY * delta
	car.move_and_slide()

	if car.is_on_floor():
		car.velocity.y = -0.25
	if car.get_slide_collision_count() > 0:
		var actual_forward := Vector2(car.velocity.x, car.velocity.z).dot(Vector2(forward.x, forward.z))
		var actual_side := Vector2(car.velocity.x, car.velocity.z).dot(Vector2(right.x, right.z))
		forward_speed = actual_forward
		side_speed = actual_side
	if car.global_position.y < _get_nearest_route_height(car.global_position) - 25.0:
		_reset_car()

	car.rotation.y = yaw
	var speed_ratio := clampf(absf(forward_speed) / float(current_preset["top_speed"]), 0.0, 1.0)
	var target_roll := steer_input * speed_ratio * 0.10 + clampf(side_speed / 24.0, -0.08, 0.08)
	var target_pitch := (throttle - brake_input) * speed_ratio * 0.045
	var body_smooth := 1.0 - exp(-8.0 * delta)
	car_mesh_root.rotation.z = lerpf(car_mesh_root.rotation.z, target_roll, body_smooth)
	car_mesh_root.rotation.x = lerpf(car_mesh_root.rotation.x, target_pitch, body_smooth)
	for wheel in wheel_nodes:
		wheel.rotate_object_local(Vector3.UP, -forward_speed * delta / 0.39)
	camera.fov = lerpf(camera.fov, 76.0 + speed_ratio * 9.0, delta * 2.0)

func _update_camera(delta: float) -> void:
	var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
	var target := car.global_position - forward * 8.3 + Vector3(0, 3.7, 0)
	var camera_shake := minf(absf(forward_speed) / 100.0, 0.10)
	target += Vector3(sin(Time.get_ticks_msec() * 0.035) * camera_shake, 0, 0)
	camera.global_position = camera.global_position.lerp(target, 1.0 - exp(-5.0 * delta))
	camera.look_at(car.global_position + forward * 3.2 + Vector3(0, 0.9, 0), Vector3.UP)

func _get_route_state(position: Vector3) -> Vector2:
	var best_distance := INF
	var best_progress := 0.0
	var best_lateral := INF
	for i in range(route_points.size() - 1):
		var a := route_points[i]
		var b := route_points[i + 1]
		var segment := b - a
		var t := clampf((position - a).dot(segment) / segment.length_squared(), 0.0, 1.0)
		var nearest := a + segment * t
		var distance := position.distance_to(nearest)
		if distance < best_distance:
			best_distance = distance
			best_progress = (route_lengths[i] + segment.length() * t) / route_total_length
			best_lateral = Vector2(position.x - nearest.x, position.z - nearest.z).length()
	return Vector2(best_progress, best_lateral)

func _update_race(delta: float) -> void:
	race_time += delta
	var route_state := _get_route_state(car.global_position)
	var progress := route_state.x
	if progress >= FINISH_PROGRESS and route_state.y < TRACK_WIDTH * 0.5:
		finished = true
		started = false
		finish_label.text = "FINISH\nTIME  %s\n\nR  RESTART     ESC  MENU" % _format_time(race_time)
		finish_label.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return


func _get_nearest_route_height(position: Vector3) -> float:
	var nearest_height := route_points[0].y
	var best_distance := INF
	for point in route_points:
		var distance := Vector2(position.x - point.x, position.z - point.z).length_squared()
		if distance < best_distance:
			best_distance = distance
			nearest_height = point.y
	return nearest_height

func _format_time(seconds: float) -> String:
	var minutes := int(seconds / 60.0)
	var whole_seconds := int(seconds) % 60
	var centiseconds := int((seconds - floorf(seconds)) * 100.0)
	return "%02d:%02d.%02d" % [minutes, whole_seconds, centiseconds]

func _reset_car() -> void:
	car.global_position = spawn_position
	car.velocity = Vector3.ZERO
	yaw = spawn_yaw
	car.rotation = Vector3.ZERO
	forward_speed = 0.0
	side_speed = 0.0
	drift_amount = 0.0
	race_time = 0.0
	throttle_amount = 0.0
	finished = false
	started = true
	finish_label.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _create_audio() -> void:
	engine_player = AudioStreamPlayer.new()
	var engine_stream := AudioStreamGenerator.new()
	engine_stream.mix_rate = 22050.0
	engine_stream.buffer_length = 0.18
	engine_player.stream = engine_stream
	engine_player.volume_db = -13.0
	add_child(engine_player)
	engine_player.play()
	engine_playback = engine_player.get_stream_playback() as AudioStreamGeneratorPlayback

	tyre_player = AudioStreamPlayer.new()
	var tyre_stream := AudioStreamGenerator.new()
	tyre_stream.mix_rate = 22050.0
	tyre_stream.buffer_length = 0.18
	tyre_player.stream = tyre_stream
	tyre_player.volume_db = -24.0
	add_child(tyre_player)
	tyre_player.play()
	tyre_playback = tyre_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _update_audio() -> void:
	if engine_playback == null or tyre_playback == null:
		return
	var sample_rate := 22050.0
	var speed_ratio := clampf(absf(forward_speed) / 72.0, 0.0, 1.0)
	var engine_frequency := 58.0 + speed_ratio * 155.0 + throttle_amount * 34.0
	var squeal := clampf((drift_amount - 0.12) * 2.5, 0.0, 0.75)
	if not started:
		squeal = 0.0
	while engine_playback.get_frames_available() > 0:
		var engine_level := (0.045 + throttle_amount * 0.035) if started else 0.0
		var sample := sin(audio_phase) * engine_level
		sample += sin(audio_phase * 2.01) * 0.018
		audio_phase = fmod(audio_phase + TAU * engine_frequency / sample_rate, TAU)
		engine_playback.push_frame(Vector2(sample, sample))
	while tyre_playback.get_frames_available() > 0:
		var tyre_sample := (randf() * 2.0 - 1.0) * squeal * 0.12
		tyre_playback.push_frame(Vector2(tyre_sample, tyre_sample))

func _create_ui() -> void:
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	menu_dim = ColorRect.new()
	menu_dim.color = Color(0.015, 0.02, 0.03, 0.78)
	menu_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(menu_dim)

	menu_panel = PanelContainer.new()
	menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	menu_panel.position = Vector2(-280, -245)
	menu_panel.size = Vector2(560, 490)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.055, 0.07, 0.09, 0.97)
	panel_style.border_color = Color(0.72, 0.32, 0.16, 0.9)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(4)
	panel_style.content_margin_left = 28
	panel_style.content_margin_right = 28
	panel_style.content_margin_top = 24
	panel_style.content_margin_bottom = 24
	menu_panel.add_theme_stylebox_override("panel", panel_style)
	menu_layer.add_child(menu_panel)

	var menu_box := VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 13)
	menu_panel.add_child(menu_box)
	var title := Label.new()
	title.text = "ARCADE RACING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(0.94, 0.91, 0.84))
	menu_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "CANYON RUN  /  PERSONAL DRIVING PROTOTYPE"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.72, 0.67, 0.60))
	menu_box.add_child(subtitle)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	menu_box.add_child(gap)

	for i in range(CAR_PRESETS.size()):
		var preset: Dictionary = CAR_PRESETS[i]
		var button := Button.new()
		button.text = "%s     ·     %s" % [preset["name"], preset["mass_label"]]
		button.custom_minimum_size = Vector2(0, 62)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(_start_game.bind(i))
		menu_box.add_child(button)

	var note := Label.new()
	note.text = "WASD / ARROWS  STEER     SPACE  HANDBRAKE\nR  RESTART     ESC  MENU"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color(0.67, 0.68, 0.69))
	menu_box.add_child(note)

	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	var hud := VBoxContainer.new()
	hud.position = Vector2(28, 22)
	hud.add_theme_constant_override("separation", 2)
	hud_layer.add_child(hud)
	car_label = Label.new()
	car_label.add_theme_font_size_override("font_size", 15)
	car_label.add_theme_color_override("font_color", Color(0.92, 0.89, 0.82))
	hud.add_child(car_label)
	speed_label = Label.new()
	speed_label.add_theme_font_size_override("font_size", 48)
	speed_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88))
	hud.add_child(speed_label)
	gear_label = Label.new()
	gear_label.add_theme_font_size_override("font_size", 17)
	hud.add_child(gear_label)
	rpm_bar = ProgressBar.new()
	rpm_bar.custom_minimum_size = Vector2(230, 10)
	rpm_bar.show_percentage = false
	hud.add_child(rpm_bar)

	race_label = Label.new()
	race_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	race_label.position = Vector2(-220, 22)
	race_label.size = Vector2(190, 36)
	race_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	race_label.add_theme_font_size_override("font_size", 22)
	hud_layer.add_child(race_label)

	progress_label = Label.new()
	progress_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	progress_label.position = Vector2(-250, -76)
	progress_label.size = Vector2(220, 30)
	progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	progress_label.add_theme_font_size_override("font_size", 18)
	hud_layer.add_child(progress_label)

	checkpoint_label = Label.new()
	checkpoint_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	checkpoint_label.position = Vector2(28, -76)
	checkpoint_label.size = Vector2(260, 30)
	checkpoint_label.add_theme_font_size_override("font_size", 15)
	hud_layer.add_child(checkpoint_label)

	var help := Label.new()
	help.text = "WASD / ARROWS  STEER     SPACE  HANDBRAKE     R  RESET     ESC  MENU"
	help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	help.position = Vector2(0, -34)
	help.size = Vector2(1280, 24)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 12)
	help.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	hud_layer.add_child(help)

	finish_label = Label.new()
	finish_label.set_anchors_preset(Control.PRESET_CENTER)
	finish_label.position = Vector2(-230, -110)
	finish_label.size = Vector2(460, 220)
	finish_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	finish_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	finish_label.add_theme_font_size_override("font_size", 27)
	finish_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.82))
	finish_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	finish_label.add_theme_constant_override("shadow_offset_x", 2)
	finish_label.add_theme_constant_override("shadow_offset_y", 2)
	finish_label.visible = false
	hud_layer.add_child(finish_label)
	hud_layer.visible = false

func _show_menu() -> void:
	started = false
	finished = false
	menu_layer.visible = true
	menu_panel.visible = true
	hud_layer.visible = false
	finish_label.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _start_game(index: int) -> void:
	selected_car = index
	current_preset = CAR_PRESETS[selected_car]
	_build_car_visual(current_preset)
	_reset_car()
	car_label.text = current_preset["name"]
	menu_layer.visible = false
	hud_layer.visible = true
	started = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _update_hud() -> void:
	var kmh := int(absf(forward_speed) * 3.6)
	speed_label.text = "%03d" % kmh
	var gear := "R" if forward_speed < -1.0 else ("1" if kmh < 45 else ("2" if kmh < 90 else ("3" if kmh < 145 else "4")))
	gear_label.text = "GEAR  %s" % gear
	rpm_bar.value = clampf(float(kmh) / (float(current_preset["top_speed"]) * 3.6) * 100.0, 0.0, 100.0)
	race_label.text = _format_time(race_time)
	var route_state := _get_route_state(car.global_position)
	progress_label.text = "ROUTE  %02d%%" % int(route_state.x * 100.0)
	var checkpoint := 1
	if route_state.x >= 0.75:
		checkpoint = 4
	elif route_state.x >= 0.5:
		checkpoint = 3
	elif route_state.x >= 0.25:
		checkpoint = 2
	checkpoint_label.text = "CHECKPOINT  %d / 4" % checkpoint

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		if started or finished:
			_show_menu()
			get_viewport().set_input_as_handled()
		elif menu_layer.visible:
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reset_car") and finished:
		_reset_car()
		get_viewport().set_input_as_handled()
