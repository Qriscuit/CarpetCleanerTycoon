extends SceneTree
## Actual production defaults; no camera/pitch override in the preview.
const RoomRules = preload("res://scripts/room_upgrades.gd")
const FOLDER := "res://../art/renders/diorama_layout"
var ledger: Node
var game: Node
var save_path := ""
var captures := 0

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		push_error("Use a real renderer and -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func settle() -> void:
	for _frame: int in range(6):
		await process_frame
		await RenderingServer.frame_post_draw

func capture(label: String, size: Vector2i) -> void:
	root.size = size
	game.frame_carpet()
	await settle()
	game.frame_carpet()
	await settle()
	var path := ProjectSettings.globalize_path(FOLDER.path_join("%s_%dx%d.png" % [label, size.x, size.y]))
	root.get_texture().get_image().save_png(path)
	print("DIORAMA_CAPTURE ", path, " pitch=", game.room_view_pitch_from_top, " yaw=", game.room_view_yaw_degrees)
	captures += 1

func warm_worker() -> void:
	# Step the production worker and actual soil through normal work, leaving
	# its default scale/strength and the carpet's masks/rewards untouched.
	game.set_physics_process(false)
	game.soil.set_physics_process(false)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	for tick: int in range(900):
		game.autonomous_cleaner_tick(0.1)
		if not game.soil.simulation_suspended:
			for _substep: int in range(6): game.soil._physics_process(1.0 / 60.0)
		game.soil.set_physics_process(false)
		game.soil._process(0.0)
		var stats: Dictionary = game.paid_cleaner.debug_stats()
		if str(stats.state) == "working" and absf(stats.position.x) < 0.4 and absf(stats.position.z) < 0.65 and game.soil.surface_clearance() > 0.035:
			print("DIORAMA_WORKER ", stats, " surface_clearance=", game.soil.surface_clearance())
			return
		if tick % 5 == 4: await process_frame
	push_error("Worker did not reach a visible real cleaning pose within the preview budget.")

func run() -> void:
	ledger = root.get_node("ShopState")
	ledger.set_process(false)
	save_path = "res://.godot/diorama_preview_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	for maxed: bool in [false, true]:
		ledger.reset_progress()
		ledger.room_upgrade_view("floor")
		var branch: Dictionary = ledger._branch()
		if maxed:
			for category: String in RoomRules.IDS:
				branch.room_upgrades[category] = RoomRules.Progression.room_level_cap(1)
			branch.payout_level = RoomRules.total_levels(branch.room_upgrades)
		ledger.cash = 10000.0
		ledger.save_state()
		game = load("res://scenes/production/rug_cleaning.tscn").instantiate()
		game.animate_rug_changes = false
		game.autonomous_cleaner_enabled = true
		root.add_child(game)
		current_scene = game
		await settle()
		await warm_worker()
		for size: Vector2i in [Vector2i(390, 844), Vector2i(844, 390)]:
			await capture("maxed" if maxed else "starter", size)
		if maxed:
			game.room.layout.plants_scale = Vector3(1.07, 1.2, 1.02)
			game.room.layout.railings_scale = Vector3(1.02, 1.35, 0.90)
			game.room.layout.window_scale = Vector3(1.05, 1.08, 1)
			game.room.layout.window_position = Vector3(0, 0.015, -0.06)
			await capture("edited_features", Vector2i(390, 844))
		game.free()
		game = null
		current_scene = null
		await process_frame
	root.get_node("GameAudio")._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	for suffix: String in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(save_path + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))
	print("DIORAMA_PREVIEW ", captures, " captures")
	quit()
