extends "res://scripts/workshop.gd"
## Free debris handling exercises plus the retained wet-tool practice.
const GYM_HUD := preload("res://scenes/ui/gym_hud.tscn")
const GymCamera = preload("res://scripts/gym_camera.gd")
const PracticeCatalog = preload("res://scripts/rug_catalog.gd")
const DebrisPractice = preload("res://scripts/gym_debris.gd")
const PracticeAudio = preload("res://scripts/gym_interaction_audio.gd")
const AppearanceCatalog = preload("res://scripts/avatar_catalog.gd")
var camera_oblique := true
var practice_design_id := ""
var _design_deck: Array[String] = []
var _design_rng := RandomNumberGenerator.new()
var debris_practice: Node3D
var _practice_reward_text := ""
var practice_audio: Node
var _practice_motion_until := 0
# Retained for old preview callers; dry practice now always dirties the fabric.
var mud_coverage := 0.38
var practice_dirt_seed := 1
var helper_outfit_id := "none"

func _ready() -> void:
	practice_only = true
	_design_rng.randomize()
	_draw_practice_design()
	# Swap the authored overlay explicitly: overriding an inherited instance
	# in the scene file leaves its original CanvasLayer orphaned in Godot.
	var old_hud := hud
	remove_child(old_hud)
	old_hud.free()
	hud = GYM_HUD.instantiate()
	hud.name = "GymUI"
	add_child(hud)
	practice_audio = PracticeAudio.new()
	practice_audio.name = "GymInteractionAudio"
	add_child(practice_audio)
	debris_practice = DebrisPractice.new()
	debris_practice.name = "DebrisPractice"
	add_child(debris_practice)
	debris_practice.changed.connect(update_contract_status)
	debris_practice.rewarded.connect(_on_debris_reward)
	debris_practice.completed.connect(_on_debris_completed)
	debris_practice.interaction.connect(_on_debris_interaction)
	super._ready()
	_ensure_wet_runtime()
	_sync_wet_runtime_state()
	set_hose_upgrade_level(hose_upgrade_level)
	set_squeegee_upgrade(squeegee_upgrade_level, Progression.WET_POWERS[squeegee_upgrade_level])
	select_rug(4)
	_on_helper_appearance(shop_state.appearance)
	shop_state.appearance_changed.connect(_on_helper_appearance)

func _draw_practice_design() -> void:
	# Browse the same complete catalog as paid jobs, independently of the
	# player's unlocks. Finish one shuffled deck before repeating any design.
	if _design_deck.is_empty():
		_design_deck.assign(PracticeCatalog.IDS)
		for index in range(_design_deck.size() - 1, 0, -1):
			var other := _design_rng.randi_range(0, index)
			var id := _design_deck[index]
			_design_deck[index] = _design_deck[other]
			_design_deck[other] = id
		if _design_deck.size() > 1 and _design_deck.back() == practice_design_id:
			var id := _design_deck[0]
			_design_deck[0] = _design_deck[-1]
			_design_deck[-1] = id
	practice_design_id = _design_deck.pop_back()
	practice_dirt_seed = _design_rng.randi_range(1, 2147483646)
	var definition: Resource = load(PracticeCatalog.definition_path(practice_design_id))
	# Modes share a design while keeping their resource instances local to this
	# practice session; the catalog resources and paid job are never modified.
	rugs.assign([definition.duplicate(), definition.duplicate(), definition.duplicate(), definition.duplicate(), definition.duplicate()])

func bind_ui() -> void:
	super.bind_ui()
	rug_buttons.assign([hud.control("GymRug1"), hud.control("GymRug2"), hud.control("GymCrystals"), hud.control("GymHair"), hud.control("GymMixed")])
	tool_buttons.assign([hud.control("GymBrush"), hud.control("GymSqueegee"), hud.control("GymHose")])
	for index in rug_buttons.size():
		rug_buttons[index].pressed.connect(select_rug.bind(index))
	for index in tool_buttons.size():
		tool_buttons[index].pressed.connect(_on_practice_tool_pressed.bind(index))
	(hud.control("GymReset") as Button).pressed.connect(reset_rug)
	hud.hose_level_requested.connect(set_hose_upgrade_level)
	hud.squeegee_level_requested.connect(set_squeegee_upgrade_level)
	hud.camera_angle_requested.connect(set_camera_angle)
	hud.debris_tool_requested.connect(select_debris_tool)
	hud.helper_requested.connect(_set_practice_helper)
	hud.outfit_requested.connect(_cycle_helper_outfit)
	hud.set_camera_angle(camera_oblique)
	for button: Button in hud.action_buttons():
		var cue := "ui_tool"
		if button.name in ["GymRug1", "GymRug2", "GymCrystals", "GymHair", "GymMixed"]: cue = "ui_tab"
		elif button.name == "GymReset": cue = "ui_reset"
		elif button.name == "GymCameraAngle": cue = "ui_camera"
		elif button.name == "GymHelper": cue = "ui_helper"
		elif button.name == "GymOutfit": cue = "ui_tool"
		button.pressed.connect(_play_practice_ui.bind(cue))

