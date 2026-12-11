extends SceneTree
## Actual Gym/controller cooperation and hands-off completion. Every source is
## worked through public gestures or the real helper clock; no health fixtures.
## Run pinned wrapper with -- --shop-test. Add --helper-capture for rendered PNGs.
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
const MODES := {"mud": 0, "crystals": 2, "hair": 3, "mixed": 4}
# Every dry exercise has the same 192 carpet fines: 128 brush coins + 192 vacuum
# coins + 192 disposal coins, plus a single 25-coin completion bonus. Crystal
# overlays add 12 * (6 strike coins + 4 shards); hair adds 15 * (3 + 1).
const REWARDS := {"mud": 537, "crystals": 657, "hair": 597, "mixed": 607}
const WASTE := {"mud": 192, "crystals": 240, "hair": 207, "mixed": 217}
const WORK_STATES := {"mud": ["brushing"], "crystals": ["brushing", "hammering"], "hair": ["brushing", "rolling"], "mixed": ["brushing", "hammering", "rolling"]}
const WORK_WORD := {"brushing": "Brushing", "hammering": "Breaking", "rolling": "Lifting", "carrying": "Taking", "depositing": "Dropping"}
var checks := 0
var failures := 0
var game: Node
var debris: Node
var ledger: Node
var save_path := ""
var ledger_before: Dictionary
var save_before: PackedByteArray
var node_ids: Array[int] = []
var folder := ""
var captured: Dictionary = {}
var timings: Dictionary = {}
var fixed_delta := 0.1
var partial_probe_count := 0
var partial_probe_seen := false

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Helper validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GYM HELPER: " + message)

func tree_ids(node: Node, output: Array[int]) -> void:
	output.append(node.get_instance_id())
	for child: Node in node.get_children(): tree_ids(child, output)

func assert_pool(message: String) -> void:
	var current: Array[int] = []
	tree_ids(debris, current)
	check(current == node_ids and debris.loose.size() == 480 and debris.sacks.size() == 24, message)

func assert_ledger(message: String) -> void:
	check(ledger._capture_state() == ledger_before, message + " (memory)")
	check(FileAccess.get_file_as_bytes(save_path) == save_before, message + " (disk)")

func step(seconds: float) -> void:
	for _tick in ceili(seconds / fixed_delta):
		debris.tick(fixed_delta)
		game._sync_practice_audio()
		game.practice_audio.tick(fixed_delta)

func restore_harness_focus() -> void:
	# Native test windows can lose desktop focus while frames are captured.
	# Explicit pause/focus assertions run synchronously outside this helper.
	if not game.application_focused:
		game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		game._physics_process(0.0)
		debris.set_physics_process(false)
		game.practice_audio.set_process(false)

func prepare(kind: String, helper: bool = true) -> void:
	game.select_rug(MODES[kind])
	game._set_practice_helper(helper)
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	check(debris.mode == kind and debris.coins == 0 and debris.progress() == 0.0, "Fresh %s exercise has untouched material and no practice reward" % kind)
	check(debris.carpet_soil == game.soil and is_zero_approx(game.soil.surface_clearance()), "Every dry exercise starts with the first shop's actual dirty carpet mask: " + kind)
	check(int(debris.stats().source_counts.mud) == 1 and not debris.get_node("Source00").visible and int(debris.stats().mud_triangle_count) == 0, "Carpet dirt is continuous fabric with no raised mud clump: " + kind)
	check(int(debris.stats().waste_total) == WASTE[kind] and int(debris.stats().expected_coins) == REWARDS[kind], "The planned %s ledger accounts for carpet fines plus its overlays" % kind)

