extends SceneTree
## Integration of first-shop soil with the gym's independently collected solids.
## Run tools/run_godot.ps1 --headless --path CarpetToy --script ../tools/validate_gym_mixed.gd -- --shop-test
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
var checks := 0
var failures := 0
var game: Node
var debris: Node
var ledger: Node
var saved_state: Dictionary
var saved_bytes: PackedByteArray
var save_path := ""

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GYM MIXED: " + message)

func step(seconds: float) -> void:
	for _tick in ceili(seconds / 0.1): debris.tick(0.1)

func prepare(index: int, helper := false) -> void:
	game.select_rug(index)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._set_practice_helper(helper)
	game.set_physics_process(false)
	debris.set_physics_process(false)

func work(tool: String, start: Vector3, finish: Vector3) -> void:
	game.select_debris_tool(tool)
	debris.begin_at(start)
	debris.move_to(finish, 0.2)
	debris.end_stroke()
	step(0.4)

func check_dirty_modes() -> void:
	for index in [0, 2, 3, 4]:
		prepare(index)
		check(game.soil.surface_clearance() == 0.0, "Dry mode %d starts with the complete first-shop dirty fabric" % index)
		check(debris.carpet_soil == game.soil and not game.soil.simulation_suspended, "Dry mode %d uses the actual production soil controller" % index)
		check(debris.sources[0].model_kind == "carpet_soil" and not debris.get_node("Source00").visible, "Dirt is bonded to the fabric without raised patch geometry")
		check(int(debris.stats().source_counts.mud) == 1 and int(debris.stats().mud_triangle_count) == 0, "Exactly one logical carpet soil ledger replaces generated clumps")
		var mask_before: PackedFloat32Array = game.soil.coverage_values.duplicate()
		for tool: String in ["hammer", "roller", "vacuum", "grab"]:
			work(tool, Vector3(-0.6, 0.072, 0.0), Vector3(0.6, 0.072, 0.0))
		check(game.soil.coverage_values == mask_before, "Hammer, roller, vacuum and grabbing never clean the underlying carpet")
		work("brush", Vector3(-0.8, 0.072, -1.55), Vector3(0.8, 0.072, -1.55))
		check(game.soil.surface_clearance() > 0.0 and game.soil.surface_clearance() < 0.2, "A brush stroke reveals only its swept strip in each dry mode")
		check(game.hud.control("GymBrush").visible and game.hud.control("GymVacuum").visible, "Brush and vacuum stay available underneath hair and crystals")

func check_first_shop_equivalence() -> void:
	prepare(0)
	var strokes := [[Vector3(-0.8, 0.072, -0.7), Vector3(0.8, 0.072, -0.7)], [Vector3(0.8, 0.072, -0.7), Vector3(-0.8, 0.072, -0.7)]]
	for stroke: Array in strokes: work("brush", stroke[0], stroke[1])
	var actual: PackedFloat32Array = game.soil.coverage_values.duplicate()
	var actual_clearance: float = game.soil.surface_clearance()
	game.soil.reset()
	for stroke: Array in strokes:
		game.soil.begin_pass()
		game.soil.stroke(stroke[0], stroke[1], 0.2)
		game.soil.end_pass()
	check(actual == game.soil.coverage_values and is_equal_approx(actual_clearance, game.soil.surface_clearance()), "Gym brush produces exactly the first-shop coverage values for the same passes")
	prepare(0)
	game.select_debris_tool("brush")
	debris.begin_at(Vector3.ZERO)
	step(3.0)
	debris.end_stroke()
	check(game.soil.surface_clearance() == 0.0, "Resting the brush does not erase dirt")

func check_mixed_helper() -> void:
	prepare(4, true)
	var expected := {"mud": 1, "crystal": 5, "hair": 5}
	check(debris.stats().source_counts == expected and int(debris.stats().source_work_total) == 89, "Mixed has a full dirt layer with five crystals and five hair tufts above it")
	var children: int = debris.get_child_count()
	var tools_seen: Dictionary = {}
	for tick in 24000:
		debris.tick(0.1)
		if debris.helper_tool != "": tools_seen[debris.helper_tool] = true
		if debris.completion_awarded: break
	check(debris.completion_awarded and game.soil.surface_clearance() >= 0.999999, "The helper cleans the real carpet mask and completes mixed practice")
	check(int(debris.stats().waste_created) == 217 and int(debris.stats().deposited_count) == 217 and debris.coins == 607, "Every fine, shard and hair is collected once with conserved rewards")
	check(tools_seen.has("brush") and tools_seen.has("hammer") and tools_seen.has("roller") and tools_seen.has("vacuum"), "Helper visibly uses every material's actual tool")
	check(debris.get_child_count() == children, "Full cleaning reuses the source, waste, sack and effect pools")
	var coins: int = debris.coins
	step(5.0)
	check(debris.coins == coins, "Completed practice cannot duplicate rewards")

func run() -> void:
	ledger = root.get_node("ShopState")
	ledger.set_process(false)
	save_path = "res://.godot/gym_carpet_soil_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	check(ledger.reset_progress(), "Create isolated test progress")
	check(not ledger.start_job().is_empty() and ledger.save_state(), "Preserve a disposable active production job")
	saved_state = ledger._capture_state().duplicate(true)
	saved_bytes = FileAccess.get_file_as_bytes(save_path)
	game = load(GYM).instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await process_frame
	debris = game.debris_practice
	game.practice_audio.set_process(false)
	check_dirty_modes()
	check_first_shop_equivalence()
	check_mixed_helper()
	prepare(1)
	check(game.wet_recipe and not debris.active and game.soil.surface_clearance() == 1.0 and game.soil.water_clearance() == 0.0, "Wet practice keeps its clean fabric and independent water stage")
	prepare(4)
	check(game.soil.surface_clearance() == 0.0 and debris.progress() == 0.0, "Returning from wet practice restores all bonded carpet dirt")
	check(ledger._capture_state() == saved_state and FileAccess.get_file_as_bytes(save_path) == saved_bytes, "Gym dirt, tools and helper never alter the production ledger or saved bytes")
	game.free()
	current_scene = null
	await process_frame
	for suffix in ["", ".tmp"]:
		if FileAccess.file_exists(save_path + suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))
	print("GYM_MIXED_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