func set_camera_angle(oblique: bool) -> void:
	if leaving_scene: return
	end_stroke()
	camera_oblique = oblique
	hud.set_camera_angle(oblique)
	frame_carpet()

func set_hose_upgrade_level(level: int) -> void:
	if leaving_scene: return
	var next_level := clampi(level, 0, HoseProfile.MAX_LEVEL)
	# A preview change never resets the rug or charges/persists an upgrade.
	# Cancel outstanding parcels/soak so the previous profile cannot repaint it.
	end_stroke()
	_cancel_wet_runtime_effects()
	# Free practice preserves the authored hose profile's direct-flow ladder.
	# Paid contracts normalize direct strength to the global ledger hose_power.
	_configure_hose_upgrade(next_level, float(HoseProfile.SOAK_MULTIPLIERS[next_level]))
	_sync_wet_runtime_state()
	hud.set_hose_upgrade(hose_upgrade_level, HoseProfile.for_level(hose_upgrade_level))


func set_squeegee_upgrade_level(level: int) -> void:
	var next_level := clampi(level, 0, Progression.WET_POWERS.size() - 1)
	set_squeegee_upgrade(next_level, Progression.WET_POWERS[next_level])


func set_squeegee_upgrade(level: int, power: float) -> void:
	if leaving_scene: return
	end_stroke()
	_cancel_wet_runtime_effects()
	_configure_squeegee_upgrade(level, power)
	hud.set_squeegee_upgrade(squeegee_upgrade_level, squeegee_power)

func select_rug(index: int) -> void:
	if index < 0 or index >= rugs.size() or leaving_scene: return
	_dismiss_completion_reveal()
	_resumed_rug = false
	end_stroke()
	if is_instance_valid(debris_practice): debris_practice.set_active(false)
	if is_instance_valid(practice_audio): practice_audio.stop_all()
	_cancel_wet_runtime_effects()
	squeegee_motion.reset()
	_cancel_transition()
	finish_requested = false
	auto_finish_queued = false
	contract_finished = false
	contract_save_failed = false
	next_job_pending = false
	selected_rug = index
	# Rug 2 reuses the production mask and extraction rules, but it starts after
	# dry cleaning and never touches the paid job snapshot.
	wet_recipe = index == 1
	soil.set_recipe(wet_recipe)
	$RugDisplay.position = Vector3.ZERO
	rug_roll.set_roll(0.0)
	soil.configure_rug(rugs[index])
	if wet_recipe:
		_ensure_wet_runtime()
		soil.prepare_water_stage()
	# Dry practice keeps the first shop's dirty fabric, shader and brush mask.
	# Only its bonded dirt is used here; gym waste has its own pooled visuals.
	soil.batch_node.hide()
	soil.set_reveal_progress(1.0)
	soil.suspend_simulation(false)
	rug_phase = RugPhase.CLEANING
	hud.set_practice_design(PracticeCatalog.display_name(practice_design_id))
	hud.set_practice_rug(index)
	_practice_reward_text = ""
	debris_practice.visible = not wet_recipe
	if not wet_recipe:
		debris_practice.carpet_soil = soil
		soil.head_half = soil.HEAD_HALF
		soil.set_tool_strength(1.0)
		debris_practice.reset_exercise("mixed" if index == 4 else "crystals" if index == 2 else "hair" if index == 3 else "mud", practice_dirt_seed, mud_coverage)
		debris_practice.set_active(application_focused)
	for i in rug_buttons.size():
		rug_buttons[i].set_pressed_no_signal(i == index)
	for button in tool_buttons: button.disabled = false
	contact_point = brush_home.origin + brush_home.basis * TOOL_PIVOTS[0]
	rug_initialized = true
	_sync_wet_runtime_state()
	select_tool(2 if wet_recipe else 0)
	update_contract_status()
	frame_carpet()
	_capture_rug_before()

