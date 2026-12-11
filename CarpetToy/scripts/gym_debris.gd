extends Node3D
## Small, deterministic, entirely local Gym exercises.  Source work and waste
## disposal are separate ledgers: a broken crystal is not a collected crystal.

signal changed
signal rewarded(amount: int, reason: String)
signal completed
signal interaction(kind: String, strength: float)

const Models = preload("res://scripts/gym_debris_models.gd")
const SackVisual = preload("res://scripts/gym_sack_visual.gd")
const SideVacuum = preload("res://scripts/gym_vacuum_vfx.gd")
const CrystalHitVFX = preload("res://scripts/gym_crystal_hit_vfx.gd")
const HelperTumble = preload("res://scripts/gym_helper_tumble.gd")
const HelperSpace = preload("res://scripts/gym_helper_space.gd")
const SURFACE_Y := 0.072
const MAX_SOURCES := 18
const MAX_LOOSE := 480
const MAX_SACKS := 24
const MUD_STAGES := 64
const DUST_SACK_THRESHOLD := 24
const DIRT_SACK_CAPACITY := 96
const HAMMER_INTERVAL := 0.30
const HAMMER_HIT_RADIUS := 0.22
const HAMMER_REARM_RADIUS := 0.30
const HAMMER_SWING_DISTANCE := 0.08
const HAMMER_RECOIL_TIME := 0.22
# Center of the orange grip's end cap in Models._hammer, at the handle butt.
const HAMMER_HANDLE_BASE := Vector3(0.0, 0.175, 0.29)
const HAMMER_SWAY_STRENGTH := 2.5
const HELPER_HIT_RADIUS := 0.18 * HelperTumble.VISUAL_SCALE
const HELPER_BRUSH_HIT_TRAVEL := 0.06
const HELPER_RECOVERY_GRACE := 0.4
const HELPER_NUDGE_SPEED := 0.15
const HELPER_FULL_SWING_SPEED := 3.0
const HELPER_TAP_STRENGTH := 0.03
const MUD_STAGE_DISTANCE := 0.13
const HAIR_LIFT_DISTANCE := 0.125
const BIN_RADIUS := 0.29
const TOOLS := ["brush", "hammer", "roller", "vacuum", "grab"]

var active := false
var mode := "mud"
var selected_tool := "brush"
var coins := 0
var completion_awarded := false
var companion_enabled := true
var bin_position := Vector3(1.28, 0.0, -1.25)
var exercise_seed := 73621
var mud_coverage := 0.38
var carpet_soil: Node
var _soil_target_pixel := -1
var _soil_brush_owner := ""

# Public read-only inspection records for gameplay validation.  Reuse these
# dictionaries and visual slots; no physics bodies or per-frame nodes are born.
var sources: Array[Dictionary] = []
var loose: Array[Dictionary] = []
var sacks: Array[Dictionary] = []
var pile_position := Vector3.ZERO
var helper_state := "idle"
var helper_tool := ""
var helper_task := ""
var helper_action_progress := 0.0

var _source_nodes: Array[MeshInstance3D] = []
var _source_materials: Array[StandardMaterial3D] = []
var _generation_serial := 0
var _loose_nodes: Array[MeshInstance3D] = []
var _fine_batch: MultiMeshInstance3D
var _fine_instances: MultiMesh
var _fine_visibility := PackedByteArray()
var _fine_visible_count := 0
var _hidden_fine := Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO)
var _tool_nodes: Dictionary = {}
var _bin: Node3D
var _helper: Node3D
var _helper_vacuum: Node3D
var _helper_body: Node3D
var _helper_left_foot: Node3D
var _helper_right_foot: Node3D
var _sack_nodes: Array[Node3D] = []
var _vacuum: Node3D
var _reservoir: Array[int] = []
var _carried_sack := -1
var _helper_sack := -1
var _sacks_spawned := 0
var _sacks_deposited := 0
var _last_carry_anchor := Vector3.ZERO
var _carry_velocity := Vector3.ZERO
var _initialized := false
var _contacting := false
var _contact_world := Vector3.ZERO
var _carry_anchor := Vector3.ZERO
var _pile_carried := false
var _pile_count := 0
var _source_work_done := 0
var _source_work_total := 1
var _planned_waste := 1
var _deposited := 0
var _next_loose := 0
var _hammer_cooldown := 0.0
var _hammer_swing := 0.0
var _hammer_sway := Vector3.ZERO
var _hammer_sway_velocity := Vector3.ZERO
var _hammer_input_velocity := Vector3.ZERO
var _hammer_travel := 0.0
var _hammer_last_hit_source := -1
var _hammer_last_hit_helper := false
var _helper_brush_travel := 0.0
var _helper_brush_origin := Vector3.ZERO
var _crystal_hit_vfx: Node3D
var _helper_tumble := HelperTumble.new()
var _helper_hit_count := 0
var _last_helper_hit_speed := 0.0
var _last_helper_hit_strength := 0.0
var _helper_hit_cooldown := 0.0
var _helper_resume_state := "idle"
var _helper_resume_tool := ""
var _helper_returning := false
var _helper_return_path := PackedVector3Array()
var _helper_return_destination := Vector3(INF, INF, INF)
var _helper_return_task := ""
var _helper_position := Vector3(1.12, SURFACE_Y, 1.24)
var _helper_target := -1
var _helper_clock := 0.0
var _helper_pickup_clock := 0.0
var _helper_carry: Array[int] = []
var _helper_pile: Array[int] = []
var _helper_pile_position := Vector3.ZERO
var _helper_target_kind := ""
var _helper_target_position := Vector3.ZERO
var _helper_last_work := Vector3.ZERO
var _helper_hammer_cooldown := 0.0
var _elapsed := 0.0


func _ready() -> void:
	_ensure_nodes()
	reset_exercise(mode)
	set_physics_process(active)


func _ensure_nodes() -> void:
	if _initialized:
		return
	_initialized = true
	for index in MAX_SOURCES:
		var visual := MeshInstance3D.new()
		visual.name = "Source%02d" % index
		visual.visible = false
		add_child(visual)
		_source_nodes.append(visual)
		var mat := Models.material("mud").duplicate() as StandardMaterial3D
		_source_materials.append(mat)
	for index in MAX_LOOSE:
		var visual := MeshInstance3D.new()
		visual.name = "Waste%03d" % index
		visual.visible = false
		add_child(visual)
		_loose_nodes.append(visual)
		loose.append({"id": index, "state": "unused", "kind": "dirt", "position": Vector3.ZERO,
			"velocity": Vector3.ZERO, "source": -1, "age": 0.0, "paid": false,
			"start": Vector3.ZERO, "owner": "", "vacuum_paid": false, "sack": -1})
	_fine_instances = MultiMesh.new()
	_fine_instances.transform_format = MultiMesh.TRANSFORM_3D
	_fine_instances.mesh = Models.mesh("dirt")
	_fine_instances.instance_count = MAX_LOOSE
	_fine_visibility.resize(MAX_LOOSE)
	for index in MAX_LOOSE:
		_fine_instances.set_instance_transform(index, _hidden_fine)
	_fine_batch = MultiMeshInstance3D.new()
	_fine_batch.name = "FineDirtBatch"
	_fine_batch.multimesh = _fine_instances
	_fine_batch.material_override = Models.material("dirt")
	_fine_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fine_batch.custom_aabb = AABB(Vector3(-2.0, -0.05, -2.1), Vector3(4.5, 2.0, 4.5))
	_fine_batch.visible = false
	add_child(_fine_batch)
	for kind in TOOLS:
		if kind == "vacuum":
			continue
		var tool: Node3D = Models.create_tool(kind)
		tool.name = "Player" + str(kind).capitalize()
		tool.visible = false
		add_child(tool)
		_tool_nodes[kind] = tool
	_vacuum = SideVacuum.new()
	_vacuum.name = "SideVacuum"
	add_child(_vacuum)
	for index in MAX_SACKS:
		var visual: Node3D = SackVisual.new()
		visual.name = "WasteSack%02d" % index
		visual.visible = false
		add_child(visual)
		_sack_nodes.append(visual)
		sacks.append({"id": index, "state": "unused", "kind": "dirt", "count": 0,
			"capacity": DIRT_SACK_CAPACITY, "pieces": [], "position": Vector3.ZERO,
			"start": Vector3.ZERO, "target": Vector3.ZERO, "age": 0.0})
	_bin = Models.create_bin()
	_bin.name = "DebrisBin"
	add_child(_bin)
	_helper = Models.create_helper()
	_helper.name = "DebrisCompanion"
	_helper.scale = Vector3.ONE * HelperTumble.VISUAL_SCALE
	add_child(_helper)
	_helper_vacuum = _helper.find_child("*Vacuum*", true, false) as Node3D
	_helper_body = _helper.get_node_or_null("Body") as Node3D
	_helper_left_foot = _helper.get_node_or_null("LeftFoot") as Node3D
	_helper_right_foot = _helper.get_node_or_null("RightFoot") as Node3D


