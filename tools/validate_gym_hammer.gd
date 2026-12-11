extends SceneTree
## Gameplay regression: gesture-gated hammer hits, wrist sway and shared sparks.
## tools/run_godot.ps1 --headless --path CarpetToy --script ../tools/validate_gym_hammer.gd '--' '--shop-test'
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
var game: Node
var debris: Node
var checks := 0
var failures := 0
var ledger_before: Dictionary
var save_before: PackedByteArray
var capture_folder := ""

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Hammer validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GYM HAMMER: " + message)

func advance(seconds: float) -> void:
	for _step in ceili(seconds / 0.02): debris.tick(0.02)

func prepare() -> Dictionary:
	game.select_rug(2)
	game._set_practice_helper(false)
	game.select_debris_tool("hammer")
	debris.set_physics_process(false)
	for source: Dictionary in debris.sources:
		if source.kind == "crystal": return source
	return {}

func sparks() -> Dictionary:
	return debris.get_node("CrystalHitSparks").stats()

func check_handle_anchor(message: String) -> void:
	# The orange handle's authored end-cap center remains fixed in the hand
	# while motion and impact recoil carry the rest of the model around it.
	var handle_butt := Vector3(0.0, 0.175, 0.29)
	var hammer: Node3D = debris.get_node("PlayerHammer")
	var expected: Vector3 = debris.stats().contact_position + Vector3(0, 0.035, 0) + handle_butt
	check((hammer.transform * handle_butt).distance_to(expected) < 0.00001, message)

func screen_point(world: Vector3, touch: bool) -> Vector2:
	# Input is projected onto the carpet, with the same finger offset used by
	# the real Gym route. No direct controller calls are used by this check.
	var point: Vector2 = game.camera.unproject_position(Vector3(world.x, game.CARPET_PLANE_Y, world.z))
	return point - game.TOUCH_CONTACT_OFFSET * 0.55 if touch else point

func pointer_button(point: Vector2, down: bool, touch: bool) -> void:
	if touch:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = point
		event.pressed = down
		root.push_input(event, true)
	else:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event, true)

func pointer_move(from: Vector2, to: Vector2, touch: bool) -> void:
	if touch:
		var event := InputEventScreenDrag.new()
		event.index = 0
		event.position = to
		event.relative = to - from
		root.push_input(event, true)
	else:
		var event := InputEventMouseMotion.new()
		event.position = to
		event.global_position = to
		event.relative = to - from
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(event, true)