func select_tool(index: int) -> void:
	if selected_rug != 1:
		if index == 0: select_debris_tool("hammer" if selected_rug == 2 else "roller" if selected_rug == 3 else "brush")
		return
	if selected_rug == 1 and index not in [1, 2]: return
	if selected_rug == 1 and index == 1 and not soil.water_stage_complete(): return
	if selected_rug == 1 and index == 2 and soil.water_stage_complete(): return
	super.select_tool(index)
	hud.set_practice_tool(selected_tool)

func _on_practice_tool_pressed(index: int) -> void:
	if leaving_scene: return
	if selected_rug != 1:
		select_tool(index)
		return
	if index not in [1, 2]: return
	# These explicit Gym shortcuts always restart the exercise, including a
	# second tap on the equipped tool. Internal selection/auto-advance must not
	# refill or drain the carpet. Reset also discards water still in flight,
	# passive soak and extraction VFX while retaining the camera and hose tier.
	# Setup shortcuts refill/drain the current design. Only Reset draws a new
	# catalog carpet, so switching between wet tools keeps the same artwork.
	select_rug(selected_rug)
	if index == 1:
		# This shortcut fills every carpet pixel uniformly. Use the cached exact
		# silhouette instead of a 106k-pixel geometric paint on the input frame.
		soil.prepare_extraction_stage()
		_capture_rug_before()
		select_tool(1)
	update_contract_status()

func reset_rug() -> void:
	if leaving_scene: return
	_draw_practice_design()
	select_rug(selected_rug)

func update_contract_status() -> void:
	if selected_rug != 1 and is_instance_valid(debris_practice):
		if state_label == null or not is_instance_valid(hud): return
		progress_fraction = debris_practice.progress()
		state_label.text = "%d%%" % roundi(progress_fraction * 100.0)
		progress_bar.value = progress_fraction * 100.0
		var color := progress_color(progress_fraction)
		progress_fill.bg_color = color
		progress_fill.shadow_color = Color(color, 0.42)
		dirty = not debris_practice.completion_awarded
		finish_button.hide()
		finish_button.disabled = true
		hud.set_debris_status(debris_practice.coins, debris_practice.status_text(), debris_practice.companion_enabled, _practice_reward_text, _helper_activity_text())
		return
	if selected_rug == 1 and is_instance_valid(water) and state_label != null:
		var wet_fraction: float = soil.water_clearance()
		var ready: bool = soil.water_stage_complete()
		var extraction_fraction: float = soil.extraction_clearance()
		var stage_fraction: float = soil.extraction_stage_progress() if ready else soil.water_stage_progress()
		progress_fraction = stage_fraction
		state_label.text = "%d%%" % floori(stage_fraction * 100.0 + 0.0001)
		var color := progress_color(stage_fraction)
		progress_bar.value = stage_fraction * 100.0
		progress_fill.bg_color = color
		progress_fill.shadow_color = Color(color, 0.42)
		dirty = not soil.all_washes_complete()
		water.set_emission_locked(ready)
		hud.set_wet_progress(wet_fraction, extraction_fraction, ready, soil.wash_cycle + 1, soil.WASH_CYCLES, soil.all_washes_complete())
		finish_button.hide()
		finish_button.disabled = true
		return
	super.update_contract_status()

func _tool_arrival_finished() -> void:
	if leaving_scene: return
	if selected_rug != 1:
		start_rug_arrival()
		return
	rug_phase = RugPhase.CLEANING
	soil.suspend_simulation(false)
	_capture_rug_before()
	select_tool(0 if selected_rug == 0 else soil.recommended_tool())
	update_contract_status()

func next_rug() -> void:
	if selected_rug != 1: return
	if leaving_scene or next_job_pending or not soil.vacuum_complete or not contract_finished: return
	_dismiss_completion_reveal()
	_resumed_rug = false
	_cancel_wet_runtime_effects()
	# Completion repeats this exercise; changing exercises is always explicit.
	next_job_pending = true
	rug_phase = RugPhase.ARRIVING
	soil.set_reveal_progress(0.0)
	soil.configure_rug(rugs[selected_rug])
	if selected_rug == 1:
		soil.prepare_water_stage()
	contract_finished = false
	finish_requested = false
	auto_finish_queued = false
	contract_save_failed = false
	next_job_pending = false
	select_tool(0 if selected_rug == 0 else 2)
	_sync_wet_runtime_state()
	start_rug_arrival()