func reset_exercise(kind: String, seed_value: int = 73621, coverage: float = 0.38) -> void:
	_ensure_nodes()
	mode = kind if kind in ["mud", "crystals", "hair", "mixed"] else "mud"
	exercise_seed = seed_value
	mud_coverage = clampf(coverage, 0.08, 0.82)
	_generation_serial += 1
	selected_tool = {"mud": "brush", "mixed": "brush", "crystals": "hammer", "hair": "roller"}[mode]
	coins = 0
	completion_awarded = false
	_contacting = false
	_pile_carried = false
	_pile_count = 0
	_carried_sack = -1
	_helper_sack = -1
	_sacks_spawned = 0
	_sacks_deposited = 0
	_reservoir.clear()
	_carry_velocity = Vector3.ZERO
	_source_work_done = 0
	_deposited = 0
	_next_loose = 0
	_hammer_cooldown = 0.0
	_hammer_swing = 0.0
	_reset_hammer_motion()
	_soil_target_pixel = -1
	_soil_brush_owner = ""
	_elapsed = 0.0
	_helper_target = -1
	_helper_clock = 0.0
	_helper_pickup_clock = 0.0
	_helper_carry.clear()
	_helper_pile.clear()
	helper_state = "idle"
	helper_tool = ""
	helper_task = ""
	helper_action_progress = 0.0
	_helper_target_kind = ""
	_helper_target_position = Vector3.ZERO
	_helper_hammer_cooldown = 0.0
	_helper_position = Vector3(1.12, SURFACE_Y, 1.24)
	_reset_helper_hit()
	pile_position = Vector3(1.12, SURFACE_Y, 0.7)
	_carry_anchor = pile_position + Vector3(0.0, 0.4, 0.0)
	_last_carry_anchor = _carry_anchor
	sources.clear()
	for node in _source_nodes:
		node.visible = false
	for index in loose.size():
		var piece: Dictionary = loose[index]
		piece["state"] = "unused"
		piece["position"] = Vector3.ZERO
		piece["velocity"] = Vector3.ZERO
		piece["source"] = -1
		piece["age"] = 0.0
		piece["paid"] = false
		piece["vacuum_paid"] = false
		piece["owner"] = ""
		piece["sack"] = -1
		_loose_nodes[index].visible = false
		_fine_visibility[index] = 0
		_fine_instances.set_instance_transform(index, _hidden_fine)
	_fine_visible_count = 0
	_fine_batch.visible = false
	for index in sacks.size():
		sacks[index]["state"] = "unused"
		sacks[index]["count"] = 0
		sacks[index]["pieces"] = []
		sacks[index]["age"] = 0.0
		_sack_nodes[index].visible = false
		_sack_nodes[index].scale = Vector3.ONE
	# Every dry exercise starts with dirt in the fabric, including underneath
	# crystals and hair. This is a ledger entry, never a raised patch mesh.
	if is_instance_valid(carpet_soil):
		carpet_soil.reset()
		carpet_soil.batch_node.hide()
		sources.append({"id": 0, "kind": "mud", "position": Vector3(0, SURFACE_Y, 0),
			"hp": 3, "stage": 0, "work": 0.0, "depleted": false,
			"model_kind": "carpet_soil", "done_mask": 0,
			"dimensions": Vector3(2.0, 0.0, 3.32)})
	if mode == "mixed":
		var crystal_positions := [Vector2(-0.55, -1.02), Vector2(0.55, -0.68), Vector2.ZERO, Vector2(-0.55, 0.70), Vector2(0.55, 1.06)]
		var hair_positions := [Vector2(0.58, -1.18), Vector2(-0.52, -0.40), Vector2(0.58, 0.36), Vector2(-0.56, 1.13), Vector2(0.0, 0.84)]
		for position in crystal_positions:
			_append_solid_source("crystal", Vector3(position.x, SURFACE_Y, position.y))
		for position in hair_positions:
			_append_solid_source("hair", Vector3(position.x, SURFACE_Y, position.y))
	elif mode in ["crystals", "hair"]:
		var rows := 4 if mode == "crystals" else 5
		for row in rows:
			for column in 3:
				var index := sources.size()
				var z := lerpf(-1.18, 1.18, float(row) / float(rows - 1))
				var x := -0.64 + float(column) * 0.64
				var offset := Vector3(sin(float(index) * 2.1) * 0.045, 0.0, cos(float(index) * 1.7) * 0.035)
				_append_solid_source("crystal" if mode == "crystals" else "hair", Vector3(x, SURFACE_Y, z) + offset)
	_source_work_total = 0
	_planned_waste = 0
	for source in sources:
		var source_kind: String = source["kind"]
		_source_work_total += MUD_STAGES if source_kind == "mud" else (2 if source_kind == "hair" else 3)
		_planned_waste += MUD_STAGES * 3 if source_kind == "mud" else (1 if source_kind == "hair" else 4)
	_bin.position = Vector3(bin_position.x, SURFACE_Y, bin_position.z)
	_helper.position = _helper_position
	_helper.rotation = Vector3.ZERO
	if is_instance_valid(_helper_body):
		_helper_body.rotation = Vector3.ZERO
	if is_instance_valid(_helper_left_foot):
		_helper_left_foot.rotation = Vector3.ZERO
	if is_instance_valid(_helper_right_foot):
		_helper_right_foot.rotation = Vector3.ZERO
	_helper.visible = companion_enabled
	if _helper.has_method("set_work_tool"):
		_helper.set_work_tool("")
		_helper.animate_work("idle", 0.0)
	_sync_tool()
	changed.emit()


func _append_solid_source(kind: String, position: Vector3) -> void:
	var index := sources.size()
	if index >= MAX_SOURCES:
		push_error("Debris Gym source pool exceeded")
		return
	var dimensions := Vector3(0.30, 0.34 + float(index % 3) * 0.03, 0.28) if kind == "crystal" else Vector3(0.30, 0.065, 0.26)
	sources.append({"id": index, "kind": kind, "position": position, "hp": 3,
		"stage": 0, "work": 0.0, "depleted": false, "dimensions": dimensions,
		"model_kind": kind})
	_fit_visual(_source_nodes[index], kind, dimensions)
	var mat := Models.material(kind).duplicate() as StandardMaterial3D
	_source_materials[index] = mat
	_source_nodes[index].material_override = mat
	_source_nodes[index].position = _floor_origin(position, _source_nodes[index])
	_source_nodes[index].rotation = Vector3(0.0, float(index) * 1.39, 0.0)
	_source_nodes[index].visible = true


func set_tool(kind: String) -> void:
	if kind not in TOOLS:
		return
	end_stroke()
	selected_tool = kind
	_sync_tool()
	changed.emit()


func set_active(value: bool) -> void:
	if active == value:
		return
	active = value
	if not value:
		end_stroke()
	# Exercise selection owns visibility.  Pausing freezes the existing scene
	# and lifts the working tool; it does not erase the debris or its carrier.
	set_physics_process(value)
	if is_instance_valid(_vacuum):
		_vacuum.set_active(value)


func begin_at(world: Vector3) -> void:
	if not _can_work():
		return
	# Repeated pointer-down delivery is not another swing while already held.
	if _contacting:
		return
	_contacting = true
	_contact_world = _bounded(world)
	_carry_anchor = _contact_world + Vector3(0.0, 0.4, 0.0)
	_hammer_travel = 0.0
	_hammer_last_hit_source = -1
	_hammer_last_hit_helper = false
	_helper_brush_travel = 0.0
	_helper_brush_origin = _contact_world
	if selected_tool == "hammer":
		_hammer_hit(_contact_world)
	_sync_tool()
	_apply_contact(_contact_world, _contact_world, 0.0)


func move_to(world: Vector3, delta: float) -> void:
	if not _can_work() or not _contacting:
		return
	var target := _bounded(world)
	if selected_tool == "brush":
		target = _brush_reachable(_contact_world, target)
	var previous := _contact_world
	_contact_world = target
	_carry_anchor = target + Vector3(0.0, 0.4, 0.0)
	# Contact strength uses the elapsed pointer time, including sparse slow
	# samples. The simulation's 0.1s step cap must not turn a nudge into a fling.
	var sample_time := maxf(delta, 0.001) if is_finite(delta) and delta > 0.0 else 0.016
	if selected_tool == "hammer":
		_hammer_input_velocity = (target - previous) / sample_time
		_hammer_input_velocity = _hammer_input_velocity.limit_length(5.0)
	_apply_contact(previous, target, sample_time)
	_sync_tool()
	_update_carried_visuals()


func end_stroke() -> void:
	_contacting = false
	_hammer_input_velocity = Vector3.ZERO
	_hammer_travel = 0.0
	_hammer_last_hit_source = -1
	_hammer_last_hit_helper = false
	_helper_brush_travel = 0.0
	if is_instance_valid(carpet_soil): carpet_soil.end_pass()
	_sync_tool()


func progress() -> float:
	if completion_awarded:
		return 1.0
	var work := float(_source_work_done)
	if not sources.is_empty() and sources[0]["kind"] == "mud":
		work += float(sources[0]["work"]) / MUD_STAGE_DISTANCE
	return clampf(0.6 * work / float(maxi(1, _source_work_total)) + 0.4 * float(_deposited) / float(maxi(1, _planned_waste)), 0.0, 1.0)


func status_text() -> String:
	if completion_awarded:
		return "Clean and collected! Practice bonus earned."
	var remaining := sources.size() - _depleted_sources()
	var held := _player_carried_count()
	if held > 0:
		return "Sack holds %d pieces. Scoop more of the same kind, or carry it to the bin." % held
	if _pile_count > 0:
		return "Dust sacks ready at the side outlet. Grab, merge and carry them to the bin."
	if not _reservoir.is_empty():
		return "Vacuum holds %d/%d fines. Keep collecting to fill a sack." % [_reservoir.size(), DUST_SACK_THRESHOLD]
	if remaining == 0:
		return "Everything is loosened. Collect the waste into the bin."
	if mode == "crystals":
		return "Tap to strike, or swing into crystals. Brush the carpet dirt and collect the waste."
	if mode == "hair":
		return "Roll up the hair, brush the dirty carpet, then collect every sack into the bin."
	if mode == "mixed":
		return "Break crystals and roll up hair above the dirt. Brush the carpet and collect every sack."
	return "Brush dirt out of the carpet. Vacuum the loose fines, then carry the sacks to the bin."