func mouse(point: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = down
	root.push_input(event, true)

func click(button: Button) -> void:
	mouse(button.get_global_rect().get_center(), true)
	mouse(button.get_global_rect().get_center(), false)

func toggle_helper(enabled: bool) -> void:
	if debris.companion_enabled != enabled: click(game.hud.control("GymHelper"))
	step(0.1)
	check(debris.companion_enabled == enabled, "The routed helper button applies its requested state")

func work(tool: String, start: Vector3, end: Vector3) -> void:
	game.select_debris_tool(tool)
	debris.begin_at(start)
	debris.move_to(end, 0.1)
	debris.end_stroke()
	step(0.4)

func helper_carries(kind: String = "") -> bool:
	for sack: Dictionary in debris.sacks:
		if sack.state == "helper_carried" and int(sack.count) > 0 and (kind.is_empty() or sack.kind == kind): return true
	return false

func source_of_kind(kind: String) -> Dictionary:
	for source: Dictionary in debris.sources:
		if source.kind == kind and not source.depleted: return source
	return {}

func capture(label: String) -> void:
	if folder.is_empty(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var path := folder.path_join(label + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Capture helper state " + label)
	print("GYM_HELPER_CAPTURE " + path)
	restore_harness_focus()

func observe(kind: String, prefix: String) -> void:
	var state: String = debris.helper_state
	if state not in WORK_STATES[kind] and state not in ["carrying", "depositing"]: return
	var key := prefix + "_" + state
	if captured.has(key): return
	captured[key] = true
	check(game.hud.control("GymHelper").text.contains(WORK_WORD[state]), "The real HUD reports helper activity: " + state)
	if state in ["brushing", "rolling"]:
		var loop_kind := "brush" if state == "brushing" else "roller"
		check(float(game.practice_audio.debug_stats().loops[loop_kind].target) > 0.0, "Helper work feeds its quiet contact sound: " + loop_kind)
	await capture(key)

func simulate_until(predicate: Callable, budget: float, label: String, kind: String = "", prefix: String = "") -> bool:
	var count := ceili(budget * 10.0)
	for index in count:
		step(0.1)
		if label == "partial_reservoir_resume" and not partial_probe_seen:
			for sack: Dictionary in debris.sacks:
				if sack.kind == "dirt" and int(sack.capacity) == 96 and int(sack.count) == partial_probe_count and sack.state not in ["unused", "deposited"]:
					partial_probe_seen = true
					await capture("player_reservoir_partial_sack")
					break
		if not prefix.is_empty(): await observe(kind, prefix)
		if predicate.call():
			timings[label] = snappedf(float(index + 1) / 10.0, 0.1)
			return true
		if index % 1000 == 999:
			await process_frame
			restore_harness_focus()
	check(false, "%s completes within %.0f simulated seconds; state=%s" % [label, budget, str(debris.stats())])
	return false

func assert_complete(kind: String, label: String) -> void:
	var view: Dictionary = debris.stats()
	check(debris.completion_awarded and is_equal_approx(debris.progress(), 1.0), label + " reaches actual completion")
	check(int(view.sources_remaining) == 0 and int(view.waste_created) == WASTE[kind] and int(view.deposited_count) == WASTE[kind], label + " releases and physically bins every authored piece")
	check(game.soil.surface_coverage_total <= game.soil.COVERAGE_EPSILON and is_equal_approx(game.soil.surface_clearance(), 1.0), label + " brushes every production soil pixel clean")
	check(debris.coins == REWARDS[kind], label + " earns the same exact reward as manual cleaning")
	assert_pool(label + " retains its original bounded nodes and pools")
	assert_ledger(label + " cannot change production progress")

func untouched_completion(kind: String) -> void:
	prepare(kind)
	check(int(debris.stats().source_work_done) == 0 and int(debris.stats().waste_created) == 0, "Untouched %s begins without a release fixture" % kind)
	var done := await simulate_until(func(): return debris.completion_awarded, 600.0, "untouched_" + kind, kind, "untouched_" + kind)
	if not done: return
	assert_complete(kind, "Hands-off " + kind)
	await capture("untouched_" + kind + "_complete")
	for state: String in WORK_STATES[kind] + ["carrying", "depositing"]:
		check(captured.has("untouched_" + kind + "_" + state), "Hands-off %s visibly performs %s" % [kind, state])
	var paid: int = debris.coins
	step(30.0)
	check(debris.coins == paid and int(debris.stats().deposited_count) == WASTE[kind], "An idle completed %s cannot farm repeated material or bonus rewards" % kind)

func hair_at_normal_frame_rate() -> void:
	# Helper roller movement is smaller than the player's input-noise gate at
	# 60 Hz. Keep this real-clock regression separate from broad 0.1s stepping.
	fixed_delta = 1.0 / 60.0
	prepare("hair")
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "untouched_hair_60hz"):
		assert_complete("hair", "Hands-off hair at 60 Hz")
	fixed_delta = 0.1

func player_invalidates_target() -> void:
	prepare("crystals")
	var located := await simulate_until(func(): return debris.stats().get("helper_task", "") == "source" and debris.stats().helper_target_kind == "crystal", 120.0, "find_source_target")
	if not located: return
	var target: int = debris.stats().helper_target_id
	check(target >= 0 and target < debris.sources.size(), "Helper exposes a valid current crystal target")
	if target < 0 or target >= debris.sources.size(): return
	var point: Vector3 = debris.sources[target].position
	game.select_debris_tool("hammer")
	for _hit in 5:
		var screen: Vector2 = game.camera.unproject_position(point)
		mouse(screen, true)
		mouse(screen, false)
		step(0.4)
		if debris.sources[target].depleted: break
	check(debris.sources[target].depleted, "Routed player hammer input can finish the helper's reserved crystal")
	step(1.0)
	var view: Dictionary = debris.stats()
	check(view.helper_task != "source" or int(view.helper_target_id) != target, "The helper abandons a source that the player has already removed")
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "cooperative_crystals"):
		assert_complete("crystals", "Cooperative crystal target invalidation")

func player_job_independence() -> void:
	prepare("mud", false)
	var point: Vector3 = debris.debug_targets().sources[0]
	game.select_debris_tool("vacuum")
	debris.begin_at(point)
	debris.companion_enabled = true
	step(0.4)
	var target: int = debris.stats().helper_target_id
	check(debris.helper_task == "source" and target == 0 and debris.stats().helper_target_position == point, "A nearby stationary player tool does not exclude the helper's nearest dirt job")
	for _tick in 3: debris.tick(0.05)
	check(debris.helper_task == "source" and debris.stats().helper_target_id == target and debris.stats().helper_target_position == point, "Player proximity preserves the current dirt sample while work remains")
	debris.end_stroke()
	for tool: String in ["roller", "grab", "hammer", "brush", "vacuum"]:
		game.select_debris_tool(tool)
		check(debris.helper_task == "source" and debris.stats().helper_target_id == target, "Switching the player's %s tool does not replace the helper's job" % tool)
	game.select_debris_tool("brush")
	debris.begin_at(Vector3(-0.8, 0.072, -1.1))
	debris.move_to(Vector3(-0.2, 0.072, -1.1), 0.2)
	debris.end_stroke()
	debris.tick(0.05)
	check(game.soil.surface_clearance() > 0.0 and debris.helper_task == "source" and debris.stats().helper_target_position == point, "New player progress and loose dirt elsewhere do not steal the helper's current goal")
	prepare("crystals")
	var located := await simulate_until(func():
		var view: Dictionary = debris.stats()
		return debris.helper_state == "walking" and view.helper_task == "source" and view.helper_target_kind == "crystal" and (view.helper_position as Vector3).distance_to(view.helper_target_position) > 0.4,
		120.0, "find_independent_crystal_target")
	if not located: return
	target = debris.stats().helper_target_id
	point = debris.sources[target].position
	game.select_debris_tool("hammer")
	var hp: int = debris.sources[target].hp
	debris.begin_at(point)
	debris.end_stroke()
	debris.tick(0.01)
	check(int(debris.sources[target].hp) == hp - 1 and not debris.sources[target].depleted, "A real player strike partially damages the helper's crystal while the helper is safely away")
	check(debris.helper_task == "source" and debris.stats().helper_target_id == target and debris.helper_state == "walking", "Partial player work preserves the helper's crystal task and approach")
	game.select_debris_tool("vacuum")
	debris.begin_at(point)
	debris.tick(0.05)
	check(debris.helper_task == "source" and debris.stats().helper_target_id == target, "Holding another tool over the reserved crystal does not divert the helper")
	debris.end_stroke()
	assert_ledger("Independent helper jobs and ordinary player input leave production unchanged")

func player_keeps_owned_sack() -> void:
	prepare("hair", false)
	var point: Vector3 = source_of_kind("hair").position
	for _stroke in 2: work("roller", point - Vector3(0.1, 0, 0), point + Vector3(0.1, 0, 0))
	check(int(debris.stats().carried_count) == 1, "The player can reserve one real hair tuft in a carried sack")
	var owned := -1
	for sack: Dictionary in debris.sacks:
		if sack.state == "carried": owned = int(sack.id)
	toggle_helper(true)
	var others_done := await simulate_until(func(): return int(debris.stats().deposited_count) == WASTE.hair - 1, 600.0, "helper_respects_player_sack")
	if not others_done: return
	check(owned >= 0 and debris.sacks[owned].state == "carried" and int(debris.stats().carried_count) == 1 and not debris.completion_awarded, "The helper completes its work without stealing the player's held sack")
	work("grab", debris.debug_targets().bin, debris.debug_targets().bin)
	step(0.5)
	assert_complete("hair", "Shared hair job with player-owned sack")

func interrupt_gathering_and_carry() -> void:
	prepare("crystals")
	var has_pile := await simulate_until(func(): return debris.helper_state == "gathering" and int(debris.stats().get("crystal_pile_count", 0)) > 0, 120.0, "crystal_gathering_pile")
	if not has_pile: return
	var paid: int = debris.coins
	var released: int = debris.stats().waste_created
	await capture("crystal_pile_before_interrupt")
	toggle_helper(false)
	step(2.0)
	check(debris.coins == paid and int(debris.stats().waste_created) == released, "Interrupting crystal gathering preserves its work without paying for the loose pile")
	toggle_helper(true)
	var carrying := await simulate_until(func(): return helper_carries("crystals"), 180.0, "crystal_helper_carries")
	if not carrying: return
	paid = debris.coins
	var before_drop: int = debris.stats().deposited_count
	toggle_helper(false)
	check(not helper_carries() and int(debris.stats().sacks_ground) > 0 and debris.coins == paid and int(debris.stats().deposited_count) == before_drop, "Turning off a loaded helper drops a recoverable sack without a disposal reward")
	await capture("crystal_sack_after_toggle")
	pick_up_transferred_sack("crystals", 48)
	work("grab", debris.debug_targets().bin, debris.debug_targets().bin)
	step(0.5)
	toggle_helper(true)
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "resume_interrupted_crystals"):
		assert_complete("crystals", "Resumed gathering and carried-sack interruption")

