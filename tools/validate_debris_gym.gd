extends SceneTree
## Real Gym integration using disposable saves. Run through tools/run_godot.ps1:
## --headless --path CarpetToy --script ../tools/validate_debris_gym.gd -- --shop-test
## Omit --headless to include renderer-dependent input and layout checks.
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
const SackVisual := preload("res://scripts/gym_sack_visual.gd")
const EXERCISES := {0: "mud", 2: "crystals", 3: "hair"}
const RELEASE_TOOLS := {"mud": "brush", "crystals": "hammer", "hair": "roller"}
var checks := 0
var failures := 0
var game: Node
var debris: Node
var ledger: Node
var save_path := ""
var saved_state: Dictionary
var saved_bytes: PackedByteArray
var reward_events := 0
var completed_events := 0
var capture_folder := ""
var mode_rewards: Dictionary = {}
var controller_child_count := 0

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Debris Gym validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("DEBRIS GYM: " + message)

func settle() -> void:
	await process_frame
	if is_instance_valid(game):
		game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await process_frame
	await process_frame

func signal_argument_count(node: Node, signal_name: StringName) -> int:
	for definition: Dictionary in node.get_signal_list():
		if definition.name == signal_name:
			return definition.args.size()
	return 0

func on_rewarded() -> void:
	reward_events += 1

func on_completed() -> void:
	completed_events += 1

func targets() -> Dictionary:
	return debris.debug_targets()

func advance(seconds: float) -> void:
	# The controller uses the same bounded physics clock during normal play.
	for _step in ceili(seconds / 0.1):
		debris.tick(0.1)
		if is_instance_valid(game.practice_audio): game.practice_audio.tick(0.1)

func work(tool: String, from: Vector3, to: Vector3, seconds := 0.2) -> void:
	if debris.selected_tool != tool: game.select_debris_tool(tool)
	debris.begin_at(from)
	debris.move_to(to, seconds)
	debris.end_stroke()
	advance(0.4)

func release_all() -> void:
	# Clear the actual solid targets first, then brush every pixel of fabric.
	for source: Dictionary in debris.sources:
		if source.kind == "mud": continue
		var point: Vector3 = source.position
		for _pass in 8:
			if source.depleted: break
			work("hammer" if source.kind == "crystal" else "roller", point - Vector3(0.06, 0, 0), point + Vector3(0.06, 0, 0), 0.25)
	for _pass in 30:
		if game.soil.surface_clearance() >= 0.999999: break
		for row in 20:
			var z := lerpf(-1.68, 1.68, float(row) / 19.0)
			work("brush", Vector3(-1.1, 0.072, z), Vector3(0.94, 0.072, z), 0.4)
	check(targets().get("sources", []).is_empty(), "Valid strokes release every solid and all carpet dirt")

func collect_all() -> void:
	# Fine material and large piles take their respective collection paths.
	for _pass in 30:
		var remaining: Dictionary = targets()
		var fine: Array = remaining.get("loose", [])
		var ground_sacks: Array = remaining.get("sacks", [])
		var bin: Vector3 = remaining.bin
		if int(debris.stats().carried_count) > 0:
			work("grab", bin, bin)
		if fine.is_empty() and ground_sacks.is_empty():
			advance(0.6)
			if int(debris.stats().deposited_count) == int(debris.stats().waste_total): return
			continue
		for piece: Dictionary in debris.loose:
			if piece.state in ["loose", "helper_pile"]:
				work("vacuum" if piece.kind == "dirt" else "grab", piece.position, bin, 0.25)
		if not ground_sacks.is_empty():
			game.select_debris_tool("grab")
			debris.begin_at(ground_sacks[0])
			for point: Vector3 in ground_sacks: debris.move_to(point, 0.1)
			debris.move_to(bin, 0.1)
			debris.end_stroke()
			advance(0.7)
	check(false, "Released waste can all be collected through vacuum/grab and the bin")

func vacuum_all_fine() -> void:
	for _pass in 5:
		var points: Array = targets().get("loose", [])
		for point: Vector3 in points: work("vacuum", point, point)
		advance(1.0)
		if int(debris.stats().loose_fine) == 0 and int(debris.stats().intake_pending) == 0 and int(debris.stats().reservoir_count) == 0:
			return
	check(false, "Vacuum intake transfers every fine into a sack without stranding a reservoir")