func stats() -> Dictionary:
	var loose_count := 0
	var loose_fine := 0
	var created := 0
	var airborne := 0
	var intake_pending := 0
	for piece in loose:
		var state: String = piece["state"]
		if state == "unused":
			continue
		created += 1
		if state in ["loose", "airborne", "helper_pile", "helper_gathering"]:
			loose_count += 1
			if piece["kind"] == "dirt":
				loose_fine += 1
		if state == "airborne":
			airborne += 1
		if state == "vacuuming":
			intake_pending += 1
	var sacks_ground := 0
	var sacks_active := 0
	var source_counts := {"mud": 0, "crystal": 0, "hair": 0}
	var expected_coins := 25 + _planned_waste
	for source in sources:
		source_counts[source["kind"]] = int(source_counts[source["kind"]]) + 1
		expected_coins += MUD_STAGES * 2 + MUD_STAGES * 3 if source["kind"] == "mud" else (6 if source["kind"] == "crystal" else 3)
	for sack in sacks:
		if sack["state"] not in ["unused", "deposited"]:
			sacks_active += 1
		if sack["state"] in ["ground", "ejecting"]:
			sacks_ground += 1
	return {"active": active, "mode": mode, "selected_tool": selected_tool,
		"seed": exercise_seed, "mud_coverage": mud_coverage,
		"actual_coverage": 1.0 - float(carpet_soil.surface_clearance()) if is_instance_valid(carpet_soil) else 0.0,
		"carpet_dirt_clearance": float(carpet_soil.surface_clearance()) if is_instance_valid(carpet_soil) else 0.0,
		"occupied_area": 0.0,
		"generation_serial": _generation_serial, "source_counts": source_counts,
		"mud_triangle_count": 0,
		"expected_coins": expected_coins,
		"coins": coins, "progress": progress(), "completion_awarded": completion_awarded,
		"sources_total": sources.size(), "sources_remaining": sources.size() - _depleted_sources(),
		"source_work_done": _source_work_done, "source_work_total": _source_work_total,
		"loose_count": loose_count, "loose_fine": loose_fine, "airborne_count": airborne,
		"pile_count": _pile_count, "pile_carried": _pile_carried,
		"carried_count": _player_carried_count(),
		"deposited_count": _deposited, "waste_created": created, "waste_total": _planned_waste,
		"helper_state": helper_state, "helper_carry": _helper_carry.size(),
		"helper_tumbling": _helper_tumble.active,
		"helper_hit_count": _helper_hit_count, "helper_hit_cooldown": _helper_hit_cooldown,
		"helper_hit_speed": _last_helper_hit_speed, "helper_hit_strength": _last_helper_hit_strength,
		"helper_tumble_phase": _helper_tumble.phase,
		"helper_tumble_progress": _helper_tumble.progress,
		"helper_tumble_bounces": _helper_tumble.bounce_count,
		"helper_tumble_wall_bounces": _helper_tumble.wall_bounce_count,
		"helper_tumble_prop_bounces": _helper_tumble.obstacle_bounce_count,
		"helper_tumble_distance": _helper_tumble.path_distance,
		"helper_tumble_displacement": _helper_tumble.max_displacement,
		"helper_visual_scale": HelperTumble.VISUAL_SCALE,
		"helper_wall_normal": _helper_tumble.wall_normal,
		"helper_wall_progress": _helper_tumble.wall_reaction_progress,
		"helper_wall_speed": _helper_tumble.last_wall_speed,
		"helper_wall_springs": _helper_tumble.spring_count,
		"helper_wall_splats": _helper_tumble.splat_count,
		"helper_returning": _helper_returning, "helper_return_waypoints": _helper_return_path.size(),
		"helper_task": helper_task, "helper_tool": helper_tool,
		"helper_target_kind": _helper_target_kind, "helper_target_id": _helper_target,
		"helper_target_position": _helper_target_position,
		"helper_action_progress": helper_action_progress,
		"helper_pile_count": _helper_pile.size(), "crystal_pile_count": _helper_pile.size(),
		"helper_pending_count": _helper_pending_count(),
		"helper_position": _helper_position, "pile_position": pile_position,
		"contact_position": _contact_world,
		"pooled_visuals": _loose_nodes.size(), "sack_pool_capacity": sacks.size(),
		"fine_visible_count": _fine_visible_count, "fine_draw_batches": 1,
		"fine_batch_visible": _fine_batch.visible,
		"sack_count": sacks_active, "sacks_ground": sacks_ground,
		"carried_sack_count": 1 if _carried_sack >= 0 else 0,
		"sacks_spawned": _sacks_spawned, "sacks_deposited": _sacks_deposited,
		"reservoir_count": _reservoir.size(), "intake_pending": intake_pending,
		"sack_capacity": DIRT_SACK_CAPACITY, "dust_sack_threshold": DUST_SACK_THRESHOLD,
		"mud_stages": MUD_STAGES, "mud_stage_distance": MUD_STAGE_DISTANCE,
		"hose_visible": active and _contacting and selected_tool == "vacuum",
		"contacting": _contacting}


func debug_targets() -> Dictionary:
	var source_positions: Array[Vector3] = []
	var loose_positions: Array[Vector3] = []
	var pile_positions: Array[Vector3] = []
	for source in sources:
		if not bool(source["depleted"]):
			if source["kind"] == "mud":
				var point := _soil_dirty_target(_helper_position)
				if point.x != INF: source_positions.append(point)
			else:
				source_positions.append(source["position"])
	for piece in loose:
		if piece["state"] in ["loose", "helper_pile"]:
			loose_positions.append(piece["position"])
	var sack_positions: Array[Vector3] = []
	for sack in sacks:
		if sack["state"] != "ground":
			continue
		sack_positions.append(sack["position"])
		if sack["kind"] == "dirt":
			pile_positions.append(sack["position"])
	return {"sources": source_positions, "loose": loose_positions, "piles": pile_positions,
		"sacks": sack_positions, "bin": Vector3(bin_position.x, SURFACE_Y, bin_position.z)}


func _physics_process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if not _can_work():
		return
	var dt := clampf(delta, 0.0, 0.1)
	_elapsed += dt
	_hammer_cooldown = maxf(0.0, _hammer_cooldown - dt)
	_hammer_swing = maxf(0.0, _hammer_swing - dt)
	_tick_hammer_motion(dt)
	if is_instance_valid(_crystal_hit_vfx): _crystal_hit_vfx.tick(dt)
	_helper_hammer_cooldown = maxf(0.0, _helper_hammer_cooldown - dt)
	_helper_hit_cooldown = maxf(0.0, _helper_hit_cooldown - dt)
	_vacuum.tick(dt)
	if _contacting and selected_tool == "vacuum":
		_vacuum_at(_contact_world)
	var state_changed := false
	for piece in loose:
		var state: String = piece["state"]
		if state == "airborne":
			var velocity: Vector3 = piece["velocity"]
			velocity.y -= 2.8 * dt
			var position: Vector3 = piece["position"]
			position += velocity * dt
			if position.y <= SURFACE_Y + 0.018:
				position.y = SURFACE_Y + 0.018
				if piece["kind"] == "dirt":
					position.x = clampf(position.x, -1.48, 1.48)
					position.z = clampf(position.z, -1.72, 1.72)
				velocity = Vector3.ZERO
				piece["state"] = "loose"
				state_changed = true
			piece["position"] = position
			piece["velocity"] = velocity
			_loose_nodes[int(piece["id"])].position = position
		elif state == "vacuuming":
			piece["age"] = float(piece["age"]) + dt
			var t := minf(1.0, float(piece["age"]) / 0.22)
			var end: Vector3 = _vacuum.get_intake_position()
			piece["position"] = (piece["start"] as Vector3).lerp(end, t) + Vector3(0.0, sin(t * PI) * 0.12, 0.0)
			_loose_nodes[int(piece["id"])].position = piece["position"]
			if t >= 1.0:
				piece["state"] = "reservoir"
				_loose_nodes[int(piece["id"])].visible = false
				_reservoir.append(int(piece["id"]))
				state_changed = true
		elif state in ["helper_vacuuming", "helper_gathering"]:
			piece["age"] = float(piece["age"]) + dt
			var t := minf(1.0, float(piece["age"]) / 0.24)
			var end := _helper_contact_position() if state == "helper_vacuuming" else _helper_pile_position + _pile_offset(int(piece["id"]))
			piece["position"] = (piece["start"] as Vector3).lerp(end, t) + Vector3(0.0, sin(t * PI) * (0.09 if state == "helper_vacuuming" else 0.035), 0.0)
			_loose_nodes[int(piece["id"])].position = piece["position"]
			if t >= 1.0:
				if state == "helper_vacuuming":
					if not _collect_helper_piece(int(piece["id"]), "dirt"):
						piece["state"] = "loose"
						piece["position"] = Vector3(end.x, SURFACE_Y + 0.018, end.z)
				else:
					piece["state"] = "helper_pile"
				state_changed = true
	_flush_reservoir()
	_tick_sacks(dt)
	_tick_helper(dt)
	_carry_velocity = (_carry_anchor - _last_carry_anchor) / maxf(dt, 0.001)
	_last_carry_anchor = _carry_anchor
	_update_carried_visuals(dt)
	_sync_fine_batch()
	_sync_tool()
	_bin.position = Vector3(bin_position.x, SURFACE_Y, bin_position.z)
	_sync_legacy_pile()
	if state_changed:
		changed.emit()
	_check_completion()


func _can_work() -> bool:
	return active and (not is_inside_tree() or not get_tree().paused)


func _apply_contact(from: Vector3, to: Vector3, _delta: float) -> void:
	match selected_tool:
		"hammer":
			_hammer_drag(from, to, _delta)
		"brush":
			_player_brush_helper_hit(from, to, _delta)
			_brush(from, to)
		"roller":
			_roll(from, to)
		"vacuum":
			_vacuum_along(from, to)
		"grab":
			_grab_along(from, to)
	# Pickup still works at the bin: stray fine dirt can be vacuumed there,
	# and a shard or pile under the bin can be grabbed and deposited in one tap.
	if _near_bin(to):
		_deposit_player()


func _brush(from: Vector3, to: Vector3, _owner: String = "player") -> void:
	var distance := _flat(from).distance_to(_flat(to))
	if distance < 0.005:
		return
	interaction.emit("brush", clampf(distance * 4.0, 0.1, 1.0))
	var direction := (to - from).normalized()
	_brush_carpet(from, to, _owner)
	# Already released dirt stays movable; sweeping never pays for it again.
	for piece in loose:
		if piece["state"] != "loose" or piece["kind"] != "dirt":
			continue
		if _segment_distance(piece["position"], from, to) < 0.19:
			var position: Vector3 = (piece["position"] as Vector3) + direction * minf(distance * 0.65, 0.12)
			# Sweeping can leave the rug, but cannot strand waste beyond the
			# reachable practice table when the user keeps pushing toward its edge.
			position.x = clampf(position.x, -1.48, 1.48)
			position.z = clampf(position.z, -1.72, 1.72)
			piece["position"] = position
			_loose_nodes[int(piece["id"])].position = piece["position"]


func _brush_carpet(from: Vector3, to: Vector3, owner: String) -> void:
	if not is_instance_valid(carpet_soil): return
	var source: Dictionary = sources[0]
	if source["kind"] != "mud" or bool(source["depleted"]): return
	if _soil_brush_owner != owner:
		carpet_soil.end_pass()
		_soil_brush_owner = owner
	var before: float = carpet_soil.surface_clearance()
	# The same swept rectangular head, feathering, direction efficiency and
	# per-pass removal used by the first shop. Other gym tools never call this.
	carpet_soil.stroke(from, to, 0.1)
	var clearance: float = carpet_soil.surface_clearance()
	if clearance <= before: return
	var finished: bool = carpet_soil.surface_coverage_total <= carpet_soil.COVERAGE_EPSILON
	var stage := MUD_STAGES if finished else mini(MUD_STAGES - 1, floori(clearance * MUD_STAGES))
	var direction := (to - from).normalized()
	while int(source["stage"]) < stage:
		var previous: int = source["stage"]
		source["stage"] = previous + 1
		_source_work_done += 1
		for local_index in 3:
			_spawn_piece("dirt", source, previous * 3 + local_index, direction, to)
		_award(2, "Brushed carpet dirt")
		interaction.emit("mud_release", 0.75)
	source["work"] = maxf(0.0, clearance * MUD_STAGES - float(stage)) * MUD_STAGE_DISTANCE
	source["depleted"] = finished
	changed.emit()