func frame_carpet() -> void:
	if not is_instance_valid(camera) or not camera.is_inside_tree(): return
	if not is_instance_valid(hud) or not hud.has_method("rug_view_rect"): return
	var viewport_size := get_viewport().get_visible_rect().size
	var space: Rect2 = hud.rug_view_rect()
	if space.size.x <= 0.0 or space.size.y <= 0.0: return
	overhead = not camera_oblique
	GymCamera.frame(camera, viewport_size, space, camera_oblique)
	if is_instance_valid(soil): soil.request_render()


func _frame_workshop_camera() -> void:
	# Inherited lifecycle callbacks use the same selected gym view.
	frame_carpet()


func _frame_completion_reveal() -> void:
	frame_carpet()


func toggle_view() -> void:
	set_camera_angle(not camera_oblique)

func _show_ad_reward(_amount: float) -> void:
	pass


func start_rug_arrival() -> void:
	if selected_rug == 1:
		super.start_rug_arrival()
		return
	_cancel_transition()
	$RugDisplay.position = Vector3.ZERO
	rug_roll.set_roll(0.0)
	rug_phase = RugPhase.CLEANING
	soil.set_reveal_progress(1.0)
	soil.suspend_simulation(false)
	for tool in tool_nodes: tool.hide()
	if is_instance_valid(debris_practice): debris_practice.set_active(application_focused and not leaving_scene)
	update_contract_status()
	frame_carpet()


func select_debris_tool(kind: String) -> void:
	if selected_rug == 1 or not is_instance_valid(debris_practice): return
	end_stroke()
	selected_tool = 0
	for tool in tool_nodes: tool.hide()
	debris_practice.set_tool(kind)
	hud.set_debris_tool(kind)
	update_contract_status()


func _set_practice_helper(enabled: bool) -> void:
	if not is_instance_valid(debris_practice): return
	debris_practice.companion_enabled = enabled
	update_contract_status()


func set_helper_outfit(id: String) -> bool:
	if not AppearanceCatalog.has_outfit(id) or not is_instance_valid(debris_practice): return false
	end_stroke()
	helper_outfit_id = id
	var helper := debris_practice.get_node("DebrisCompanion")
	helper.set_outfit(id)
	var outfit_name := "Original"
	for entry: Dictionary in AppearanceCatalog.OUTFITS:
		if entry.id == id: outfit_name = entry.name
	hud.set_helper_outfit(outfit_name)
	return true


func _cycle_helper_outfit() -> void:
	var current := 0
	for index in AppearanceCatalog.OUTFITS.size():
		if AppearanceCatalog.OUTFITS[index].id == helper_outfit_id: current = index
	set_helper_outfit(AppearanceCatalog.OUTFITS[(current + 1) % AppearanceCatalog.OUTFITS.size()].id)


func _on_helper_appearance(appearance: Dictionary) -> void:
	set_helper_outfit(str(appearance.get("outfit_id", "none")))


func _exit_tree() -> void:
	if is_instance_valid(shop_state) and shop_state.appearance_changed.is_connected(_on_helper_appearance):
		shop_state.appearance_changed.disconnect(_on_helper_appearance)
	super._exit_tree()


func _on_debris_reward(amount: int, reason: String) -> void:
	_practice_reward_text = "+%d %s" % [amount, reason]
	if is_instance_valid(practice_audio): practice_audio.play("coin", 0.7)
	update_contract_status()


func _on_debris_completed() -> void:
	contract_finished = true
	update_contract_status()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_instance_valid(debris_practice):
		debris_practice.set_active(selected_rug != 1 and application_focused and not leaving_scene and not hud.upgrades_open())
	_sync_practice_audio()


func _notification(what: int) -> void:
	super._notification(what)
	if is_instance_valid(debris_practice) and what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		debris_practice.set_active(false)
	if is_instance_valid(practice_audio) and what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		practice_audio.set_active(false)


func _debris_world_point(screen_position: Vector2, touch_input: bool) -> Vector3:
	var point := screen_position + (TOUCH_CONTACT_OFFSET * 0.55 if touch_input else Vector2.ZERO)
	var origin := camera.project_ray_origin(point)
	var direction := camera.project_ray_normal(point)
	if absf(direction.y) < 0.0001: return contact_point
	var distance := (CARPET_PLANE_Y - origin.y) / direction.y
	if distance <= 0.0: return contact_point
	var hit := origin + direction * distance
	return Vector3(clampf(hit.x, -1.7, 1.7), CARPET_PLANE_Y, clampf(hit.z, -1.9, 2.1))


