extends Node3D

const CAR_PRESETS := [
	{"name": "MAZDA RX-7 FD", "top_speed": 72.0, "accel": 34.0, "brake": 54.0, "steer": 1.95, "grip": 5.2, "mass_label": "LIGHT / AGILE", "color": Color(0.72, 0.12, 0.09)},
	{"name": "DODGE CHALLENGER", "top_speed": 76.0, "accel": 30.0, "brake": 50.0, "steer": 1.52, "grip": 4.0, "mass_label": "HEAVY / POWERFUL", "color": Color(0.12, 0.24, 0.72)},
	{"name": "BMW M3 GTR E46", "top_speed": 78.0, "accel": 32.0, "brake": 58.0, "steer": 1.72, "grip": 6.0, "mass_label": "TRACK / BALANCED", "color": Color(0.78, 0.79, 0.76)}
]

var selected_car := 0
var car: CharacterBody3D
var car_mesh_root: Node3D
var camera: Camera3D
var speed := 0.0
var lateral_speed := 0.0
var yaw := 0.0
var started := false
var menu_layer: CanvasLayer
var menu_panel: PanelContainer
var hud_layer: CanvasLayer
var speed_label: Label
var gear_label: Label
var car_label: Label
var rpm_bar: ProgressBar
var help_label: Label
var current_preset: Dictionary

func _ready() -> void:
	_setup_input()
	_create_world()
	_create_track()
	_create_car()
	_create_camera()
	_create_ui()
	_show_menu()

func _physics_process(delta: float) -> void:
	if not started or car == null:
		return
	_drive(delta)
	_update_camera(delta)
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

func _create_world() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.13, 0.19, 0.28)
	sky_material.sky_horizon_color = Color(0.72, 0.48, 0.31)
	sky_material.ground_bottom_color = Color(0.07, 0.065, 0.06)
	sky_material.ground_horizon_color = Color(0.28, 0.19, 0.14)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.48, 0.48, 0.52)
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)

func _create_track() -> void:
	var points: Array[Vector3] = [
		Vector3(0, 0, 12), Vector3(0, 0, -32), Vector3(5, 0, -65),
		Vector3(20, 0, -92), Vector3(42, 0, -112), Vector3(48, 0, -145),
		Vector3(35, 0, -174), Vector3(8, 0, -196), Vector3(-18, 0, -220),
		Vector3(-28, 0, -252), Vector3(-12, 0, -282), Vector3(16, 0, -306),
		Vector3(34, 0, -338), Vector3(28, 0, -370), Vector3(0, 0, -396)
	]
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var direction := b - a
		var length := direction.length()
		var angle := atan2(direction.x, direction.z)
		_add_box(self, Vector3(19.0, 0.7, length + 1.5), (a + b) * 0.5 + Vector3(0, -0.35, 0), Vector3(0, angle, 0), Color(0.12, 0.12, 0.13), true)
		for side in [-1.0, 1.0]:
			var right := Vector3(cos(angle), 0, -sin(angle)) * side
			var edge := (a + b) * 0.5 + right * 10.5
			_add_box(self, Vector3(0.8, 1.0, length + 1.5), edge + Vector3(0, 0.5, 0), Vector3(0, angle, 0), Color(0.48, 0.34, 0.24), true)
			var cliff_center := edge + right * 19.0 + Vector3(0, 17.0, 0)
			_add_box(self, Vector3(20.0, 38.0, length + 2.0), cliff_center, Vector3(0, angle, 0), Color(0.30, 0.22, 0.17), true)
	_add_box(self, Vector3(150, 1, 480), Vector3(0, -21, -190), Vector3.ZERO, Color(0.16, 0.13, 0.11), true)

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, rot: Vector3, color: Color, collision: bool) -> void:
	var root := StaticBody3D.new() if collision else Node3D.new()
	root.position = pos
	root.rotation = rot
	parent.add_child(root)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	mesh_instance.material_override = material
	root.add_child(mesh_instance)
	if collision and root is StaticBody3D:
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		shape_node.shape = shape
		root.add_child(shape_node)