func _soil_pixel_world(pixel: int) -> Vector3:
	var size: Vector2i = carpet_soil.MASK_SIZE
	var row := floori(float(pixel) / float(size.x))
	var point: Vector2 = (Vector2(pixel % size.x + 0.5, row + 0.5) / Vector2(size) - Vector2.ONE * 0.5) * carpet_soil.RUG_HALF * 2.0
	return carpet_soil.rug_node.to_global(Vector3(point.x, SURFACE_Y, point.y))


func _soil_dirty_target(origin: Vector3) -> Vector3:
	if not is_instance_valid(carpet_soil): return Vector3(INF, INF, INF)
	if _soil_target_pixel >= 0 and float(carpet_soil.coverage_values[_soil_target_pixel]) > carpet_soil.COVERAGE_EPSILON:
		return _soil_pixel_world(_soil_target_pixel)
	# Search a sparse grid first, then exact pixels for the final fringe. Cache
	# the live sample while brushing so there is no whole-mask scan each tick.
	var best := -1
	var nearest := INF
	var size: Vector2i = carpet_soil.MASK_SIZE
	for stride in [8, 1]:
		for y in range(0, size.y, stride):
			for x in range(0, size.x, stride):
				var pixel := y * size.x + x
				if carpet_soil.surface_pixels[pixel] == 0 or float(carpet_soil.coverage_values[pixel]) <= carpet_soil.COVERAGE_EPSILON: continue
				var point := _soil_pixel_world(pixel)
				var distance := _flat(point).distance_squared_to(_flat(origin))
				if distance < nearest:
					nearest = distance
					best = pixel
		if best >= 0: break
	_soil_target_pixel = best
	if best < 0: return Vector3(INF, INF, INF)
	carpet_soil.end_pass()
	return _soil_pixel_world(best)


func _reset_helper_hit() -> void:
	_clear_helper_return()
	_helper_tumble.reset(_helper_position, 0.0)
	_helper_hit_count = 0
	_last_helper_hit_speed = 0.0
	_last_helper_hit_strength = 0.0
	_helper_hit_cooldown = 0.0
	_helper_brush_travel = 0.0
	_helper_resume_state = "idle"
	_helper_resume_tool = ""
	if is_instance_valid(_helper): _helper.end_tumble()


func _helper_can_be_hit() -> bool:
	return _can_work() and companion_enabled and is_instance_valid(_helper) and not _helper_tumble.active and _helper_hit_cooldown <= 0.0


func _player_brush_helper_hit(from: Vector3, to: Vector3, delta: float) -> void:
	var travel := _flat(from).distance_to(_flat(to))
	if travel < 0.000001: return
	# A slow sweep may move less than 5mm per frame. Use net stroke travel
	# to recognize it without building a hit out of stationary back-and-forth jitter.
	_helper_brush_travel = _flat(to).distance_to(_flat(_helper_brush_origin))
	if not _helper_can_be_hit() or _helper_brush_travel < HELPER_BRUSH_HIT_TRAVEL: return
	var speed := travel / maxf(delta, 0.001)
	if speed < 0.025: return
	if _segment_distance(_helper_position, from, to) >= HELPER_HIT_RADIUS: return
	_helper_brush_travel = 0.0
	_helper_brush_origin = to
	_start_helper_hit(to - from, _helper_strength_for_speed(speed), speed)


func _helper_strength_for_speed(speed: float) -> float:
	if not is_finite(speed): return 0.0
	return clampf((speed - HELPER_NUDGE_SPEED) / (HELPER_FULL_SWING_SPEED - HELPER_NUDGE_SPEED), 0.0, 1.0)


func _start_helper_hit(direction: Vector3, strength: float, tool_speed: float = 0.0) -> void:
	if not _helper_can_be_hit(): return
	_clear_helper_return()
	var launch := Vector3(direction.x, 0.0, direction.z)
	if launch.length_squared() < 1e-12:
		# A tap has no lateral travel, so send it toward the room's center.
		launch = Vector3(-_helper_position.x, 0.0, -_helper_position.z)
	if launch.length_squared() < 1e-12: launch = Vector3(0.7, 0.0, -0.7)
	_helper_resume_state = helper_state
	_helper_resume_tool = helper_tool
	# Interrupted transfers return to their existing loose records. Already
	# bagged contents remain in his hands and cannot pay or disappear on impact.
	_release_helper_pile()
	if is_instance_valid(carpet_soil): carpet_soil.end_pass()
	var space := HelperSpace.describe(get_parent().get_node_or_null("UpgradeRoom"), self, bin_position)
	_helper_tumble.configure_space(space.bounds, space.obstacles)
	_helper_tumble.start(_helper_position, launch.normalized(), strength, _helper.rotation.y)
	_helper_hit_count += 1
	_last_helper_hit_speed = tool_speed
	_last_helper_hit_strength = _helper_tumble.impact_strength
	_helper_hit_cooldown = HELPER_RECOVERY_GRACE
	_set_helper_state("tumbling", "")
	_helper.position = _helper_tumble.position
	_helper.rotation = _helper_tumble.rotation
	_helper.animate_tumble(_helper_tumble.phase, _helper_tumble.progress, _helper_tumble.recovery_progress, 0.0, _helper_tumble.impact_strength, _helper_tumble.wall_normal, _helper_tumble.wall_reaction_progress)
	interaction.emit("helper_bonk", strength)


func _tick_helper_tumble(dt: float) -> void:
	var previous_bounces: int = _helper_tumble.bounce_count
	var previous_splats: int = _helper_tumble.splat_count
	var previous_springs: int = _helper_tumble.spring_count
	_helper_tumble.tick(dt)
	if _helper_tumble.spring_count > previous_springs:
		interaction.emit("helper_bonk", clampf(_helper_tumble.last_wall_speed / 8.0, 0.35, 0.8))
	elif _helper_tumble.bounce_count > previous_bounces:
		interaction.emit("helper_bonk", clampf(_helper_tumble.velocity.length() / 8.0, 0.25, 0.65))
	elif _helper_tumble.splat_count > previous_splats:
		interaction.emit("helper_bonk", 0.45)
	_helper_position = _helper_tumble.floor_position
	_helper.position = _helper_tumble.position
	_helper.rotation = _helper_tumble.rotation
	_helper.animate_tumble(_helper_tumble.phase, _helper_tumble.progress, _helper_tumble.recovery_progress, dt, _helper_tumble.impact_strength, _helper_tumble.wall_normal, _helper_tumble.wall_reaction_progress)
	_helper.set_meta("work_state", "tumbling")
	var state := "recovering" if _helper_tumble.phase == "getting_up" else "tumbling"
	if _helper_tumble.active and helper_state != state: _set_helper_state(state, "")
	if _helper_sack >= 0:
		sacks[_helper_sack]["position"] = _helper.position + _helper.basis * Vector3(0.0, 0.17, -0.14)
		_sack_nodes[_helper_sack].position = sacks[_helper_sack]["position"]
		_sack_nodes[_helper_sack].animate_carried(dt, _helper_tumble.velocity)
	if _helper_tumble.active: return
	_helper.end_tumble()
	_helper.position = _helper_position
	_helper_hit_cooldown = HELPER_RECOVERY_GRACE
	_helper_last_work = _helper_target_position
	if helper_task == "bin" and _helper_sack >= 0:
		_set_helper_state("carrying", "grab")
		_helper_returning = true
	elif _helper_target_valid():
		# Go back to the same unfinished job; the displacement is not work.
		_set_helper_state("walking", _helper_resume_tool)
		_helper_returning = true
	elif _helper_resume_state == "done" and completion_awarded:
		_set_helper_state("done", "")
	else:
		_set_helper_state("idle", "")
	_helper.set_meta("work_state", helper_state)
	_helper.set_work_tool(helper_tool)
	_helper.animate_work(helper_state, 0.0)


func _cancel_helper_tumble() -> void:
	if not _helper_tumble.active: return
	_helper_position = _helper_tumble.floor_position
	_helper_tumble.reset(_helper_position, _helper.rotation.y)
	_helper.position = _helper_position
	_helper.rotation = _helper_tumble.rotation
	_helper.end_tumble()
	_helper_hit_cooldown = 0.0


func _reset_hammer_motion() -> void:
	_hammer_sway = Vector3.ZERO
	_hammer_sway_velocity = Vector3.ZERO
	_hammer_input_velocity = Vector3.ZERO
	_hammer_travel = 0.0
	_hammer_last_hit_source = -1
	_hammer_last_hit_helper = false
	if not is_instance_valid(_crystal_hit_vfx):
		_crystal_hit_vfx = CrystalHitVFX.new()
		_crystal_hit_vfx.name = "CrystalHitSparks"
		add_child(_crystal_hit_vfx)
	_crystal_hit_vfx.reset()
	if _tool_nodes.has("hammer"):
		_tool_nodes["hammer"].rotation = Vector3.ZERO


func _tick_hammer_motion(delta: float) -> void:
	# The head carries in the hand's travel direction as movement stops, then
	# settles around the held handle butt. Keep this separate from hit recoil.
	# Substeps keep the same soft response on slow and fast renderers.
	var steps := maxi(1, ceili(delta / 0.016))
	var dt := delta / float(steps)
	for _step in steps:
		var velocity := _hammer_input_velocity if _contacting and selected_tool == "hammer" else Vector3.ZERO
		var target := Vector3(clampf(-velocity.z * 0.09, -0.22, 0.22), clampf(-velocity.x * 0.07, -0.18, 0.18), clampf(velocity.x * 0.14, -0.32, 0.32)) * HAMMER_SWAY_STRENGTH
		_hammer_sway_velocity += (target - _hammer_sway) * (110.0 * dt)
		_hammer_sway_velocity *= exp(-12.0 * dt)
		_hammer_sway += _hammer_sway_velocity * dt
		_hammer_input_velocity *= exp(-13.0 * dt)


