extends SceneTree

func _initialize() -> void:
	call_deferred("_run_smoke_test")


func _run_smoke_test() -> void:
	var packed := load("res://Main.tscn") as PackedScene
	if packed == null:
		push_error("Canyon03 game smoke test: Main.tscn could not be loaded.")
		quit(1)
		return

	var game := packed.instantiate() as Node3D
	if game == null:
		push_error("Canyon03 game smoke test: Main.tscn root is not Node3D.")
		quit(1)
		return
	root.add_child(game)

	await create_timer(2.5).timeout

	var car := game.get_node_or_null("PlayerCar") as CharacterBody3D
	if car == null:
		push_error("Canyon03 game smoke test: PlayerCar was not created.")
		quit(1)
		return
	if game.get("canyon_instance") == null:
		push_error("Canyon03 game smoke test: recovered Canyon03 scene was not instantiated.")
		quit(1)
		return
	if not bool(game.get("headless_movement_verified")):
		push_error("Canyon03 game smoke test: forward movement was not verified.")
		quit(1)
		return

	print("ARCADE_DRIVE_SMOKE_TEST_OK: full game loaded Canyon03 and moved the car forward.")
	quit(0)
