extends SceneTree
## Real paid-cleaner work, interruption and durable reward integration.
## Run only through the pinned Mono wrapper with -- --shop-test.
const State := preload("res://scripts/shop_state.gd")
const Catalog := preload("res://scripts/avatar_catalog.gd")
const Cleaning := preload("res://scenes/production/rug_cleaning.tscn")
const STEP := 0.1
const COMPLETION_BUDGET := 1200.0
var checks := 0
var failures := 0
var ledger: Node
var game: Node
var save_path := ""
var simulated := 0.0
var work_tools := {}

class PendingVideo extends RefCounted:
	var callback: Callable
	var job := ""
	var nonce := ""
	func is_rewarded_ad_available() -> bool: return true
	func request_verified_reward(id: String, token: String, result: Callable) -> bool:
		job = id
		nonce = token
		callback = result
		return true
	func verify_reward_receipt(_id: String, _token: String, _receipt: Dictionary) -> bool: return false
	func cancel() -> void:
		var result := callback
		callback = Callable()
		result.call(job, nonce, {"status":"cancelled"})

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("AUTONOMOUS CLEANER: " + message)

func frames(count := 2) -> void:
	for _frame in count: await process_frame

func mouse_button(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	root.push_input(event, true)

func mouse_drag(point: Vector2, previous: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - previous
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event, true)

func enter_room() -> void:
	game = Cleaning.instantiate()
	check(game.autonomous_cleaner_enabled, "An authored paid room enables autonomous cleaning by default")
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	# Drive the genuine worker and soil clocks below; do not alter work masks,
	# tool strength, progress totals, finish thresholds, or reward amounts.
	game.set_physics_process(false)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	# Focus resume legitimately re-enables airborne dirt; take ownership of
	# its clock only after that production resume hook has run.
	game.soil.set_physics_process(false)
	await frames(2)
	check(game.paid_contract and game.rug_phase == game.RugPhase.CLEANING and is_instance_valid(game.paid_cleaner), "The real paid workshop exposes its autonomous cleaner on a playable rug")
	check(not is_instance_valid(game.companion) or not game.companion.visible, "Autonomy does not duplicate the cleaner with the old cosmetic rider")

func leave_room() -> void:
	if is_instance_valid(game): game.free()
	game = null
	current_scene = null
	await frames()

func count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children(): count += count_nodes(child)
	return count

func resources(node: Node) -> Array:
	var result: Array = [node.get_instance_id()]
	if node is MeshInstance3D:
		result.append(node.mesh.get_instance_id() if node.mesh != null else 0)
		result.append(node.material_override.get_instance_id() if node.material_override != null else 0)
		for surface in node.mesh.get_surface_count() if node.mesh != null else 0:
			var material: Material = node.get_surface_override_material(surface)
			result.append(material.get_instance_id() if material != null else 0)
	if node is MultiMeshInstance3D:
		result.append(node.multimesh.get_instance_id() if node.multimesh != null else 0)
	for child in node.get_children(): result.append_array(resources(child))
	return result

func numeric_error(a: Variant, b: Variant) -> float:
	if a is Array and b is Array:
		if a.size() != b.size(): return INF
		var worst := 0.0
		for index in a.size(): worst = maxf(worst, numeric_error(a[index], b[index]))
		return worst
	if (a is float or a is int) and (b is float or b is int): return absf(float(a) - float(b))
	return INF

func appearance_contract() -> void:
	var cleaner: Node = game.paid_cleaner
	var body: MeshInstance3D = cleaner._visual.get_node("Body")
	check(cleaner.debug_stats().appearance == ledger.appearance and cleaner._visual.outfit_id == "astral", "The paid worker applies the actual saved Astral outfit")
	check(body.material_override != null and body.material_override.albedo_color.is_equal_approx(Catalog.color_for("mint")), "The worker's actual per-actor body material uses the saved Mint color")
	check(cleaner._beanie.visible and not cleaner._pirate.visible and body.is_ancestor_of(cleaner._beanie), "The saved Beanie is visibly attached to the worker body")
	var pooled := resources(cleaner)
	var population := count_nodes(cleaner)
	check(ledger.set_appearance("coral", "pirate", "teacher"), "A real saved appearance change applies while the worker is present")
	check(body.material_override.albedo_color.is_equal_approx(Catalog.color_for("coral")) and cleaner._pirate.visible and not cleaner._beanie.visible and cleaner._visual.outfit_id == "teacher", "Actual worker material, pooled hat and garment respond to the saved appearance signal")
	check(ledger.set_appearance("mint", "beanie", "astral"), "Restore the dressed Mint and Beanie worker through the normal appearance transaction")
	check(resources(cleaner) == pooled and count_nodes(cleaner) == population, "Live appearance changes reuse the worker's original body, hats, garments and effect resources")

func state_of_work() -> Dictionary:
	var stats: Dictionary = game.paid_cleaner.debug_stats()
	return {"position":stats.position, "work":stats.work, "strokes":stats.strokes,
		"coverage":game.soil.mask.get_data(), "surface":game.soil.surface_clearance(),
		"job":ledger.active_job_id, "cash":ledger.cash, "jobs":ledger.manual_jobs}

func step(delta := STEP) -> void:
	game.autonomous_cleaner_tick(delta)
	if not paused and not game.soil.simulation_suspended:
		# Keep real thrown dirt at its normal 60 Hz integration, even though the
		# public worker clock is stepped in bounded .1-second chunks.
		for _substep in 6: game.soil._physics_process(delta / 6.0)
	game.soil.set_physics_process(false)
	game.soil._process(0.0)
	var stats: Dictionary = game.paid_cleaner.debug_stats()
	if float(stats.work) > 0.0: work_tools[int(stats.tool)] = true
	simulated += delta

func advance(seconds: float) -> void:
	for tick in ceili(seconds / STEP):
		step()
		if tick % 5 == 4: await process_frame
	await process_frame

func check_frozen(label: String, allow_presentation_motion := false) -> void:
	var before := state_of_work()
	await advance(1.0)
	var after := state_of_work()
	if allow_presentation_motion:
		before.erase("position")
		after.erase("position")
	check(after == before, label + (" permits only presentation movement while strokes, pixels and paid accounting stay frozen" if allow_presentation_motion else " freezes real worker movement, strokes, carpet pixels and paid accounting"))
	check(not str(game.paid_cleaner.debug_stats().paused_reason).is_empty(), label + " exposes a paused reason")

func finish_one(label: String, wet_fixture := false) -> void:
	var target: int = ledger.manual_jobs + 1
	var job: String = ledger.active_job_id
	var quote: float = ledger.current_job_full_reward()
	var already_paid: float = ledger._branch().job_cleaning_paid
	var starting_cash: float = ledger.cash
	var initial_surface: float = game.soil.surface_clearance()
	var initial_mask := hash(game.soil.mask.get_data())
	var water_cycles := {}
	var extraction_cycles := {}
	var elapsed := 0.0
	while ledger.manual_jobs < target and elapsed < COMPLETION_BUDGET:
		step()
		if wet_fixture:
			if game.soil.water_clearance() > 0.0: water_cycles[int(game.soil.wash_cycle)] = true
			if game.soil.extraction_clearance() > 0.0: extraction_cycles[int(game.soil.wash_cycle)] = true
		elapsed += STEP
		if int(round(elapsed / STEP)) % 5 == 0: await process_frame
	check(ledger.manual_jobs == target, label + " finishes a real carpet within %.0f simulated seconds" % COMPLETION_BUDGET)
	if ledger.manual_jobs != target:
		print("AUTONOMOUS_STALLED ", game.paid_cleaner.debug_stats(), " surface=", game.soil.surface_clearance(), " debris=", game.soil.unique_clearance())
		return
	check(ledger.active_job_id != job and game.replacement_job_id == ledger.active_job_id, label + " commits one completion and its replacement reservation atomically")
	check(game.completed_full_restore and game.completed_fraction >= State.PERFECT_COMPLETION_THRESHOLD, label + " reaches the genuine full-restoration threshold")
	if wet_fixture:
		check(game.soil.wash_cycle == 2 and game.soil.water_stage_complete() and game.soil.extraction_stage_complete(), "The future wet-recipe fixture reaches its actual third soaked and extracted rinse")
		check(water_cycles.size() == 3 and extraction_cycles.size() == 3 and work_tools.has(2) and work_tools.has(1), "Real landed water and squeegee extraction progress in every wet round")
	else:
		check(game.soil.surface_clearance() > initial_surface and hash(game.soil.mask.get_data()) != initial_mask, label + " actually removes carpet pixels without changing source health in the fixture")
	check(is_equal_approx(ledger.cash - starting_cash, quote - already_paid) and is_equal_approx(float(ledger.completed_rewards[job].amount), quote), label + " pays the exact quoted carpet total once, including earlier cleaning installments")
	var cash: float = ledger.cash
	var jobs: int = ledger.manual_jobs
	check(ledger.complete_and_start_next_job(job, game._payment_snapshot()).is_empty(), label + " rejects a duplicate completion with the old carpet ID")
	game.finish_rug()
	check(ledger.cash == cash and ledger.manual_jobs == jobs, label + " repeated finish callbacks cannot farm the committed carpet")
	print("AUTONOMOUS_COMPLETION ", label, " seconds=", snappedf(elapsed, 0.1), " quote=", quote, " tools=", work_tools.keys())
	# The normal no-animation scene callback advances after the actual vacuum.
	var tail := 0.0
	var settled_work: float = game.paid_cleaner.debug_stats().work
	var settled_strokes: int = game.paid_cleaner.debug_stats().strokes
	var no_presentation_work := true
	while (game.contract_finished or game.contract_job_id != ledger.active_job_id) and tail < 8.0:
		step()
		no_presentation_work = no_presentation_work and float(game.paid_cleaner.debug_stats().work) == settled_work and int(game.paid_cleaner.debug_stats().strokes) == settled_strokes
		tail += STEP
		await process_frame
	check(no_presentation_work, label + " clears the presentation space without extra cleaning strokes or work")
	check(not game.contract_finished and game.contract_job_id == ledger.active_job_id and game.rug_phase == game.RugPhase.CLEANING, label + " reaches the next playable rug through the production vacuum and replacement path")
	check(ledger.cash == cash and ledger.manual_jobs == jobs, label + " presentation and replacement arrival grant no extra reward")

func lifecycle_and_cooperation() -> void:
	var head: Vector2 = game.soil.head_half
	var startup := 0.0
	while (float(game.paid_cleaner.debug_stats().work) <= 0.0 or game.soil.surface_clearance() <= 0.0) and startup < 30.0:
		await advance(0.5)
		startup += 0.5
	check(float(game.paid_cleaner.debug_stats().work) > 0.0 and game.soil.surface_clearance() > 0.0, "The untouched starter-strength cleaner walks and removes genuine surface dirt")
	check(game.soil.head_half == head, "Helper strokes restore the player's owned brush width")
	check(not game.brush.visible, "The full-size player brush stays hidden during autonomous work")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await check_frozen("Focus loss")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await advance(0.5)
	game.hud.open_upgrades()
	await check_frozen("The real purchase drawer")
	game.hud.close_upgrades()
	await advance(0.5)
	var video := PendingVideo.new()
	check(ledger.register_reward_ad_provider(video) and ledger.request_carpet_reward_ad(ledger.active_job_id), "A real disposable provider starts the current carpet's rewarded-video pause")
	await frames()
	await check_frozen("Rewarded-video waiting")
	video.cancel()
	await frames()
	await advance(0.5)
	paused = true
	await check_frozen("SceneTree pause")
	paused = false
	var phase: int = game.rug_phase
	game.rug_phase = game.RugPhase.ARRIVING
	await check_frozen("Rug arrival", true)
	game.rug_phase = phase
	await advance(0.5)
	var contact: Vector2 = game.camera.unproject_position(Vector3(0.0, game.CARPET_PLANE_Y, 0.0))
	mouse_button(contact, true)
	await frames(1)
	check(game.brush_dragging, "An actual routed mouse pickup starts player cleaning alongside the autonomous worker")
	check(game.brush.visible, "Manual contact reveals the full-size player brush")
	await check_frozen("Player brush ownership")
	var before: float = game.soil.surface_clearance()
	var next: Vector2 = game.camera.unproject_position(Vector3(0.0, game.CARPET_PLANE_Y, 0.8))
	mouse_drag(next, contact)
	mouse_button(next, false)
	await frames(1)
	check(not game.brush.visible, "Manual release hides the full-size player brush again")
	check(game.soil.surface_clearance() > before, "A real player stroke still removes dirt while the cleaner cooperates")
	check(game._flush_cleaning_earnings(), "Shared player and helper removal commits through the existing cleaning ledger")
	var paid: float = ledger.cash
	check(game._flush_cleaning_earnings() and ledger.cash == paid, "The shared high-watermark never pays the same work twice")
	ledger._save_enabled = false
	check(not game._flush_cleaning_earnings() and game.contract_save_failed, "A real failed cleaning write exposes the save-failure gate")
	await check_frozen("Failed durable save")
	ledger._save_enabled = true
	check(game._flush_cleaning_earnings() and not game.contract_save_failed, "A successful retry releases the existing save-failure gate")
	var work: float = game.paid_cleaner.debug_stats().work
	var resume := 0.0
	while float(game.paid_cleaner.debug_stats().work) <= work and resume < 10.0:
		await advance(0.5)
		resume += 0.5
	check(float(game.paid_cleaner.debug_stats().work) > work, "The same cleaner resumes work after interruption and manual cooperation")

func cold_reload() -> void:
	await advance(4.0)
	var startup := 0.0
	while game.soil.surface_clearance() <= 0.0 and startup < 30.0:
		await advance(0.5)
		startup += 0.5
	check(game.soil.surface_clearance() > 0.0 and game.soil.surface_clearance() < State.MANUAL_COMPLETION_THRESHOLD, "The reload fixture contains genuinely removed pixels on an unfinished carpet")
	check(game._flush_cleaning_earnings() and game.save_contract_progress(), "A genuinely partly cleaned autonomous carpet checkpoints normally")
	var cash: float = ledger.cash
	var jobs: int = ledger.manual_jobs
	var job: String = ledger.active_job_id
	var rug: String = ledger.active_rug_id
	await leave_room()
	var snapshot: Dictionary = ledger.job_snapshot.duplicate(true)
	ledger.free()
	ledger = State.new()
	ledger.name = "ShopState"
	ledger._save_path = save_path
	root.add_child(ledger)
	await frames()
	check(ledger.cash == cash and ledger.manual_jobs == jobs and ledger.active_job_id == job and ledger.active_rug_id == rug, "A cold ledger load preserves money, completion count and the same unfinished reservation with no offline income")
	await enter_room()
	var restored: Dictionary = game.soil.make_snapshot()
	for key: String in ["rug_id", "coverage", "positions", "credited", "growth"]:
		if snapshot.has(key):
			# Godot distinguishes typed Array[float] from JSON's untyped Array.
			# Compare numeric values; only growth's JSON double roundoff may
			# differ below1e-12. Pixel coverage and physical positions stay exact.
			var equivalent: bool = restored.get(key) == snapshot[key]
			if key in ["positions", "growth"]:
				var error := numeric_error(restored.get(key), snapshot[key])
				equivalent = error <= (0.000000000001 if key == "growth" else 0.0)
				if not equivalent: print("AUTONOMOUS_RESTORE_ERROR ", key, " max=%.18f" % error)
			check(equivalent, "Autonomous re-entry restores the saved " + key)
	check(ledger.cash == cash and ledger.manual_jobs == jobs, "Restoring the visible cleaner grants no extra money or completed job")

func mastery_use() -> void:
	# Fund only this isolated fixture; purchases, actual work and completion use
	# production methods rather than setting tool/mastery flags directly.
	ledger.cash = 1000000000.0
	check(ledger.save_state(), "The max-tool fixture durably funds its isolated purchases")
	for _upgrade in 4: check(ledger.buy_tool_upgrade(), "Purchase the next owned brush through the ledger")
	check(int(ledger._branch().tool_level) == 4 and not bool(ledger._branch().job_final_tool_used), "Ownership alone cannot count as use of the final brush")
	game._sync_progression()
	var startup := 0.0
	while not bool(ledger._branch().job_final_tool_used) and startup < 30.0:
		await advance(0.5)
		startup += 0.5
	check(bool(ledger._branch().job_final_tool_used), "Actual autonomous removal notes use of the owned final brush")
	var jobs: int = ledger._branch().final_tool_jobs
	await finish_one("final_owned_brush")
	check(int(ledger._branch().final_tool_jobs) == jobs + 1, "A fully cleaned autonomous rug advances final-tool mastery exactly once")

func future_wet_recipe() -> void:
	# Only six dry paid stores currently ship. This local developer fixture
	# exercises the existing future water-only recipe on the genuine paid room,
	# without claiming that it validates a released wet-store economy.
	game.wet_recipe = true
	game.water_only_recipe = true
	game.soil.set_recipe(true, true)
	game._ensure_wet_runtime()
	game._sync_wet_runtime_state()
	game.select_tool(2)
	game.soil.set_physics_process(false)
	work_tools.clear()
	check(game.selected_tool == 2 and game.soil.water_clearance() == 0.0 and game.soil.extraction_clearance() == 0.0, "The future wet-recipe developer fixture begins with genuine empty water and extraction masks")
	await finish_one("future_wet_recipe_developer_fixture", true)

func cleanup() -> void:
	var audio := root.get_node_or_null("GameAudio")
	if audio != null: audio._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	if is_instance_valid(game): await leave_room()
	await frames()
	await create_timer(0.15).timeout
	for suffix: String in ["", ".tmp"]:
		if FileAccess.file_exists(save_path + suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))