func reset_loaded_helper() -> void:
	prepare("hair")
	if not await simulate_until(func(): return helper_carries("hair"), 600.0, "hair_before_reset"): return
	toggle_helper(false)
	pick_up_transferred_sack("hair", 15)
	work("grab", debris.debug_targets().bin, debris.debug_targets().bin)
	step(0.5)
	toggle_helper(true)
	if not await simulate_until(func(): return helper_carries("hair"), 600.0, "hair_loaded_again"): return
	game.reset_rug()
	game._set_practice_helper(false)
	debris.set_physics_process(false)
	step(3.0)
	check(debris.coins == 0 and debris.progress() == 0.0 and int(debris.stats().waste_created) == 0 and int(debris.stats().sack_count) == 0, "Reset discards the old loaded task without delayed coins or waste on the replacement rug")
	assert_pool("Reset retains every preallocated helper and sack node")
	toggle_helper(true)
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "fresh_hair_after_reset"):
		assert_complete("hair", "Fresh hair after interrupting and resetting a loaded helper")

func pick_up_transferred_sack(kind: String, capacity: int) -> void:
	var candidate := -1
	for sack: Dictionary in debris.sacks:
		if sack.state == "ground" and sack.kind == kind:
			candidate = int(sack.id)
			break
	check(candidate >= 0, "An interrupted %s helper leaves a reachable ground sack" % kind)
	if candidate < 0: return
	work("grab", debris.sacks[candidate].position, Vector3(0, debris.SURFACE_Y, 0))
	check(debris.sacks[candidate].state == "carried" and int(debris.sacks[candidate].capacity) == capacity and is_equal_approx(float(debris.sacks[candidate].visual_scale), 1.0), "Player pickup normalizes a helper's %s sack capacity and scale" % kind)