func capture(label: String) -> void:
	if capture_folder.is_empty(): return
	game.soil._process(0.0)
	await RenderingServer.frame_post_draw
	var path := capture_folder.path_join(label + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Rendered hammer capture saves: " + label)
	print("GYM_HAMMER_CAPTURE " + path)

func check_routed_input() -> void:
	# Screen projection and real viewport dispatch require an active renderer.
	if DisplayServer.get_name() == "headless": return
	for oblique: bool in [false, true]:
		game.set_camera_angle(oblique)
		for touch: bool in [false, true]:
			var source := prepare()
			await process_frame
			game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
			debris.set_physics_process(false)
			var label := ("touch" if touch else "mouse") + ("_oblique" if oblique else "_top")
			var point: Vector3 = source.position
			var screen := screen_point(point, touch)
			check(not game.hud.blocks_point(screen), "Routed hammer test starts in clear carpet space: " + label)
			pointer_button(screen, true, touch)
			check(int(source.hp) == 2 and bool(debris.stats().contacting) and int(sparks().bursts_emitted) == 1, "Real viewport press lands exactly one hammer strike: " + label)
			advance(0.04)
			check_handle_anchor("The handle butt stays in the hand during impact recoil: " + label)
			await capture("hit_" + label)
			advance(1.0)
			check(int(source.hp) == 2 and int(sparks().bursts_emitted) == 1, "Real viewport hold cannot repeat a hit: " + label)
			var away := screen_point(point - Vector3(0.35, 0, 0), touch)
			pointer_move(screen, away, touch)
			advance(0.08)
			check(absf(debris.get_node("PlayerHammer").rotation.z) > 0.05, "Real pointer movement produces pronounced wrist sway: " + label)
			check_handle_anchor("The handle butt stays in the hand during pointer sway: " + label)
			await capture("sway_" + label)
			advance(0.4)
			pointer_move(away, screen, touch)
			check(int(source.hp) == 1 and int(sparks().bursts_emitted) == 2, "Real pointer return swing lands a new strike: " + label)
			pointer_button(screen, false, touch)
			check(not bool(debris.stats().contacting) and not debris.get_node("PlayerHammer").visible, "Real pointer release lifts the hammer: " + label)

func check_deliberate_strikes() -> void:
	var source := prepare()
	var point: Vector3 = source.position
	debris.begin_at(point)
	check(int(source.hp) == 2 and int(sparks().bursts_emitted) == 1, "A fresh press lands one hit and one spark")
	advance(2.0)
	check(int(source.hp) == 2 and int(sparks().bursts_emitted) == 1, "Holding through several cooldowns never damages or sparks again")
	check(int(sparks().active) == 0, "Impact sparks finish while the hammer remains held")
	for index in 100:
		debris.begin_at(point)
		debris.move_to(point + Vector3(0.003 if index % 2 == 0 else -0.003, 0, 0), 0.02)
		debris.tick(0.02)
	check(int(source.hp) == 2 and int(sparks().bursts_emitted) == 1, "Duplicate presses and contact jitter cannot turn into repeat strikes")
	debris.move_to(point - Vector3(0.35, 0, 0), 0.1)
	advance(0.4)
	debris.move_to(point + Vector3(0.28, 0, 0), 0.1)
	check(int(source.hp) == 1 and int(sparks().bursts_emitted) == 2, "Leaving and swinging back through a crystal lands another deliberate hit")
	advance(1.0)
	check(int(source.hp) == 1, "Finishing the swing beside the crystal does not queue another hit")
	debris.end_stroke()
	debris.begin_at(point)
	check(bool(source.depleted) and int(sparks().bursts_emitted) == 3, "The third deliberate strike fractures the crystal and emits its own spark")
	check(int(debris.stats().waste_created) == 4, "A fracture releases exactly four collectible shards")
	debris.end_stroke()
	advance(0.4)
	debris.begin_at(point)
	check(int(sparks().bursts_emitted) == 3 and int(debris.stats().waste_created) == 4, "Striking an empty spot cannot replay effects or duplicate shards")
	debris.end_stroke()

func check_swept_hit_and_cooldown() -> void:
	var source := prepare()
	var point: Vector3 = source.position
	debris.begin_at(point - Vector3(0.35, 0, 0))
	check(int(source.hp) == 3 and int(sparks().bursts_emitted) == 0, "A hammer press away from a crystal is a miss")
	debris.move_to(point + Vector3(0.32, 0, 0), 0.03)
	check(int(source.hp) == 2, "A fast swept hit lands even when both pointer samples are outside the crystal")
	debris.end_stroke()
	debris.begin_at(point)
	check(int(source.hp) == 2 and int(sparks().bursts_emitted) == 1, "Rapid repeated tapping respects the strike recovery interval")
	advance(1.0)
	check(int(source.hp) == 2, "A press during recovery does not become delayed damage while held")
	debris.end_stroke()
	debris.begin_at(point)
	check(int(source.hp) == 1, "A new press after recovery is a new hit")
	debris.set_active(false)
	advance(1.0)
	debris.set_active(true)
	advance(1.0)
	check(int(source.hp) == 1 and not bool(debris.stats().contacting), "Focus-style suspension lifts the hammer and cannot resume an old strike")

func check_wrist_motion() -> void:
	prepare()
	var start := Vector3(-1.20, debris.SURFACE_Y, 0)
	debris.begin_at(start)
	var hammer: Node3D = debris.get_node("PlayerHammer")
	debris.move_to(start + Vector3(0.42, 0, 0.08), 0.06)
	advance(0.08)
	var first_rotation := hammer.rotation
	var head := Vector3(0, 0.067, -0.025)
	var stationary_head: Vector3 = debris.stats().contact_position + Vector3(0, 0.035, 0) + head
	check((hammer.transform * head).x > stationary_head.x + 0.025 and absf(first_rotation.x) > 0.003, "After moving right and stopping, the head leans right with pronounced sway")
	check_handle_anchor("Pronounced sway pivots at the bottom end of the handle")
	check((hammer.transform * head).distance_to(stationary_head) > 0.025, "The hammer head visibly travels around the held handle butt")
	debris.move_to(start, 0.06)
	advance(0.16)
	stationary_head = debris.stats().contact_position + Vector3(0, 0.035, 0) + head
	check((hammer.transform * head).x < stationary_head.x - 0.01, "After moving left and stopping, the head carries left before settling")
	check_handle_anchor("Reversing sway preserves the same handle-base pivot")
	advance(2.0)
	check(hammer.rotation.length() < 0.002, "The hammer settles when the hand stops moving")
	check(int(sparks().bursts_emitted) == 0, "Wiggling over empty carpet does not fabricate impacts")
	debris.end_stroke()
	check(not hammer.visible, "Releasing removes the held hammer")

func check_helper_sparks_and_pool() -> void:
	prepare()
	var effect: Node3D = debris.get_node("CrystalHitSparks")
	var effect_id := effect.get_instance_id()
	var pooled: int = sparks().pooled_instances
	game._set_practice_helper(true)
	for _step in 1600:
		debris.tick(0.1)
		if int(sparks().bursts_emitted) > 0: break
	check(int(sparks().bursts_emitted) > 0 and int(debris.stats().source_work_done) > 0, "The autonomous helper's real hammer strike emits the same spark")
	game._set_practice_helper(false)
	advance(0.5)
	check(int(sparks().active) == 0, "Helper impact effects also expire")
	prepare()
	check(effect.get_instance_id() == effect_id and int(sparks().pooled_instances) == pooled, "Exercise reset reuses the bounded effect pool")
	check(int(sparks().active) == 0 and int(sparks().bursts_emitted) == 0, "Reset clears old impacts and restores fresh counters")

func run() -> void:
	root.size = Vector2i(844, 1000)
	root.title = "Gym hammer input validation"
	if "--hammer-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		capture_folder = ProjectSettings.globalize_path("res://../artifacts/gym_hammer")
		DirAccess.make_dir_recursive_absolute(capture_folder)
	var ledger: Node = root.get_node("ShopState")
	ledger_before = ledger._capture_state().duplicate(true)
	save_before = FileAccess.get_file_as_bytes(ledger._save_path) if FileAccess.file_exists(ledger._save_path) else PackedByteArray()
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
	check_deliberate_strikes()
	check_swept_hit_and_cooldown()
	check_wrist_motion()
	check_helper_sparks_and_pool()
	await check_routed_input()
	check(ledger._capture_state() == ledger_before, "Hammer practice preserves the production ledger")
	var save_after := FileAccess.get_file_as_bytes(ledger._save_path) if FileAccess.file_exists(ledger._save_path) else PackedByteArray()
	check(save_after == save_before, "Hammer practice preserves saved bytes")
	game.free()
	current_scene = null
	var audio := root.get_node_or_null("GameAudio")
	if audio != null:
		audio._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		audio.free()
	await create_timer(0.12).timeout
	print("GYM_HAMMER_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