func run() -> void:
	ledger = root.get_node("ShopState")
	save_path = "res://.godot/autonomous_cleaner_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	check(ledger.reset_progress(), "Autonomous paid-room validation uses a disposable current save")
	check(ledger.set_appearance("mint", "beanie", "astral"), "The actual paid cleaner uses a saved dressed appearance")
	await enter_room()
	if not is_instance_valid(game.paid_cleaner):
		await leave_room()
		quit(1)
		return
	appearance_contract()
	if "--autonomy-wet-only" in OS.get_cmdline_user_args():
		await future_wet_recipe()
		await cleanup()
		print("AUTONOMOUS_WET_VALIDATION %d checks, %d failures" % [checks, failures])
		quit(0 if failures == 0 else 1)
		return
	if "--autonomy-reload-only" in OS.get_cmdline_user_args():
		await cold_reload()
		await cleanup()
		print("AUTONOMOUS_RELOAD_VALIDATION %d checks, %d failures" % [checks, failures])
		quit(0 if failures == 0 else 1)
		return
	var population := count_nodes(game.paid_cleaner)
	var pooled := resources(game.paid_cleaner)
	await lifecycle_and_cooperation()
	await finish_one("starter_cooperative")
	await finish_one("starter_untouched_second")
	check(count_nodes(game.paid_cleaner) == population and resources(game.paid_cleaner) == pooled, "Walking, work, lifecycle changes and two paid carpets reuse the fixed helper geometry/resources")
	await cold_reload()
	await mastery_use()
	await leave_room()
	await enter_room()
	await future_wet_recipe()
	await cleanup()
	print("AUTONOMOUS_CLEANER_VALIDATION %d checks, %d failures; simulated=%.1fs" % [checks, failures, simulated])
	quit(0 if failures == 0 else 1)