func _hammer_drag(from: Vector3, to: Vector3, delta: float) -> void:
	var travel := _flat(from).distance_to(_flat(to))
	if travel < 0.000001:
		return
	_hammer_travel += travel
	if _hammer_last_hit_helper and _flat(from).distance_to(_flat(_helper_position)) >= HAMMER_REARM_RADIUS:
		_hammer_last_hit_helper = false
	# The same crystal must be left before another held-pointer strike can land.
	# Tiny contact jitter and waiting for a cooldown never inflict damage.
	if _hammer_last_hit_source >= 0:
		var previous: Dictionary = sources[_hammer_last_hit_source]
		if bool(previous["depleted"]) or _flat(from).distance_to(_flat(previous["position"])) >= HAMMER_REARM_RADIUS:
			_hammer_last_hit_source = -1
	if _hammer_cooldown > 0.0001 or _hammer_travel < HAMMER_SWING_DISTANCE:
		return
	var strike := Vector3(INF, INF, INF)
	var first_contact := INF
	var segment := _flat(to) - _flat(from)
	if _helper_can_be_hit() and not _hammer_last_hit_helper and _flat(from).distance_to(_flat(_helper_position)) >= HELPER_HIT_RADIUS:
		var along := clampf((_flat(_helper_position) - _flat(from)).dot(segment) / segment.length_squared(), 0.0, 1.0)
		var point := from.lerp(to, along)
		if _flat(point).distance_to(_flat(_helper_position)) < HELPER_HIT_RADIUS:
			first_contact = along
			strike = point
	for source in sources:
		if source["kind"] != "crystal" or bool(source["depleted"]) or int(source["id"]) == _hammer_last_hit_source:
			continue
		var center := _flat(source["position"])
		if _flat(from).distance_to(center) < HAMMER_HIT_RADIUS:
			continue
		var along := clampf((center - _flat(from)).dot(segment) / segment.length_squared(), 0.0, 1.0)
		var point := from.lerp(to, along)
		if _flat(point).distance_to(center) < HAMMER_HIT_RADIUS and along < first_contact:
			first_contact = along
			strike = point
	if is_finite(strike.x):
		_hammer_hit(strike, "player", to - from, travel / maxf(delta, 0.001))


func _hammer_hit(world: Vector3, owner: String = "player", swing_direction: Vector3 = Vector3.ZERO, swing_speed: float = 0.0) -> void:
	if (_hammer_cooldown if owner == "player" else _helper_hammer_cooldown) > 0.0001:
		return
	var best := -1
	var nearest := HAMMER_HIT_RADIUS
	for source in sources:
		if source["kind"] != "crystal" or bool(source["depleted"]):
			continue
		var distance := _flat(world).distance_to(_flat(source["position"]))
		if distance < nearest:
			nearest = distance
			best = int(source["id"])
	if owner == "player" and _helper_can_be_hit():
		var helper_distance := _flat(world).distance_to(_flat(_helper_position))
		if helper_distance < minf(HELPER_HIT_RADIUS, nearest):
			_hammer_cooldown = HAMMER_INTERVAL
			_hammer_swing = HAMMER_RECOIL_TIME
			_hammer_last_hit_source = -1
			_hammer_last_hit_helper = true
			_hammer_travel = 0.0
			var strength := _helper_strength_for_speed(swing_speed) if swing_direction.length_squared() > 1e-12 else HELPER_TAP_STRENGTH
			_start_helper_hit(swing_direction if swing_direction.length_squared() > 1e-12 else _helper_position - world, strength, swing_speed)
			return
	if best < 0:
		return
	if owner == "player":
		_hammer_cooldown = HAMMER_INTERVAL
		_hammer_swing = HAMMER_RECOIL_TIME
		_hammer_last_hit_source = best
		_hammer_last_hit_helper = false
		_hammer_travel = 0.0
	else:
		_helper_hammer_cooldown = 0.65
		if _helper.has_method("play_strike"):
			_helper.play_strike()
	interaction.emit("hammer", 0.85)
	var source: Dictionary = sources[best]
	source["hp"] = int(source["hp"]) - 1
	# Both actors pass through the same confirmed-hit effect, including the
	# final fracture. A miss, stationary hold or cooldown rejection emits none.
	if is_instance_valid(_crystal_hit_vfx):
		var hit_point: Vector3 = source["position"]
		# Start just above the top facet, so the flash is not buried inside the
		# cluster or hidden beneath the hammer in the overhead camera.
		hit_point.y += float(source["dimensions"].y) + 0.025
		_crystal_hit_vfx.burst(hit_point)
	source["stage"] = 3 - int(source["hp"])
	_source_work_done += 1
	_award(2, "Cracked crystal" if int(source["hp"]) > 0 else "Fractured crystal")
	if int(source["hp"]) <= 0:
		interaction.emit("crystal_break", 1.0)
		source["depleted"] = true
		_source_nodes[best].visible = false
		for local_index in 4:
			_spawn_piece("shard", source, local_index, Vector3.ZERO)
	else:
		_fit_visual(_source_nodes[best], "crystal_cracked", source["dimensions"])
		var mat: StandardMaterial3D = _source_materials[best]
		mat.albedo_color = Color("c1a4fa") if int(source["hp"]) == 2 else Color("e9d8ff")
		_source_nodes[best].material_override = mat
		_source_nodes[best].position = _floor_origin(source["position"], _source_nodes[best])
	changed.emit()


func _roll(from: Vector3, to: Vector3, owner: String = "player") -> void:
	var distance := _flat(from).distance_to(_flat(to))
	if distance < 0.005:
		return
	var lifted := false
	for source in sources:
		if source["kind"] != "hair" or bool(source["depleted"]):
			continue
		if _segment_distance(source["position"], from, to) > 0.22:
			continue
		source["work"] = float(source["work"]) + minf(distance, 0.11)
		_source_nodes[int(source["id"])].rotation.y += minf(distance, 0.11) * 2.5
		if int(source["stage"]) == 0 and float(source["work"]) >= 0.055:
			source["stage"] = 1
			_source_work_done += 1
			_award(1, "Detangled hair")
			changed.emit()
		if float(source["work"]) < HAIR_LIFT_DISTANCE:
			continue
		source["depleted"] = true
		source["stage"] = 2
		_source_work_done += 1
		_source_nodes[int(source["id"])].visible = false
		var index := _spawn_piece("hair_loose", source, 0, Vector3.ZERO)
		if index >= 0:
			if owner == "helper":
				_collect_helper_piece(index, "hair")
			else:
				_collect_player_piece(index, "hair")
		_award(2, "Lifted hair")
		interaction.emit("hair_lift", 0.6)
		lifted = true
	if lifted:
		_update_carried_visuals()
		changed.emit()


func _vacuum_at(world: Vector3) -> void:
	_vacuum_along(world, world)


func _vacuum_along(from: Vector3, to: Vector3) -> void:
	var moved := false
	var pickup_reward := 0
	for piece in loose:
		if piece["state"] not in ["loose", "airborne"] or piece["kind"] != "dirt":
			continue
		if _segment_distance(piece["position"], from, to) > 0.25:
			continue
		piece["state"] = "vacuuming"
		piece["start"] = piece["position"]
		piece["age"] = 0.0
		piece["velocity"] = Vector3.ZERO
		if not bool(piece["vacuum_paid"]):
			piece["vacuum_paid"] = true
			pickup_reward += 1
		moved = true
	# Intake parcels remain visible until they reach the physical nozzle.
	# Twenty-four fines fill one sack at the fixed side outlet; grabbing and
	# carrying that sack is still necessary for the separate disposal reward.
	if pickup_reward > 0:
		_award(pickup_reward, "Vacuumed dirt")
	if moved:
		interaction.emit("vacuum_pickup", minf(1.0, float(pickup_reward) / 12.0 + 0.2))
		changed.emit()


func _grab_along(from: Vector3, to: Vector3) -> void:
	var picked := false
	for sack in sacks:
		if sack["state"] != "ground" or _segment_distance(sack["position"], from, to) > 0.25:
			continue
		var index: int = sack["id"]
		if _carried_sack < 0:
			_carried_sack = index
			sack["state"] = "carried"
			sack["capacity"] = DIRT_SACK_CAPACITY if sack["kind"] == "dirt" else (48 if sack["kind"] == "crystals" else 15)
			sack["visual_scale"] = 1.0
			_sack_nodes[index].scale = Vector3.ONE
			_sack_nodes[index].set_contents(sack["kind"], sack["count"], sack["capacity"])
			for piece_index in sack["pieces"]:
				loose[int(piece_index)]["owner"] = "player"
			interaction.emit("sack_pickup", 0.7)
			picked = true
		elif index != _carried_sack and _merge_sack(index):
			picked = true
	for piece in loose:
		if piece["state"] not in ["loose", "airborne", "helper_pile", "helper_gathering"] or piece["kind"] == "dirt":
			continue
		if _segment_distance(piece["position"], from, to) > 0.23:
			continue
		var kind := "crystals" if piece["kind"] == "shard" else "hair"
		if _collect_player_piece(int(piece["id"]), kind):
			picked = true
	if picked:
		_update_carried_visuals()
		changed.emit()


func _deposit_player() -> void:
	if _carried_sack < 0:
		return
	_start_sack_deposit(_carried_sack)
	_carried_sack = -1
	_sync_legacy_pile()
	changed.emit()


func _spawn_piece(kind: String, source: Dictionary, local_index: int, direction: Vector3, origin: Vector3 = Vector3(INF, INF, INF)) -> int:
	if _next_loose >= loose.size():
		# Authored counts fit the fixed pool.  Never silently destroy payable waste.
		push_error("Debris Gym waste pool exceeded its authored bound")
		return -1
	var index := _next_loose
	_next_loose += 1
	var piece: Dictionary = loose[index]
	var angle := float(int(source["id"]) * 7 + local_index * 5) * 1.73
	var radial := Vector3(cos(angle), 0.0, sin(angle))
	var spawn_radius := 0.035
	var radial_speed := 0.22 if kind == "shard" else 0.12
	var brush_speed := 0.22
	if kind == "dirt":
		# Spread the 24 fines from each source across a visible field, rather
		# than stacking the larger count into one tiny indistinguishable clump.
		var variation := float((int(source["id"]) * 11 + local_index * 7) % 13) / 12.0
		spawn_radius = 0.04 + variation * 0.03
		radial_speed = 0.35 + variation * 0.30
		brush_speed = 0.08
	piece["state"] = "airborne"
	piece["kind"] = kind
	piece["source"] = int(source["id"])
	var release_position: Vector3 = source["position"] if origin.x == INF else origin
	piece["position"] = release_position + Vector3(0.0, 0.07, 0.0) + radial * spawn_radius
	piece["velocity"] = radial * radial_speed + direction * brush_speed + Vector3(0.0, 0.42, 0.0)
	piece["age"] = 0.0
	piece["paid"] = false
	piece["vacuum_paid"] = false
	piece["owner"] = ""
	piece["sack"] = -1
	var dimensions := Vector3(0.045, 0.035, 0.045)
	if kind == "shard":
		dimensions = Vector3(0.09, 0.10, 0.085)
	elif kind == "hair_loose":
		dimensions = Vector3(0.18, 0.065, 0.15)
	_fit_visual(_loose_nodes[index], kind, dimensions)
	_loose_nodes[index].position = piece["position"]
	_loose_nodes[index].rotation = Vector3(float(local_index) * 0.3, angle, 0.0)
	_loose_nodes[index].visible = kind != "dirt"
	if kind == "dirt":
		_fine_instances.set_instance_transform(index, _loose_nodes[index].transform)
		_fine_visibility[index] = 1
		_fine_visible_count += 1
		_fine_batch.visible = true
	return index