func assert_ledger_unchanged(message: String) -> void:
	check(ledger._capture_state() == saved_state, message + " (ledger)")
	check(FileAccess.get_file_as_bytes(save_path) == saved_bytes, message + " (saved bytes)")

func check_sack_art_and_shapes() -> void:
	for kind: String in ["dirt", "crystals", "hair"]:
		for size: String in ["small", "full"]:
			var texture := load("res://assets/ui/gym_sacks/%s_%s.png" % [kind, size]) as Texture2D
			check(texture != null, "Imported sack art exists: " + kind + "_" + size)
			if texture == null: continue
			check(texture.get_width() <= 512 and texture.get_height() <= 512, "Sack art stays within the mobile texture budget: " + kind + "_" + size)
			var picture := texture.get_image()
			if picture.is_compressed(): picture.decompress()
			var opaque_center := picture.get_pixel(picture.get_width() / 2, picture.get_height() / 2).a > 0.25
			var transparent_border := picture.get_pixel(0, 0).a < 0.05 and picture.get_pixel(picture.get_width() - 1, picture.get_height() - 1).a < 0.05
			check(opaque_center and transparent_border, "Sack art contains painted pixels and a transparent background: " + kind + "_" + size)
		var visual := SackVisual.new()
		game.add_child(visual)
		visual.set_contents(kind, 1, 100)
		var small: Dictionary = visual.visual_state()
		visual.set_contents(kind, 90, 100)
		for _frame in 10: visual.animate_carried(0.1, Vector3(2, 0, 0))
		var full: Dictionary = visual.visual_state()
		check(small.art == kind + "_small" and full.art == kind + "_full", "Filling chooses the appropriate small/full painted sack: " + kind)
		check(float(full.target_scale) > float(small.target_scale) and float(full.scale) > float(small.scale), "The sack visibly grows as its contents increase: " + kind)
		visual.free()
	game.select_rug(0)
	debris.companion_enabled = false
	check(debris.sources.size() == 1 and debris.sources[0].model_kind == "carpet_soil", "Dirt uses the first-shop fabric mask instead of generated patch meshes")
	check(not debris.get_node("Source00").visible and game.soil.surface_clearance() == 0.0, "The whole dirty fabric starts covered without a raised dirt mesh")
	var budget: Dictionary = debris.stats()
	check(int(budget.waste_total) == 192 and int(budget.pooled_visuals) == 480, "The carpet plans all 192 fines inside a bounded 480-slot pool")

func mouse_event(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = pressed
	root.push_input(event, true)

func screen_drag(from: Vector3, to: Vector3, touch: bool) -> void:
	var a: Vector2 = game.camera.unproject_position(from)
	var b: Vector2 = game.camera.unproject_position(to)
	if touch:
		# The Gym keeps the working head above the finger, with its own offset.
		var offset: Vector2 = game.TOUCH_CONTACT_OFFSET * 0.55
		a -= offset
		b -= offset
		var press := InputEventScreenTouch.new()
		press.index = 0
		press.position = a
		press.pressed = true
		root.push_input(press, true)
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = b
		drag.relative = b - a
		root.push_input(drag, true)
		press = InputEventScreenTouch.new()
		press.index = 0
		press.position = b
		press.pressed = false
		root.push_input(press, true)
	else:
		mouse_event(a, true)
		var motion := InputEventMouseMotion.new()
		motion.position = b
		motion.global_position = b
		motion.relative = b - a
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion, true)
		mouse_event(b, false)