func _create_car() -> void:
	car = CharacterBody3D.new()
	car.name = "PlayerCar"
	car.position = Vector3(0, 1.0, 4)
	car.rotation.y = 0.0
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.9, 1.1, 4.2)
	collision.shape = shape
	collision.position.y = 0.65
	car.add_child(collision)
	add_child(car)
	_build_car_visual(Color(0.72, 0.12, 0.09))
	current_preset = CAR_PRESETS[selected_car]

func _build_car_visual(body_color: Color) -> void:
	if car_mesh_root:
		car_mesh_root.queue_free()
	car_mesh_root = Node3D.new()
	car.add_child(car_mesh_root)
	_add_visual_box(Vector3(1.9, 0.55, 4.2), Vector3(0, 0.72, 0), body_color)
	_add_visual_box(Vector3(1.45, 0.68, 1.9), Vector3(0, 1.28, -0.25), Color(0.055, 0.075, 0.09))
	_add_visual_box(Vector3(1.5, 0.12, 0.45), Vector3(0, 1.65, -1.35), body_color)
	for x in [-1.0, 1.0]:
		for z in [-1.35, 1.35]:
			var wheel := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.43
			cylinder.bottom_radius = 0.43
			cylinder.height = 0.28
			wheel.mesh = cylinder
			wheel.rotation.z = PI / 2.0
			wheel.position = Vector3(x, 0.43, z)
			var tire := StandardMaterial3D.new()
			tire.albedo_color = Color(0.025, 0.025, 0.03)
			wheel.material_override = tire
			car_mesh_root.add_child(wheel)

func _add_visual_box(size: Vector3, pos: Vector3, color: Color) -> void:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.35
	material.roughness = 0.42
	instance.material_override = material
	car_mesh_root.add_child(instance)

func _create_camera() -> void:
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 78.0
	camera.position = Vector3(0, 5, 10)
	add_child(camera)

func _drive(delta: float) -> void:
	if Input.is_action_just_pressed("reset_car"):
		_reset_car()
	var throttle := Input.get_action_strength("accelerate")
	var brake_input := Input.get_action_strength("brake")
	var steer_input := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var handbrake := Input.is_action_pressed("handbrake")

	var forward := Vector3(sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, sin(yaw))
	var forward_speed := Vector2(velocity.x, velocity.z).dot(Vector2(forward.x, forward.z))
	var side_speed := Vector2(velocity.x, velocity.z).dot(Vector2(right.x, right.z))

	if throttle > 0.0:
		if forward_speed < -1.0:
			forward_speed = move_toward(forward_speed, 0.0, current_preset.brake * delta)
		else:
			forward_speed = move_toward(forward_speed, current_preset.top_speed, current_preset.accel * delta)
	elif brake_input > 0.0:
		if forward_speed > 1.0:
			forward_speed = move_toward(forward_speed, 0.0, current_preset.brake * delta)
		else:
			forward_speed = move_toward(forward_speed, -current_preset.top_speed * 0.32, current_preset.accel * 0.55 * delta)
	else:
		forward_speed = move_toward(forward_speed, 0.0, 5.5 * delta)

	var speed_factor := clamp(abs(forward_speed) / 16.0, 0.0, 1.0)
	var reverse_sign := -1.0 if forward_speed < -0.5 else 1.0
	yaw += steer_input * current_preset.steer * speed_factor * reverse_sign * delta
	forward = Vector3(sin(yaw), 0, -cos(yaw))
	right = Vector3(cos(yaw), 0, sin(yaw))

	var grip := current_preset.grip
	if handbrake:
		grip *= 0.20
	elif abs(steer_input) > 0.5 and speed_factor > 0.55:
		grip *= 0.78
	side_speed = move_toward(side_speed, 0.0, grip * (7.0 if handbrake else 15.0) * delta)
	if handbrake and abs(steer_input) > 0.1:
		side_speed += steer_input * speed_factor * 8.0 * delta

	var planar_velocity := forward * forward_speed + right * side_speed
	velocity.x = planar_velocity.x
	velocity.z = planar_velocity.z
	velocity.y -= 24.0 * delta
	var collision_info := move_and_slide()
	if is_on_floor():
		velocity.y = -0.5
	if not is_on_floor() and global_position.y < -30.0:
		_reset_car()

	car.rotation.y = yaw
	var speed_kmh := abs(forward_speed) * 3.6
	camera.fov = lerp(camera.fov, 78.0 + clamp(speed_kmh / 260.0, 0.0, 1.0) * 8.0, delta * 2.0)