func _sync_fine_batch() -> void:
	var visible_count := 0
	for piece in loose:
		var index: int = piece["id"]
		var show_fine: bool = piece["kind"] == "dirt" and piece["state"] in ["airborne", "loose", "vacuuming", "helper_vacuuming"]
		if show_fine:
			_fine_instances.set_instance_transform(index, _loose_nodes[index].transform)
			_fine_visibility[index] = 1
			visible_count += 1
		elif _fine_visibility[index] != 0:
			_fine_instances.set_instance_transform(index, _hidden_fine)
			_fine_visibility[index] = 0
	_fine_visible_count = visible_count
	_fine_batch.visible = visible_count > 0


func _new_sack(kind: String, position: Vector3, state: String, capacity: int) -> int:
	for sack in sacks:
		if sack["state"] not in ["unused", "deposited"]:
			continue
		var index: int = sack["id"]
		sack["state"] = state
		sack["kind"] = kind
		sack["count"] = 0
		sack["capacity"] = capacity
		sack["pieces"] = []
		sack["position"] = position
		sack["start"] = position
		sack["target"] = position
		sack["age"] = 0.0
		sack["visual_scale"] = 1.0
		_sack_nodes[index].position = position
		_sack_nodes[index].scale = Vector3.ONE
		_sack_nodes[index].visible = true
		_sack_nodes[index].set_contents(kind, 0, capacity)
		_sacks_spawned += 1
		interaction.emit("sack_spawn", 0.55)
		return index
	return -1


func _add_piece_to_sack(piece_index: int, sack_index: int, owner: String = "player") -> bool:
	if sack_index < 0:
		return false
	var sack: Dictionary = sacks[sack_index]
	if int(sack["count"]) >= int(sack["capacity"]):
		return false
	var piece: Dictionary = loose[piece_index]
	if piece["state"] not in ["loose", "airborne", "reservoir", "helper_vacuuming", "helper_pile", "helper_gathering"]:
		return false
	(sack["pieces"] as Array).append(piece_index)
	sack["count"] = int(sack["count"]) + 1
	piece["state"] = "sacked"
	piece["sack"] = sack_index
	piece["owner"] = owner
	piece["velocity"] = Vector3.ZERO
	_loose_nodes[piece_index].visible = false
	_sack_nodes[sack_index].set_contents(sack["kind"], sack["count"], sack["capacity"])
	return true


func _collect_player_piece(piece_index: int, kind: String) -> bool:
	if _carried_sack >= 0 and sacks[_carried_sack]["kind"] != kind:
		return false
	var created := false
	if _carried_sack < 0:
		_carried_sack = _new_sack(kind, _carry_anchor, "carried", 48 if kind == "crystals" else 15)
		created = true
	if not _add_piece_to_sack(piece_index, _carried_sack):
		return false
	interaction.emit("sack_pickup" if created else "sack_fill", 0.4)
	return true


func _merge_sack(index: int) -> bool:
	if _carried_sack < 0:
		return false
	var held: Dictionary = sacks[_carried_sack]
	var other: Dictionary = sacks[index]
	if held["kind"] != other["kind"] or int(held["count"]) + int(other["count"]) > int(held["capacity"]):
		return false
	for piece_index in other["pieces"]:
		(held["pieces"] as Array).append(piece_index)
		loose[int(piece_index)]["sack"] = _carried_sack
		loose[int(piece_index)]["owner"] = "player"
	held["count"] = (held["pieces"] as Array).size()
	other["pieces"] = []
	other["count"] = 0
	other["state"] = "unused"
	_sack_nodes[index].visible = false
	_sack_nodes[_carried_sack].set_contents(held["kind"], held["count"], held["capacity"])
	interaction.emit("sack_fill", 0.7)
	return true


func _flush_reservoir() -> void:
	while _reservoir.size() >= DUST_SACK_THRESHOLD:
		if not _emit_dust_sack(DUST_SACK_THRESHOLD):
			return
	if _reservoir.is_empty():
		return
	for source in sources:
		if source["kind"] == "mud" and not bool(source["depleted"]):
			return
	for piece in loose:
		if piece["kind"] == "dirt" and piece["state"] in ["loose", "airborne", "vacuuming"]:
			return
	_emit_dust_sack(_reservoir.size())


func _emit_dust_sack(count: int) -> bool:
	var outlet: Vector3 = _vacuum.get_outlet_position()
	var index := _new_sack("dirt", outlet + Vector3(0.0, 0.3, 0.0), "ejecting", DIRT_SACK_CAPACITY)
	if index < 0:
		return false
	var sack: Dictionary = sacks[index]
	var column := index % 3
	var row := index / 3
	sack["target"] = Vector3(clampf(outlet.x - 0.14 + float(column) * 0.18, -1.45, 1.48), SURFACE_Y + 0.4, clampf(outlet.z - 0.12 + float(row) * 0.15, -1.5, 1.65))
	for iteration in count:
		var piece_index: int = _reservoir.pop_back()
		_add_piece_to_sack(piece_index, index)
	_sync_legacy_pile()
	changed.emit()
	return true


func _start_sack_deposit(index: int) -> void:
	var sack: Dictionary = sacks[index]
	if sack["state"] == "depositing" or int(sack["count"]) == 0:
		return
	sack["state"] = "depositing"
	sack["start"] = sack["position"]
	sack["age"] = 0.0
	for piece_index in sack["pieces"]:
		loose[int(piece_index)]["state"] = "depositing"
	interaction.emit("bin_drop", 0.8)


func _tick_sacks(dt: float) -> void:
	for sack in sacks:
		var state: String = sack["state"]
		var index: int = sack["id"]
		if state not in ["unused", "deposited", "carried", "helper_carried"]:
			_sack_nodes[index].animate_carried(dt, Vector3.ZERO)
		if state not in ["ejecting", "depositing"]:
			continue
		sack["age"] = float(sack["age"]) + dt
		var t := minf(1.0, float(sack["age"]) / (0.4 if state == "ejecting" else 0.48))
		var target: Vector3 = sack["target"] if state == "ejecting" else Vector3(bin_position.x, SURFACE_Y + 0.16, bin_position.z)
		var height := 0.16 if state == "ejecting" else 0.5
		sack["position"] = (sack["start"] as Vector3).lerp(target, t) + Vector3(0.0, sin(t * PI) * height, 0.0)
		_sack_nodes[index].position = sack["position"]
		if state == "depositing":
			var shrink := lerpf(1.0, 0.1, smoothstep(0.62, 1.0, t))
			_sack_nodes[index].scale = Vector3.ONE * float(sack["visual_scale"]) * shrink
		if t < 1.0:
			continue
		if state == "ejecting":
			sack["state"] = "ground"
		else:
			var paid := 0
			for piece_index in sack["pieces"]:
				var piece: Dictionary = loose[int(piece_index)]
				piece["state"] = "deposited"
				piece["position"] = Vector3(bin_position.x, SURFACE_Y, bin_position.z)
				if not bool(piece["paid"]):
					piece["paid"] = true
					_deposited += 1
					paid += 1
			if paid > 0:
				_award(paid, "Binned waste sack")
			sack["state"] = "deposited"
			_sacks_deposited += 1
			_sack_nodes[index].visible = false
		changed.emit()


func _tick_helper(dt: float) -> void:
	_helper.visible = companion_enabled
	if not companion_enabled:
		_cancel_helper_tumble()
		_disable_helper_work()
		return
	if _helper_tumble.active:
		_tick_helper_tumble(dt)
		return
	_helper_clock += dt
	_helper_pickup_clock = maxf(0.0, _helper_pickup_clock - dt)
	# Ordinary player work never cancels a job. Reconsider a target only when
	# its actual material is gone; both workers can contribute to the same job.
	if helper_state in ["idle", "waiting"]:
		if _helper_clock >= 0.35:
			_plan_helper_task()
	elif helper_state == "walking":
		if not _helper_target_valid():
			_set_helper_state("idle", "")
		else:
			var stand := _helper_target_position + Vector3(0.0, 0.0, 0.18)
			if _move_helper(stand, dt, 0.55) < 0.055:
				_face_helper(_helper_target_position)
				_helper_last_work = _helper_target_position
				if helper_task == "sack":
					_take_helper_ground_sack(_helper_target)
				elif helper_task == "source":
					var kind: String = sources[_helper_target]["kind"]
					_set_helper_state({"mud": "brushing", "crystal": "hammering", "hair": "rolling"}[kind], {"mud": "brush", "crystal": "hammer", "hair": "roller"}[kind])
				elif helper_task == "crystal_pile":
					_start_helper_pile(_helper_target)
				elif _helper_target_kind == "dirt":
					_set_helper_state("vacuuming", "vacuum")
				elif _helper_target_kind == "hair":
					_set_helper_state("bagging", "grab")
					_helper_pickup_clock = 0.25
				else:
					_start_helper_pile(int(loose[_helper_target]["source"]))
	elif helper_state in ["brushing", "hammering", "rolling"]:
		if not _helper_target_valid():
			_set_helper_state("idle", "")
		else:
			var source: Dictionary = sources[_helper_target]
			var center: Vector3 = _helper_target_position
			if source["kind"] == "mud":
				var blocker := _mud_crystal_blocker(center)
				if blocker >= 0:
					_helper_resolve_blocker(blocker)
					return
				if _flat(_helper_position).distance_to(_flat(center + Vector3(0.0, 0.0, 0.18))) > 0.09:
					_set_helper_state("walking", "brush")
					return
			if helper_state == "hammering":
				_hammer_hit(center, "helper")
				helper_action_progress = float(3 - int(source["hp"])) / 3.0
			else:
				# A full brush reversal must exceed the production 0.22m pass
				# threshold even when physics samples miss the exact sine peaks.
				var amplitude := 0.17 if helper_state == "brushing" else 0.065
				var frequency := 1.5 if helper_state == "brushing" else 0.8
				var contact := center + Vector3(sin(_helper_clock * TAU * frequency) * amplitude, 0.0, 0.0)
				# Accumulate very short physics movements into a real stroke.
				# Otherwise high-frequency ticks can fall below the manual tools'
				# noise threshold and silently stall the helper's narrow roller.
				var stroke_ready := _flat(contact).distance_to(_flat(_helper_last_work)) >= 0.008
				if helper_state == "brushing":
					if stroke_ready:
						_brush(_helper_last_work, _brush_reachable(_helper_last_work, contact), "helper")
					helper_action_progress = (float(source["stage"]) + float(source["work"]) / MUD_STAGE_DISTANCE) / float(MUD_STAGES)
				else:
					if stroke_ready:
						_roll(_helper_last_work, contact, "helper")
					helper_action_progress = minf(1.0, float(source["work"]) / HAIR_LIFT_DISTANCE)
				if stroke_ready:
					_helper_last_work = contact
			if bool(source["depleted"]):
				if source["kind"] == "crystal":
					_start_helper_pile(int(source["id"]))
				else:
					_set_helper_state("idle", "")
	elif helper_state == "vacuuming":
		_helper_vacuum_step()
	elif helper_state == "gathering":
		_helper_gather_step()
	elif helper_state == "bagging":
		_helper_bag_step()
	elif helper_state == "carrying":
		var target := Vector3(bin_position.x - 0.14, SURFACE_Y, bin_position.z + 0.2)
		if _move_helper(target, dt, 0.5) < 0.08:
			_face_helper(Vector3(bin_position.x, SURFACE_Y, bin_position.z))
			_set_helper_state("depositing", "grab")
	elif helper_state == "depositing":
		if _helper_clock >= 0.3:
			if _helper_sack >= 0:
				_start_sack_deposit(_helper_sack)
				_helper_sack = -1
			_helper_carry.clear()
			_set_helper_state("idle", "")
	_helper.position = _helper_position + Vector3(0.0, sin(_elapsed * 8.0) * 0.006 if helper_state == "walking" or helper_state == "carrying" else 0.0, 0.0)
	_helper.set_meta("work_state", helper_state)
	if _helper.has_method("set_work_tool"):
		_helper.set_work_tool(helper_tool)
		_helper.animate_work(helper_state, dt)
	if _helper_sack >= 0:
		sacks[_helper_sack]["position"] = _helper.position + _helper.basis * Vector3(0.0, 0.17, -0.14)
		_sack_nodes[_helper_sack].position = sacks[_helper_sack]["position"]
		_sack_nodes[_helper_sack].animate_carried(dt, Vector3.ZERO)


