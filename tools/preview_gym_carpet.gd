extends SceneTree
## Render the real Gym with isolated saves, through tools/run_godot.ps1.
var game: Node
var debris: Node
var output: String

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Preview requires -- --shop-test")
		quit(2)
		return
	run.call_deferred()

func capture(label: String) -> void:
	game.soil._process(0.0)
	game.update_contract_status()
	await process_frame
	await RenderingServer.frame_post_draw
	var path := output.path_join(label + ".png")
	assert(root.get_texture().get_image().save_png(path) == OK)
	print("GYM_CARPET_CAPTURE ", path)

func prepare(index: int) -> void:
	game.select_rug(index)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._set_practice_helper(false)
	debris.set_physics_process(false)
	game.set_physics_process(false)
	game.practice_audio.set_process(false)
	game.practice_audio.set_active(false)

func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Use a renderer to capture the Gym")
		quit(2)
		return
	root.size = Vector2i(844, 1000)
	root.title = "Gym carpet and hammer preview"
	output = ProjectSettings.globalize_path("res://../artifacts/gym_carpet")
	DirAccess.make_dir_recursive_absolute(output)
	game = load("res://scenes/test/rug_cleaning_gym.tscn").instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await process_frame
	debris = game.debris_practice
	game.practice_design_id = "mint_meadow"
	var definition: Resource = load("res://resources/rugs/mint_meadow.tres")
	game.rugs.assign([definition.duplicate(), definition.duplicate(), definition.duplicate(), definition.duplicate(), definition.duplicate()])
	prepare(4)
	await capture("mixed_dirty_carpet")
	prepare(0)
	game.select_debris_tool("brush")
	for pass_index in 6:
		var from := Vector3(-0.86, 0.072, -0.14 + pass_index % 2 * 0.12)
		var to := Vector3(0.86, 0.072, from.z)
		debris.begin_at(from)
		for sample_index in 40:
			debris.move_to(from.lerp(to, float(sample_index + 1) / 40.0), 0.016)
			debris.tick(0.016)
		debris.end_stroke()
	await capture("brushed_carpet_stripe")
	prepare(2)
	game.select_debris_tool("hammer")
	var crystal: Dictionary = {}
	for source: Dictionary in debris.sources:
		if source.kind == "crystal":
			crystal = source
			break
	debris.begin_at(crystal.position)
	debris.tick(0.04)
	await capture("player_crystal_spark")
	debris.end_stroke()
	prepare(2)
	game._set_practice_helper(true)
	for step in 3600:
		debris.tick(1.0 / 60.0)
		var hit := false
		for source: Dictionary in debris.sources:
			if source.kind == "crystal" and int(source.hp) < 3:
				hit = true
				break
		if hit:
			await capture("helper_crystal_spark")
			break
	game.practice_audio.set_active(false)
	game.free()
	current_scene = null
	quit()