func begin_stroke(screen_position: Vector2, touch_input: bool) -> void:
	if selected_rug == 1:
		super.begin_stroke(screen_position, touch_input)
		return
	if not application_focused or leaving_scene or hud.upgrades_open() or rug_phase != RugPhase.CLEANING: return
	brush_dragging = true
	contact_point = _debris_world_point(screen_position, touch_input)
	last_brush_position = contact_point
	stroke_time = Time.get_ticks_msec()
	debris_practice.begin_at(contact_point)
	get_viewport().set_input_as_handled()


func move_brush_to_screen(screen_position: Vector2, touch_input: bool) -> void:
	if brush_dragging: _practice_motion_until = Time.get_ticks_msec() + 140
	if selected_rug == 1:
		super.move_brush_to_screen(screen_position, touch_input)
		return
	contact_point = _debris_world_point(screen_position, touch_input)
	if brush_dragging:
		var now := Time.get_ticks_msec()
		debris_practice.move_to(contact_point, maxf(0.001, float(now - stroke_time) / 1000.0))
		stroke_time = now
	last_brush_position = contact_point


func end_stroke() -> void:
	_practice_motion_until = 0
	if is_instance_valid(debris_practice): debris_practice.end_stroke()
	super.end_stroke()
	if selected_rug != 1:
		for tool in tool_nodes: tool.hide()


func apply_selected_tool_stroke(world_from: Vector3, world_to: Vector3, elapsed: float) -> void:
	if selected_rug == 1:
		super.apply_selected_tool_stroke(world_from, world_to, elapsed)
	elif is_instance_valid(debris_practice) and application_focused:
		debris_practice.begin_at(world_from)
		debris_practice.move_to(world_to, elapsed)
		debris_practice.end_stroke()


func place_selected_tool() -> void:
	if selected_rug == 1:
		super.place_selected_tool()
	else:
		for tool in tool_nodes: tool.hide()


func finish_rug() -> void:
	if selected_rug == 1: super.finish_rug()
	else: update_contract_status()


func _on_debris_interaction(kind: String, strength: float) -> void:
	if is_instance_valid(practice_audio): practice_audio.play("bin_drop" if kind == "helper_bonk" else kind, strength)


func _helper_activity_text() -> String:
	if not is_instance_valid(debris_practice): return ""
	match debris_practice.helper_state:
		"tumbling": return "Tumbling!"
		"recovering": return "Getting up"
		"walking": return "On the way"
		"brushing": return "Brushing dirt"
		"hammering": return "Breaking crystals"
		"rolling": return "Lifting hair"
		"vacuuming": return "Vacuuming"
		"gathering": return "Gathering pieces"
		"bagging": return "Filling a sack"
		"carrying": return "Taking out waste"
		"depositing": return "Dropping off"
		"waiting": return "Waiting"
		"done": return "All clean!"
	return "Finding work"


func _play_practice_ui(kind: String) -> void:
	if is_instance_valid(practice_audio): practice_audio.play(kind)


func _sync_practice_audio() -> void:
	if not is_instance_valid(practice_audio) or not is_instance_valid(hud): return
	var allowed: bool = application_focused and not leaving_scene and not hud.upgrades_open()
	practice_audio.set_active(allowed)
	if not allowed: return
	var levels := {"brush": 0.0, "roller": 0.0, "vacuum": 0.0, "hose": 0.0, "squeegee": 0.0}
	var moving := Time.get_ticks_msec() < _practice_motion_until
	if brush_dragging:
		if selected_rug == 1:
			if selected_tool == 2 and not soil.water_stage_complete(): levels.hose = 0.8
			elif selected_tool == 1 and moving and not soil.all_washes_complete(): levels.squeegee = 0.8
		elif is_instance_valid(debris_practice):
			var kind: String = debris_practice.selected_tool
			if kind == "vacuum": levels.vacuum = 1.0
			elif kind in ["brush", "roller"] and moving: levels[kind] = 0.8
			elif kind == "grab" and moving and debris_practice.stats().carried_count > 0: levels.roller = 0.16
	if selected_rug != 1 and is_instance_valid(debris_practice) and debris_practice.companion_enabled:
		match debris_practice.helper_state:
			"brushing", "gathering": levels.brush = maxf(float(levels.brush), 0.20)
			"rolling": levels.roller = maxf(float(levels.roller), 0.20)
			"vacuuming": levels.vacuum = maxf(float(levels.vacuum), 0.20)
			"bagging", "carrying": levels.roller = maxf(float(levels.roller), 0.10)
	for kind: String in levels: practice_audio.set_loop(kind, levels[kind])