func _set_helper_state(state: String, tool: String) -> void:
	if state not in ["walking", "carrying"]: _clear_helper_return()
	if helper_state == state and helper_tool == tool:
		return
	helper_state = state
	helper_tool = tool
	_helper_clock = 0.0
	helper_action_progress = 0.0
	changed.emit()


func _helper_capacity(kind: String) -> int:
	return 24 if kind == "dirt" else (12 if kind == "crystals" else 5)


func _collect_helper_piece(index: int, kind: String) -> bool:
	if _helper_sack >= 0 and sacks[_helper_sack]["kind"] != kind:
		return false
	if _helper_sack < 0:
		_helper_sack = _new_sack(kind, _helper_position + _helper.basis * Vector3(0.0, 0.17, -0.14), "helper_carried", _helper_capacity(kind))
		if _helper_sack < 0:
			return false
		sacks[_helper_sack]["visual_scale"] = 0.40
		_sack_nodes[_helper_sack].scale = Vector3.ONE * 0.40
	if not _add_piece_to_sack(index, _helper_sack, "helper"):
		return false
	_helper_carry.append(index)
	interaction.emit("sack_fill", 0.3)
	changed.emit()
	return true


func _plan_helper_task() -> void:
	var held := _helper_carry.size()
	var kind: String = sacks[_helper_sack]["kind"] if _helper_sack >= 0 else ""
	if _helper_sack >= 0 and held >= int(sacks[_helper_sack]["capacity"]):
		_send_helper_to_bin()
		return
	# Ready player-ejected sacks take priority when the helper's hands are free.
	if held == 0:
		var sack_index := _nearest_helper_sack()
		if sack_index >= 0:
			helper_task = "sack"
			_helper_target = sack_index
			_helper_target_kind = sacks[sack_index]["kind"]
			_helper_target_position = sacks[sack_index]["position"]
			_set_helper_state("walking", "grab")
			return
	var piece_index := _nearest_helper_loose(kind)
	if piece_index >= 0:
		helper_task = "loose"
		_helper_target = piece_index
		_helper_target_kind = "dirt" if loose[piece_index]["kind"] == "dirt" else ("crystals" if loose[piece_index]["kind"] == "shard" else "hair")
		_helper_target_position = loose[piece_index]["position"]
		_set_helper_state("walking", "vacuum" if _helper_target_kind == "dirt" else "grab")
		return
	var source_index := _nearest_helper_source(kind)
	if source_index >= 0:
		if sources[source_index]["kind"] == "mud":
			var blocker := _mud_crystal_blocker(_helper_source_point(sources[source_index]))
			if blocker >= 0:
				if held > 0:
					_send_helper_to_bin()
					return
				source_index = blocker
		helper_task = "source"
		_helper_target = source_index
		_helper_target_kind = sources[source_index]["kind"]
		_helper_target_position = _helper_source_point(sources[source_index])
		_set_helper_state("walking", {"mud": "brush", "crystal": "hammer", "hair": "roller"}[_helper_target_kind])
		return
	if held > 0:
		_send_helper_to_bin()
	else:
		helper_task = "done" if completion_awarded else ""
		_helper_target = -1
		_helper_target_kind = ""
		_set_helper_state("done" if completion_awarded else "waiting", "")
		# Recheck finite pending particle flights or the player's held sack.
		_helper_clock = 0.0


func _helper_target_valid() -> bool:
	if _helper_target < 0:
		return false
	if helper_task == "source":
		if _helper_target >= sources.size() or bool(sources[_helper_target]["depleted"]):
			return false
		var next_position := _helper_source_point(sources[_helper_target])
		if sources[_helper_target]["kind"] == "mud" and next_position != _helper_target_position:
			# Moving to another dirty pixel is a new brush pass. Starting the
			# stroke at its new center keeps walking travel out of grain/reversal
			# detection, which otherwise can lock a diagonal pass indefinitely.
			_helper_last_work = next_position
			if is_instance_valid(carpet_soil): carpet_soil.end_pass()
		_helper_target_position = next_position
		if _helper_target_position.x == INF:
			return false
	elif helper_task == "sack":
		if sacks[_helper_target]["state"] != "ground":
			return false
		_helper_target_position = sacks[_helper_target]["position"]
	elif helper_task == "loose":
		if loose[_helper_target]["state"] != "loose":
			return false
		_helper_target_position = loose[_helper_target]["position"]
	elif helper_task == "crystal_pile":
		if _helper_target >= sources.size(): return false
		var remaining := false
		for piece in loose:
			if int(piece["source"]) == _helper_target and piece["kind"] == "shard" and piece["state"] in ["airborne", "loose", "helper_pile", "helper_gathering"]:
				remaining = true
				break
		if not remaining: return false
		_helper_target_position = sources[_helper_target]["position"]
	return true


func _nearest_helper_source(held_kind: String) -> int:
	var result := -1
	var nearest := INF
	for source in sources:
		if bool(source["depleted"]):
			continue
		var work_point := _helper_source_point(source)
		if work_point.x == INF:
			continue
		var kind := "dirt" if source["kind"] == "mud" else ("crystals" if source["kind"] == "crystal" else "hair")
		if not held_kind.is_empty() and held_kind != kind:
			continue
		var distance := _flat(work_point).distance_squared_to(_flat(_helper_position))
		if distance < nearest:
			nearest = distance
			result = int(source["id"])
	return result


func _helper_source_point(source: Dictionary) -> Vector3:
	if source["kind"] == "mud":
		return _soil_dirty_target(_helper_position)
	return source["position"]


func _mud_crystal_blocker(point: Vector3) -> int:
	var nearest := 0.35
	var result := -1
	for source in sources:
		if source["kind"] != "crystal" or bool(source["depleted"]):
			continue
		var distance := _flat(point).distance_to(_flat(source["position"]))
		if distance < nearest:
			nearest = distance
			result = int(source["id"])
	return result


func _helper_resolve_blocker(index: int) -> void:
	if _helper_sack >= 0 and sacks[_helper_sack]["kind"] != "crystals":
		_send_helper_to_bin()
		return
	helper_task = "source"
	_helper_target = index
	_helper_target_kind = "crystal"
	_helper_target_position = sources[index]["position"]
	_set_helper_state("walking", "hammer")


func _nearest_helper_sack() -> int:
	var result := -1
	var nearest := INF
	for sack in sacks:
		if sack["state"] != "ground":
			continue
		var distance := _flat(sack["position"]).distance_squared_to(_flat(_helper_position))
		if distance < nearest:
			nearest = distance
			result = int(sack["id"])
	return result


func _nearest_helper_loose(held_kind: String = "", max_distance: float = 10.0, source_id: int = -1) -> int:
	var result := -1
	var nearest := max_distance
	for piece in loose:
		if piece["state"] != "loose":
			continue
		if source_id >= 0 and int(piece["source"]) != source_id:
			continue
		var kind := "dirt" if piece["kind"] == "dirt" else ("crystals" if piece["kind"] == "shard" else "hair")
		if not held_kind.is_empty() and kind != held_kind:
			continue
		var distance := _flat(piece["position"]).distance_to(_flat(_helper_position))
		if distance < nearest:
			nearest = distance
			result = int(piece["id"])
	return result


func _helper_vacuum_step() -> void:
	var pending := _helper_pending_count()
	var held := _helper_carry.size()
	if held + pending >= _helper_capacity("dirt"):
		if pending == 0:
			_send_helper_to_bin()
		return
	if _helper_pickup_clock > 0.0:
		return
	var index := _nearest_helper_loose("dirt", 0.42)
	if index < 0:
		if pending == 0:
			_set_helper_state("idle", "")
		return
	var piece: Dictionary = loose[index]
	piece["state"] = "helper_vacuuming"
	piece["start"] = piece["position"]
	piece["age"] = 0.0
	if not bool(piece["vacuum_paid"]):
		piece["vacuum_paid"] = true
		_award(1, "Companion vacuumed dirt")
	interaction.emit("vacuum_pickup", 0.25)
	_helper_pickup_clock = 0.075
	helper_action_progress = float(held + pending + 1) / float(_helper_capacity("dirt"))
	changed.emit()


func _start_helper_pile(source_id: int) -> void:
	helper_task = "crystal_pile"
	_helper_target = source_id
	_helper_target_kind = "crystals"
	_helper_target_position = sources[source_id]["position"]
	_helper_pile_position = _helper_target_position + Vector3(0.07, 0.018, 0.045)
	_helper_pickup_clock = 0.35
	_set_helper_state("gathering", "grab")