func capture(label: String) -> void:
	if capture_folder.is_empty(): return
	await settle()
	await RenderingServer.frame_post_draw
	var path := capture_folder.path_join(label + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Save renderer preview " + label)
	print("DEBRIS_GYM_CAPTURE " + path)

func visible_player_tools() -> int:
	var count := 0
	for child: Node in debris.get_children():
		if str(child.name).begins_with("Player") and child is Node3D and (child as Node3D).visible:
			count += 1
	return count

func check_routed_input() -> void:
	game.select_rug(0)
	debris.companion_enabled = false
	game.select_debris_tool("brush")
	var first: Vector3 = targets().sources[0]
	check(visible_player_tools() == 0, "The selected player tool rests out of view")
	var screen: Vector2 = game.camera.unproject_position(first)
	mouse_event(screen, true)
	check(visible_player_tools() == 1, "Pressing shows one working player tool")
	await capture("mud_brush_contact")
	mouse_event(screen, false)
	check(visible_player_tools() == 0, "Releasing hides the working player tool")
	var before: int = debris.stats().source_work_done
	for _stroke in 16:
		screen_drag(first - Vector3(0.09, 0, 0), first + Vector3(0.09, 0, 0), false)
		if int(debris.stats().source_work_done) > before: break
	check(int(debris.stats().source_work_done) > before and not game.brush_dragging, "Routed mouse strokes loosen mud and close on release")
	check(game.soil.surface_clearance() < 0.2 and int(debris.stats().sources_remaining) > 0, "Local brush strokes leave the remote carpet dirty")
	var was_oblique: bool = game.camera_oblique
	var camera_button := game.hud.control("GymCameraAngle") as Button
	mouse_event(camera_button.get_global_rect().get_center(), true)
	mouse_event(camera_button.get_global_rect().get_center(), false)
	check(game.camera_oblique != was_oblique, "The real camera button changes the play view")
	advance(0.1)
	mouse_event(camera_button.get_global_rect().get_center(), true)
	mouse_event(camera_button.get_global_rect().get_center(), false)
	check(game.camera_oblique == was_oblique, "The camera button returns to the original view without resetting work")
	game.select_rug(3)
	debris.companion_enabled = false
	game.select_debris_tool("roller")
	first = debris.sources[1].position
	before = debris.stats().source_work_done
	for _stroke in 3:
		screen_drag(first - Vector3(0.10, 0, 0), first + Vector3(0.10, 0, 0), true)
	check(int(debris.stats().source_work_done) > before and not game.brush_dragging and game.active_touch == -1, "Routed touch strokes lift hair and release their pointer")

func inspect_and_merge_mud_sacks() -> void:
	var view: Dictionary = debris.stats()
	check(int(view.sacks_ground) == 8 and int(view.reservoir_count) == 0 and int(view.intake_pending) == 0, "192 fines eject eight complete 24-piece dust sacks")
	var exact_threshold := true
	for sack: Dictionary in debris.sacks:
		if sack.state == "ground": exact_threshold = exact_threshold and int(sack.count) == int(view.dust_sack_threshold)
	check(exact_threshold and int(view.deposited_count) == 0, "Sack ejection preserves all contents and grants no disposal credit")
	check(int(view.fine_visible_count) == 0 and not bool(view.fine_batch_visible), "Collected fines leave no stale MultiMesh instances")
	var points: Array = targets().sacks
	if points.is_empty(): return
	var first_sack := -1
	for sack: Dictionary in debris.sacks:
		if sack.state == "ground":
			first_sack = int(sack.id)
			break
	var small_visual: Dictionary = debris.get_node("WasteSack%02d" % first_sack).visual_state()
	game.select_debris_tool("grab")
	debris.begin_at(points[0])
	for point: Vector3 in points: debris.move_to(point, 0.1)
	debris.end_stroke()
	advance(0.2)
	view = debris.stats()
	check(int(view.carried_sack_count) == 1 and int(view.carried_count) == 96, "Dragging over dust sacks merges into one sack capped at 96 fines")
	for sack: Dictionary in debris.sacks:
		if sack.state == "carried":
			var full_visual: Dictionary = debris.get_node("WasteSack%02d" % int(sack.id)).visual_state()
			check(small_visual.art == "dirt_small" and full_visual.art == "dirt_full" and float(full_visual.target_scale) > float(small_visual.target_scale), "Merging changes the actual sack art and its visible size")
	present_held_sack()
	await capture("mud_merged_sack")
	debris.begin_at(targets().bin)
	debris.end_stroke()
	check(int(debris.stats().deposited_count) == 0, "Moving a full sack to the bin waits for its arrival animation")
	advance(0.7)
	check(int(debris.stats().deposited_count) == 96 and not debris.completion_awarded, "Bin arrival pays the 96-piece sack once while the remaining waste stays unfinished")

func fill_crystal_sack() -> void:
	var points: Array = []
	for piece: Dictionary in debris.loose:
		if piece.kind == "shard" and piece.state == "loose": points.append(piece.position)
	if points.is_empty(): return
	game.select_debris_tool("grab")
	debris.begin_at(points[0])
	for point: Vector3 in points: debris.move_to(point, 0.1)
	debris.end_stroke()
	advance(0.2)
	check(int(debris.stats().carried_sack_count) == 1 and int(debris.stats().carried_count) == 48, "All 48 crystal shards fit into one growing sack")
	present_held_sack()
	await capture("crystals_sack_full")

func present_held_sack() -> void:
	# Keep the visual proof away from the outlet stack and previous tool head.
	game.select_debris_tool("grab")
	debris.begin_at(Vector3(-0.10, debris.SURFACE_Y, 0.12))
	debris.move_to(Vector3(0.0, debris.SURFACE_Y, 0.05), 0.1)
	debris.end_stroke()
	advance(0.5)

func check_exercise(index: int, kind: String) -> void:
	game.select_rug(index)
	debris.companion_enabled = false
	reward_events = 0
	completed_events = 0
	check(debris.active and debris.mode == kind, "%s selects its live debris exercise" % kind)
	check(debris.progress() == 0.0 and not debris.completion_awarded, "%s starts with outstanding source material" % kind)
	check(not game.paid_contract and game.practice_only, "%s remains a practice exercise" % kind)
	await capture(kind + "_start")
	var source_points: Array = targets().get("sources", [])
	check(not source_points.is_empty(), "%s has actual source targets" % kind)
	if source_points.is_empty(): return
	check(debris.coins == 0, "%s resets its local practice wallet" % kind)
	var first: Vector3 = source_points[0] if kind == "mud" else debris.sources[1].position
	if kind == "crystals":
		debris.set_tool("brush")
		debris.begin_at(first - Vector3(0.4, 0, 0))
		debris.move_to(first + Vector3(0.4, 0, 0), 0.2)
		var brush: Node3D = debris.get_node("PlayerBrush")
		check(brush.position.x < first.x - 0.18 and int(debris.sources[1].hp) == 3, "An intact crystal stops the actual brush head without taking brush damage")
		debris.end_stroke()
		debris.set_tool("hammer")
		debris.begin_at(first)
		var first_hit: int = debris.sources[1].hp
		for _event in 12: debris.move_to(first, 0.016)
		check(first_hit == 2 and int(debris.sources[1].hp) == first_hit, "Pointer-event frequency cannot bypass the hammer strike interval")
		advance(0.4)
		check(int(debris.sources[1].hp) == first_hit, "Holding the hammer cannot cause another strike")
		debris.end_stroke()
	var before_progress: float = debris.progress()
	var before_coins: int = debris.coins
	work("vacuum", first, first + Vector3(0.08, 0, 0))
	check(debris.progress() == before_progress and debris.coins == before_coins, "Vacuum cannot erase unreleased %s" % kind)
	release_all()
	check(targets().get("sources", []).is_empty(), "%s sources turn into collectible waste" % kind)
	var released: Dictionary = targets()
	check(not released.get("loose", []).is_empty() or not released.get("piles", []).is_empty() or int(debris.stats().carried_count) > 0, "%s waste remains after release" % kind)
	check(int(debris.stats().waste_created) == int(debris.stats().waste_total) and int(debris.stats().deposited_count) == 0, "%s conserves every released piece until disposal" % kind)
	if kind == "mud":
		check(int(debris.stats().fine_visible_count) == 192 and int(debris.stats().fine_draw_batches) == 1, "All 192 released fines share one persistent MultiMesh draw batch")
	elif kind == "hair":
		check(int(debris.stats().carried_sack_count) == 1 and int(debris.stats().carried_count) == 15, "The roller gathers all 15 tufts into one full hair sack")
		present_held_sack()
	check(not debris.completion_awarded and debris.progress() < 1.0, "%s release alone cannot finish collection" % kind)
	await capture(kind + "_released")
	var released_coins: int = debris.coins
	var released_rewards := reward_events
	advance(3.0)
	check(debris.coins == released_coins and int(debris.stats().deposited_count) == 0 and not debris.completion_awarded, "Idle %s waste cannot fade into a paid disposal" % kind)
	for _repeat in 4:
		work(RELEASE_TOOLS[kind], first, first + Vector3(0.08, 0, 0))
	check(debris.coins == released_coins and reward_events == released_rewards, "Repeated work on released %s does not duplicate release rewards" % kind)
	if kind == "mud":
		var fine: Dictionary = debris.loose[0]
		var center: Vector3 = fine.position
		var start := center - Vector3(0.4, 0, 0)
		var end := center + Vector3(0.4, 0, 0)
		work("vacuum", start, end)
		check(fine.state in ["vacuuming", "reservoir", "sacked"], "A fast vacuum stroke collects dirt between its contact samples")
		game.select_debris_tool("vacuum")
		debris.begin_at(end)
		await capture("mud_vacuum_contact")
		debris.end_stroke()
		advance(0.4)
		var vacuum_coins: int = debris.coins
		work("vacuum", start, end)
		check(debris.coins == vacuum_coins, "Repeating the same vacuum path cannot pay for already collected fine dirt")
		vacuum_all_fine()
		await capture("mud_sacks_ready")
		await inspect_and_merge_mud_sacks()
	elif kind == "crystals":
		await fill_crystal_sack()
	collect_all()
	check(debris.completion_awarded and is_equal_approx(debris.progress(), 1.0), "%s finishes only after disposal" % kind)
	check(debris.coins > before_coins and reward_events > 0 and completed_events == 1, "%s awards local coins and one completion" % kind)
	mode_rewards[kind] = debris.coins
	await capture(kind + "_complete")
	var finished_coins: int = debris.coins
	var finished_rewards := reward_events
	for _repeat in 4:
		work("vacuum", first, targets().bin)
		work("grab", first, targets().bin)
		game.finish_rug()
	check(debris.coins == finished_coins and reward_events == finished_rewards and completed_events == 1, "Repeated %s cleanup/bin contacts cannot pay twice" % kind)
	check(debris.get_child_count() == controller_child_count, "%s cleanup reuses the same source, sack and waste nodes" % kind)
	assert_ledger_unchanged("Completing %s cannot alter production progress" % kind)

func check_reset_and_switch() -> void:
	game.select_rug(2)
	debris.companion_enabled = false
	var first: Vector3 = targets().sources[0]
	debris.set_tool("hammer")
	debris.begin_at(first)
	game.reset_rug()
	check(debris.mode == "crystals" and debris.progress() == 0.0 and not debris.completion_awarded, "Reset during a hammer action restores a fresh crystal exercise")
	debris.end_stroke()
	check(debris.progress() == 0.0, "An old stroke ending cannot clean the replacement carpet")
	debris.begin_at(targets().sources[0])
	game.select_rug(3)
	check(debris.mode == "hair" and debris.progress() == 0.0, "Exercise switching cancels the previous crystal action")
	debris.end_stroke()
	game.select_rug(1)
	check(not debris.active and game.wet_recipe and game.selected_rug == 1, "Original wet practice remains index 1 and suspends debris")
	check(game.soil.water_clearance() == 0.0, "Wet practice begins with its clean, dry water-stage fixture")
	check(game.soil.apply_water_blob(Vector3.ZERO, 0.19), "The existing wet exercise still accepts real water contact")
	check(game.soil.water_clearance() > 0.0, "The existing wet mask changes independently of debris")
	game.select_rug(0)
	check(debris.active and debris.mode == "mud" and not game.wet_recipe, "Returning from wet practice starts a usable debris exercise")

func check_pause_and_companion() -> void:
	game.select_rug(0)
	debris.companion_enabled = false
	release_all()
	debris.companion_enabled = true
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var before: Dictionary = debris.stats().duplicate(true)
	advance(2.0)
	check(not debris.active and debris.stats() == before, "Focus loss freezes companion work and debris state")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._physics_process(0.0)
	before = debris.stats().duplicate(true)
	paused = true
	advance(2.0)
	paused = false
	check(debris.stats() == before, "A paused SceneTree freezes helper work, particles and rewards")
	var progress_before: float = debris.progress()
	debris.tick(0.01)
	check(debris.progress() == progress_before, "The helper cannot instantly finish released waste")
	var helper_captured := false
	for _tick in 600:
		debris.tick(0.1)
		if not helper_captured and debris.helper_state == "vacuuming":
			await capture("mud_helper_vacuuming")
			helper_captured = true
		if debris.progress() > progress_before: break
	check(debris.progress() > progress_before, "The helper travels and collects released waste autonomously")
	debris.companion_enabled = false
	advance(0.2)
	vacuum_all_fine()
	var partial := false
	for sack: Dictionary in debris.sacks:
		if sack.state == "ground" and int(sack.count) > 0 and int(sack.count) < int(debris.stats().dust_sack_threshold): partial = true
	var remaining_waste: int = int(debris.stats().waste_total) - int(debris.stats().deposited_count)
	var expects_partial := remaining_waste % int(debris.stats().dust_sack_threshold) != 0
	check(partial == expects_partial and int(debris.stats().reservoir_count) == 0, "Remaining waste produces full sacks and any final partial without stranding intake contents")
	await capture("mud_remaining_sacks")
	collect_all()
	check(debris.completion_awarded and int(debris.stats().deposited_count) == 192, "Helper and player sacks jointly dispose of all 192 original fines")
	check(debris.coins == int(mode_rewards.mud), "Helper and manual collection earn the same total without duplicated credits")
	assert_ledger_unchanged("Companion work and focus changes leave production untouched")

func check_integrated_audio() -> void:
	check(is_instance_valid(game.practice_audio), "The real Gym creates its interaction audio node")
	if not is_instance_valid(game.practice_audio): return
	var audio: Dictionary = game.practice_audio.debug_stats()
	for kind: String in ["hammer", "crystal_break", "mud_release", "hair_lift", "vacuum_pickup", "sack_spawn", "sack_pickup", "sack_fill", "bin_drop", "complete", "coin", "ui_camera"]:
		check(int(audio.accepted.get(kind, 0)) > 0, "Real Gym interactions reach the sound cue: " + kind)
	check(int(audio.loop_voices) == 5 and int(audio.event_voices) == 8, "Gym audio keeps its bounded thirteen-voice pool during actual cleaning")
	if "--audition-audio" not in OS.get_cmdline_user_args():
		var silent := bool(audio.silent_test)
		for child: Node in game.practice_audio.get_children():
			if child is AudioStreamPlayer: silent = silent and (child as AudioStreamPlayer).volume_linear == 0.0
		check(silent, "Integrated shop tests mute physical interaction audio")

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
	# Let the audio mix thread release stopped WAV playback before shutdown.
	await create_timer(0.12).timeout
	await process_frame
	await process_frame
	for suffix: String in ["", ".tmp"]:
		if FileAccess.file_exists(save_path + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))
	print("DEBRIS_GYM_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func run() -> void:
	ledger = root.get_node("ShopState")
	ledger.set_process(false)
	save_path = "res://.godot/debris_gym_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	check(ledger.reset_progress(), "Create disposable production progress")
	ledger.cash = 137.0
	check(not ledger.start_job().is_empty() and ledger.save_state(), "Reserve an isolated production job before practice")
	saved_state = ledger._capture_state().duplicate(true)
	saved_bytes = FileAccess.get_file_as_bytes(save_path)
	root.size = Vector2i(844, 1000)
	if "--debris-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		capture_folder = ProjectSettings.globalize_path("res://../build/debris-gym-validation/screenshots_%d" % OS.get_process_id())
		DirAccess.make_dir_recursive_absolute(capture_folder)
	game = load(GYM).instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await settle()
	debris = game.get("debris_practice")
	check(is_instance_valid(debris), "Real Gym creates its debris practice controller")
	if not is_instance_valid(debris):
		await finish()
		return
	check(debris.has_method("debug_targets"), "Debris exposes live target positions for interaction checks")
	if not debris.has_method("debug_targets"):
		await finish()
		return
	controller_child_count = debris.get_child_count()
	check_sack_art_and_shapes()
	var reward_callback := Callable(self, "on_rewarded")
	var reward_arguments := signal_argument_count(debris, "rewarded")
	if reward_arguments > 0: reward_callback = reward_callback.unbind(reward_arguments)
	var completion_callback := Callable(self, "on_completed")
	var completion_arguments := signal_argument_count(debris, "completed")
	if completion_arguments > 0: completion_callback = completion_callback.unbind(completion_arguments)
	debris.connect("rewarded", reward_callback)
	debris.connect("completed", completion_callback)
	await check_routed_input()
	for index: int in EXERCISES:
		await check_exercise(index, EXERCISES[index])
	check_reset_and_switch()
	await check_pause_and_companion()
	check_integrated_audio()
	assert_ledger_unchanged("All Gym interactions preserve the original production job and save")
	await finish()