func loose_hair_recovery_fixture() -> void:
	prepare("hair")
	var full := await simulate_until(func():
		for sack: Dictionary in debris.sacks:
			if sack.state == "helper_carried" and int(sack.count) == int(sack.capacity) and int(sack.count) == 5: return true
		return false, 600.0, "full_helper_hair_sack")
	if not full: return
	var point := Vector3.ZERO
	var found := false
	for source: Dictionary in debris.sources:
		if source.kind == "hair" and not source.depleted:
			point = source.position
			found = true
			break
	check(found, "A full helper sack leaves another real hair source for recovery coverage")
	if not found: return
	# Isolated recovery fixture: request two real helper roller strokes while
	# its genuine five-piece sack is full. Source work, released hair, and all
	# rewards still use the normal owner-aware interaction code, without edits.
	for _stroke in 2:
		debris._roll(point - Vector3(0.1, 0, 0), point + Vector3(0.1, 0, 0), "helper")
	step(0.5)
	var loose_hair := false
	for piece: Dictionary in debris.loose:
		if piece.kind == "hair_loose" and piece.state == "loose": loose_hair = true
	check(loose_hair, "Real roller work with a full helper sack leaves recoverable loose hair")
	var targeted := await simulate_until(func(): return debris.stats().helper_task == "loose" and debris.stats().helper_target_kind == "hair", 180.0, "helper_targets_loose_hair")
	check(targeted, "The helper routes loose hair through its dedicated pickup task")
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "loose_hair_recovered"):
		assert_complete("hair", "Loose-hair recovery after a full helper sack")