func _update_camera(delta: float) -> void:
	var forward := Vector3(sin(yaw), 0, -cos(yaw))
	var target := car.global_position - forward * 8.5 + Vector3(0, 4.0, 0)
	camera.global_position = camera.global_position.lerp(target, 1.0 - exp(-4.5 * delta))
	camera.look_at(car.global_position + forward * 3.0 + Vector3(0, 1.0, 0), Vector3.UP)

func _reset_car() -> void:
	car.global_position = Vector3(0, 1.0, 4)
	yaw = 0.0
	car.rotation.y = yaw
	velocity = Vector3.ZERO
	speed = 0.0

func _create_ui() -> void:
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	menu_panel = PanelContainer.new()
	menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	menu_panel.position = Vector2(-250, -210)
	menu_panel.size = Vector2(500, 420)
	menu_layer.add_child(menu_panel)
	var menu_box := VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 14)
	menu_panel.add_child(menu_box)
	var title := Label.new()
	title.text = "ARCADE RACING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	menu_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "CANYON RUN  /  PROTOTYPE"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	menu_box.add_child(subtitle)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12
	menu_box.add_child(spacer)
	for i in range(CAR_PRESETS.size()):
		var preset: Dictionary = CAR_PRESETS[i]
		var button := Button.new()
		button.text = "%s     —     %s" % [preset.name, preset.mass_label]
		button.custom_minimum_size.y = 54
		button.pressed.connect(_start_game.bind(i))
		menu_box.add_child(button)
	var note := Label.new()
	note.text = "WASD / ARROWS  •  SPACE HANDBRAKE  •  R RESET"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 12)
	menu_box.add_child(note)

	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	var hud := VBoxContainer.new()
	hud.position = Vector2(28, 24)
	hud_layer.add_child(hud)
	car_label = Label.new()
	car_label.add_theme_font_size_override("font_size", 17)
	hud.add_child(car_label)
	speed_label = Label.new()
	speed_label.add_theme_font_size_override("font_size", 42)
	hud.add_child(speed_label)
	gear_label = Label.new()
	gear_label.add_theme_font_size_override("font_size", 18)
	hud.add_child(gear_label)
	rpm_bar = ProgressBar.new()
	rpm_bar.custom_minimum_size = Vector2(220, 12)
	rpm_bar.show_percentage = false
	hud.add_child(rpm_bar)
	help_label = Label.new()
	help_label.text = "WASD / ARROWS  STEER     SPACE  HANDBRAKE     R  RESET     ESC  MENU"
	help_label.position = Vector2(28, 675)
	help_label.add_theme_font_size_override("font_size", 13)
	hud_layer.add_child(help_label)
	hud_layer.visible = false

func _show_menu() -> void:
	started = false
	menu_panel.visible = true
	hud_layer.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _start_game(index: int) -> void:
	selected_car = index
	current_preset = CAR_PRESETS[selected_car]
	_build_car_visual(current_preset.color)
	_reset_car()
	car_label.text = current_preset.name
	menu_panel.visible = false
	hud_layer.visible = true
	started = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _update_hud() -> void:
	var forward := Vector3(sin(yaw), 0, -cos(yaw))
	var forward_speed := Vector2(velocity.x, velocity.z).dot(Vector2(forward.x, forward.z))
	var kmh := int(abs(forward_speed) * 3.6)
	speed_label.text = "%03d" % kmh
	gear_label.text = "GEAR  %s" % ("R" if forward_speed < -1.0 else ("1" if kmh < 35 else ("2" if kmh < 75 else ("3" if kmh < 125 else "4"))))
	rpm_bar.value = clamp(float(kmh) / (current_preset.top_speed * 3.6) * 100.0, 0.0, 100.0)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu") and started:
		_show_menu()
		get_viewport().set_input_as_handled()