func _helper_gather_step() -> void:
	_clean_helper_pile()
	if _helper_pickup_clock > 0.0:
		return
	var index := _nearest_helper_loose("crystals", 0.7, _helper_target)
	if index >= 0:
		var piece: Dictionary = loose[index]
		piece["state"] = "helper_gathering"
		piece["start"] = piece["position"]
		piece["age"] = 0.0
		_helper_pile.append(index)
		_helper_pickup_clock = 0.24
		helper_action_progress = minf(1.0, float(_helper_pile.size()) / 4.0)
		changed.emit()
		return
	for piece in loose:
		if int(piece["source"]) == _helper_target and piece["kind"] == "shard" and piece["state"] in ["airborne", "helper_gathering"]:
			return
	if not _helper_pile.is_empty():
		_set_helper_state("bagging", "grab")
		_helper_pickup_clock = 0.4
	else:
		_set_helper_state("idle", "")


func _helper_bag_step() -> void:
	if helper_task == "loose" and _helper_target_kind == "hair":
		if _helper_pickup_clock > 0.0:
			return
		if _helper_target >= 0 and loose[_helper_target]["state"] == "loose":
			_collect_helper_piece(_helper_target, "hair")
		_set_helper_state("idle", "")
		return
	_clean_helper_pile()
	if _helper_carry.size() >= _helper_capacity("crystals"):
		_release_helper_pile()
		_send_helper_to_bin()
		return
	if _helper_pickup_clock > 0.0:
		return
	if _helper_pile.is_empty():
		_set_helper_state("idle", "")
		return
	var index: int = _helper_pile.pop_back()
	if loose[index]["state"] == "helper_pile":
		_collect_helper_piece(index, "crystals")
		_helper_pickup_clock = 0.22
		helper_action_progress = float(_helper_carry.size()) / float(_helper_capacity("crystals"))


func _take_helper_ground_sack(index: int) -> void:
	if sacks[index]["state"] != "ground" or _helper_sack >= 0:
		_set_helper_state("idle", "")
		return
	_helper_sack = index
	sacks[index]["state"] = "helper_carried"
	sacks[index]["visual_scale"] = 0.40
	_sack_nodes[index].scale = Vector3.ONE * 0.40
	_helper_carry.assign(sacks[index]["pieces"])
	for piece_index in _helper_carry:
		loose[piece_index]["owner"] = "helper"
	interaction.emit("sack_pickup", 0.5)
	_send_helper_to_bin()


func _send_helper_to_bin() -> void:
	if _helper_sack < 0:
		_set_helper_state("idle", "")
		return
	helper_task = "bin"
	_helper_target = -1
	_helper_target_kind = "bin"
	_helper_target_position = Vector3(bin_position.x, SURFACE_Y, bin_position.z)
	_set_helper_state("carrying", "grab")


func _clean_helper_pile() -> void:
	for offset in range(_helper_pile.size() - 1, -1, -1):
		if loose[_helper_pile[offset]]["state"] not in ["helper_pile", "helper_gathering"]:
			_helper_pile.remove_at(offset)


func _release_helper_pile() -> void:
	for piece in loose:
		if piece["state"] in ["helper_pile", "helper_gathering", "helper_vacuuming"]:
			piece["state"] = "loose"
			var position: Vector3 = piece["position"]
			position.x = clampf(position.x, -1.48, 1.48)
			position.z = clampf(position.z, -1.72, 1.72)
			position.y = SURFACE_Y + 0.018
			piece["position"] = position
			piece["velocity"] = Vector3.ZERO
			_loose_nodes[int(piece["id"])].position = position
	_helper_pile.clear()


func _disable_helper_work() -> void:
	_clear_helper_return()
	_release_helper_pile()
	if _helper_sack >= 0:
		sacks[_helper_sack]["state"] = "ground"
		_helper_sack = -1
		_helper_carry.clear()
		changed.emit()
	helper_task = ""
	_helper_target = -1
	_helper_target_kind = ""
	_set_helper_state("idle", "")
	if _helper.has_method("set_work_tool"):
		_helper.set_work_tool("")


func _helper_pending_count() -> int:
	var count := 0
	for piece in loose:
		if piece["state"] == "helper_vacuuming":
			count += 1
	return count


func _helper_contact_position() -> Vector3:
	return _helper_position + _helper.basis * Vector3(0.0, 0.035, -0.16)


func _pile_offset(index: int) -> Vector3:
	return Vector3(cos(float(index) * 2.4), 0.0, sin(float(index) * 2.4)) * 0.035


func _face_helper(target: Vector3) -> void:
	var direction := target - _helper_position
	if _flat(direction).length() > 0.005:
		_helper.rotation.y = atan2(direction.x, direction.z) + PI


func _move_helper(target: Vector3, dt: float, speed: float) -> float:
	target.y = SURFACE_Y
	var destination := target
	if _helper_returning:
		var task_key := "%s:%d:%s" % [helper_task, _helper_target, _helper_target_kind]
		if task_key != _helper_return_task or target.distance_squared_to(_helper_return_destination) > 0.0001:
			# Drop stale waypoints when a real target changes, then route from
			# the helper's current position without changing his chosen job.
			_helper_return_path.clear()
			_helper_return_task = task_key
			_helper_return_destination = target
			var space := HelperSpace.describe(get_parent().get_node_or_null("UpgradeRoom"), self, bin_position)
			_helper_return_path = HelperSpace.return_path(_helper_position, target, space)
		if _helper_return_path.is_empty():
			# A layout can close a route. Keep the job instead of crossing a
			# solid prop; a changed target or another hit builds a fresh route.
			return _helper_position.distance_to(target)
		destination = _helper_return_path[0]
	var direction := destination - _helper_position
	if direction.length() > 0.005:
		_helper.rotation.y = lerp_angle(_helper.rotation.y, atan2(direction.x, direction.z) + PI, minf(1.0, dt * 7.0))
	_helper_position = _helper_position.move_toward(destination, speed * dt)
	if _helper_returning and _helper_position.distance_squared_to(destination) <= 0.000001:
		_helper_return_path.remove_at(0)
		if _helper_return_path.is_empty(): _clear_helper_return()
	return _helper_position.distance_to(target)


func _clear_helper_return() -> void:
	_helper_returning = false
	_helper_return_path.clear()
	_helper_return_destination = Vector3(INF, INF, INF)
	_helper_return_task = ""


func _update_carried_visuals(dt: float = 0.0) -> void:
	if _carried_sack >= 0:
		sacks[_carried_sack]["position"] = _carry_anchor
		_sack_nodes[_carried_sack].position = _carry_anchor
		_sack_nodes[_carried_sack].animate_carried(dt, _carry_velocity)
	_sync_legacy_pile()


func _sync_legacy_pile() -> void:
	# Original pile inspection now describes ready dust sacks, not a hidden
	# second waste store. Actual contents remain in the per-item ledger.
	_pile_count = 0
	_pile_carried = _carried_sack >= 0 and sacks[_carried_sack]["kind"] == "dirt"
	var found_position := false
	for sack in sacks:
		if sack["kind"] != "dirt" or sack["state"] not in ["ground", "ejecting"]:
			continue
		_pile_count += int(sack["count"])
		if not found_position:
			pile_position = sack["position"]
			found_position = true


func _sync_tool() -> void:
	for kind in _tool_nodes:
		var node: Node3D = _tool_nodes[kind]
		node.visible = active and _contacting and kind == selected_tool
		if node.visible:
			node.position = _contact_world + Vector3(0.0, 0.035, 0.0)
			if kind == "hammer":
				var recoil := sin(_hammer_swing / HAMMER_RECOIL_TIME * PI) * 0.65
				node.rotation = _hammer_sway + Vector3(recoil, 0.0, 0.0)
				# Hold the very bottom of the handle steady; the whole shaft and
				# head swing from this hand position, including impact recoil.
				node.position += HAMMER_HANDLE_BASE - node.basis * HAMMER_HANDLE_BASE
	if is_instance_valid(_vacuum):
		_vacuum.set_target(_contact_world)
		_vacuum.set_running(active and _contacting and selected_tool == "vacuum")


func _brush_reachable(from: Vector3, to: Vector3) -> Vector3:
	var reachable := to
	var nearest := from.distance_to(to)
	for source in sources:
		if source["kind"] != "crystal" or bool(source["depleted"]):
			continue
		var center: Vector3 = source["position"]
		if _flat(from).distance_to(_flat(center)) < 0.22 and _flat(to).distance_to(_flat(center)) > _flat(from).distance_to(_flat(center)):
			# A stroke beginning on an obstruction must still be able to retreat.
			continue
		if _segment_distance(center, from, to) > 0.22:
			continue
		var flat_direction := to - from
		flat_direction.y = 0.0
		if flat_direction.length() < 0.001:
			continue
		flat_direction = flat_direction.normalized()
		var projection := maxf(0.0, (center - from).dot(flat_direction) - 0.22)
		if projection < nearest:
			nearest = projection
			reachable = from + flat_direction * projection
	return reachable


func _check_completion() -> void:
	if completion_awarded or _source_work_done < _source_work_total or _deposited < _planned_waste:
		return
	completion_awarded = true
	_award(25, "Exercise complete")
	interaction.emit("complete", 1.0)
	changed.emit()
	completed.emit()


func _award(amount: int, reason: String) -> void:
	coins += amount
	rewarded.emit(amount, reason)


func _depleted_sources() -> int:
	var count := 0
	for source in sources:
		if bool(source["depleted"]):
			count += 1
	return count


func _player_carried_count() -> int:
	return int(sacks[_carried_sack]["count"]) if _carried_sack >= 0 else 0


func _fit_visual(node: MeshInstance3D, kind: String, dimensions: Vector3) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.mesh = Models.mesh(kind)
	node.material_override = Models.material(kind)
	var bounds := node.mesh.get_aabb().size
	node.scale = Vector3(dimensions.x / maxf(bounds.x, 0.001), dimensions.y / maxf(bounds.y, 0.001), dimensions.z / maxf(bounds.z, 0.001))


func _floor_origin(position: Vector3, node: MeshInstance3D) -> Vector3:
	return position - Vector3(0.0, node.mesh.get_aabb().position.y * node.scale.y, 0.0)


func _bounded(world: Vector3) -> Vector3:
	return Vector3(clampf(world.x, -1.65, 1.65), SURFACE_Y, clampf(world.z, -1.85, 1.85))


func _near_bin(world: Vector3) -> bool:
	return _flat(world).distance_to(Vector2(bin_position.x, bin_position.z)) < BIN_RADIUS


func _flat(world: Vector3) -> Vector2:
	return Vector2(world.x, world.z)


func _segment_distance(point: Vector3, from: Vector3, to: Vector3) -> float:
	var start := _flat(from)
	var end := _flat(to)
	var offset := end - start
	var t := clampf((_flat(point) - start).dot(offset) / maxf(offset.length_squared(), 0.000001), 0.0, 1.0)
	return _flat(point).distance_to(start + offset * t)