func partial_reservoir_and_pause() -> void:
	prepare("mud", false)
	for _stroke in 96:
		var point: Vector3 = debris.debug_targets().sources[0]
		work("brush", point - Vector3(0.28, 0, 0), point + Vector3(0.28, 0, 0))
		if int(debris.stats().waste_created) > 0: break
	step(0.5)
	var targets: Array = debris.debug_targets().loose
	check(not targets.is_empty(), "Genuine strokes remove enough bonded carpet dirt to release a partial-intake fixture")
	if targets.is_empty(): return
	work("vacuum", targets[0], targets[0])
	var view: Dictionary = debris.stats()
	check(int(view.reservoir_count) > 0 and int(view.reservoir_count) < int(view.dust_sack_threshold) and int(view.sacks_ground) == 0, "Player vacuum work can leave a genuine reservoir smaller than one sack")
	partial_probe_count = int(view.reservoir_count)
	partial_probe_seen = false
	toggle_helper(true)
	if not await simulate_until(func(): return int(debris.stats().source_work_done) > 1, 60.0, "helper_starts_partial_job"): return
	var frozen: Dictionary = debris.stats().duplicate(true)
	paused = true
	step(3.0)
	paused = false
	check(debris.stats() == frozen, "SceneTree pause freezes helper work, sack contents and source progress")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	frozen = debris.stats().duplicate(true)
	step(3.0)
	check(debris.stats() == frozen and not debris.active, "Focus loss freezes the actual Gym helper and its material state")
	check(game.practice_audio.debug_stats().event_playing == 0, "Focus loss silences helper audio")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._physics_process(0.0)
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	check(debris.active, "Returning focus reactivates the same helper job")
	if await simulate_until(func(): return debris.completion_awarded, 600.0, "partial_reservoir_resume"):
		assert_complete("mud", "Autonomous finish after partial player intake, pause and focus return")
		check(partial_probe_seen, "The player's real partial reservoir ejects a recoverable final sack")
		check(int(debris.stats().reservoir_count) == 0 and int(debris.stats().intake_pending) == 0, "Final helper collection leaves no stranded player reservoir or intake parcel")

func finish() -> void:
	if is_instance_valid(game): game.practice_audio.set_active(false)
	var audio := root.get_node_or_null("GameAudio")
	if audio != null:
		audio.set_process(false)
		audio._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await create_timer(0.15).timeout
	if is_instance_valid(game): game.free()
	current_scene = null
	if audio != null:
		audio.free()
	await create_timer(0.15).timeout
	for suffix: String in ["", ".tmp"]:
		if FileAccess.file_exists(save_path + suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))
	print("GYM_HELPER_TIMINGS ", JSON.stringify(timings))
	print("GYM_HELPER_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func run() -> void:
	ledger = root.get_node("ShopState")
	ledger.set_process(false)
	save_path = "res://.godot/gym_helper_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	check(ledger.reset_progress(), "Helper validation creates isolated progress")
	ledger.cash = 173.0
	check(not ledger.start_job().is_empty() and ledger.save_state(), "Helper validation reserves an existing disposable production job")
	ledger_before = ledger._capture_state().duplicate(true)
	save_before = FileAccess.get_file_as_bytes(save_path)
	root.size = Vector2i(844, 1000)
	if "--helper-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		folder = ProjectSettings.globalize_path("res://../build/gym-helper-validation/screenshots_%d" % OS.get_process_id())
		DirAccess.make_dir_recursive_absolute(folder)
	game = load(GYM).instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await process_frame
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game.set_physics_process(false)
	debris = game.debris_practice
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	tree_ids(debris, node_ids)
	if "--helper-independence-only" in OS.get_cmdline_user_args():
		await player_job_independence()
		await player_invalidates_target()
		assert_ledger("Independent helper jobs leave production unchanged")
		await finish()
		return
	for kind: String in MODES: await untouched_completion(kind)
	await hair_at_normal_frame_rate()
	await player_job_independence()
	await player_invalidates_target()
	await player_keeps_owned_sack()
	await interrupt_gathering_and_carry()
	await reset_loaded_helper()
	await loose_hair_recovery_fixture()
	await partial_reservoir_and_pause()
	assert_ledger("All autonomous practice leaves the real production ledger untouched")
	await finish()
