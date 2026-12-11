extends Node3D
## The paid worker follows real tool paths. The room owns masks, saves and money.
const Models = preload("res://scripts/gym_debris_models.gd")
const WaterJet = preload("res://scripts/water_jet.gd")
const Appearance = preload("res://scripts/avatar_catalog.gd")
const Pirate = preload("res://assets/character/pirate_hat.glb")
const Beanie = preload("res://assets/character/beanie.glb")
const HELPER_AUTHOR_SCALE := 0.144
var state := "waiting"
var tool := 0
var paused_reason := "starting"
var job_id := ""
var strokes := 0
var work := 0.0
var passes := 0
var lane := 0
var _room: Node
var _visual: Node3D
var _jet: Node3D
var _hose: Node3D
var _blade: Node3D
var _pirate: Node3D
var _beanie: Node3D
var _body_material: StandardMaterial3D
var _appearance: Dictionary = {}
var _position := Vector3.ZERO
var _start := Vector3.ZERO
var _finish := Vector3.ZERO
var _last_contact := Vector3.ZERO
var _accumulator := 0.0
var _yield_seconds := 0.9
var _lane_count := 1
var _stage := ""
var _configured := false
var _resume_state := "walking"
var _parking_step := 0
var _parking_side := 1.0
var _work_yaw := 0.0


func configure(room: Node) -> void:
	if _configured: return
	_configured = true
	_room = room
	_visual = Models.create_helper()
	_visual.name = "Worker"
	add_child(_visual)
	_visual.scale = Vector3.ONE * _room.cleaner_visual_scale
	_body_material = StandardMaterial3D.new()
	_body_material.roughness = 0.75
	for part: String in ["Body", "LeftFoot", "RightFoot", "LeftArm", "RightArm"]:
		(_visual.get_node(part) as MeshInstance3D).material_override = _body_material
	var body: Node3D = _visual.get_node("Body")
	_pirate = Pirate.instantiate()
	_beanie = Beanie.instantiate()
	for hat: Node3D in [_pirate, _beanie]:
		body.add_child(hat)
		hat.scale = Vector3.ONE * HELPER_AUTHOR_SCALE
		hat.position = -body.position
		for mesh: MeshInstance3D in hat.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hose = _wet_tool("HandHose", Vector3(0.045, 0.055, 0.12), Color("3b9caa"))
	_blade = _wet_tool("HandSqueegee", Vector3(0.44, 0.028, 0.06), Color("354f59"))
	_jet = WaterJet.new()
	_jet.name = "WorkerWater"
	add_child(_jet)
	_jet.setup(_room.soil.footprint)
	_jet.water_contact.connect(_on_water_contact)
	_jet.set_process(false)
	_position = _room.cleaner_rest_position
	_visual.position = _position
	set_appearance(_room.shop_state.appearance)
	set_process(false)
	set_physics_process(false)


func _wet_tool(label: String, size: Vector3, color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = label
	_visual.add_child(root)
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.position = Vector3(0, 0.045 if label == "HandSqueegee" else 0.14, -0.17)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.75
	mesh.material_override = material
	root.add_child(mesh)
	var handle := MeshInstance3D.new()
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.010
	shaft.bottom_radius = 0.010
	shaft.height = 0.15
	shaft.radial_segments = 6
	handle.mesh = shaft
	handle.position = Vector3(0, 0.11, -0.11)
	handle.rotation.x = -0.7
	handle.material_override = material
	handle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(handle)
	root.hide()
	return root


func set_appearance(appearance: Dictionary) -> void:
	_appearance = Appearance.sanitize_appearance(appearance)
	if is_instance_valid(_visual):
		_visual.set_outfit(str(_appearance.outfit_id))
		_body_material.albedo_color = Appearance.color_for(str(_appearance.color_id))
		_pirate.visible = str(_appearance.hat_id) == "pirate"
		_beanie.visible = str(_appearance.hat_id) == "beanie"


func player_contact() -> void:
	_yield_seconds = 1.1
	suspend("player")


func suspend(reason: String) -> void:
	paused_reason = reason
	if state != "waiting": _resume_state = state
	if state == "working": _room.soil.end_pass()
	if state != "waiting": _accumulator = 0.0
	state = "waiting"
	if is_instance_valid(_jet) and (_jet.emitting or _jet.started_at >= 0.0): _jet.reset()
	if is_instance_valid(_visual):
		_visual.set_work_tool("")
	_hose.hide()
	_blade.hide()


func tick(delta: float) -> void:
	if not _configured or not is_finite(delta) or delta <= 0.0: return
	var dt := clampf(delta, 0.0, 0.1)
	var reason: String = _room.autonomous_cleaner_pause_reason()
	visible = _room.autonomous_cleaner_enabled and not _room.leaving_scene
	if not reason.is_empty():
		var was_transition := paused_reason == "transition"
		suspend(reason)
		if reason == "transition":
			if not was_transition:
				_parking_step = 0
				_parking_side = -1.0 if _position.x < 0.0 else 1.0
			_park(dt)
		return
	if _yield_seconds > 0.0:
		_yield_seconds = maxf(0.0, _yield_seconds - dt)
		suspend("player")
		return
	paused_reason = ""
	_visual.show()
	_visual.scale = Vector3.ONE * _room.cleaner_visual_scale
	(_visual.get_node("Brush") as Node3D).scale.x = _room.tool_width
	var next_stage := "%s/%d/%d" % [_room.contract_job_id, _room.soil.wash_cycle, _room.soil.recommended_tool()]
	if job_id != _room.contract_job_id:
		job_id = _room.contract_job_id
		strokes = 0
		work = 0.0
		passes = 0
		_stage = ""
	if _stage != next_stage:
		_stage = next_stage
		tool = _room.soil.recommended_tool()
		lane = 0
		passes = 0
		_plan_lane()
	elif state == "waiting":
		state = _resume_state
		if state == "working":
			_last_contact = _contact_from_feet(_position)
			_accumulator = 0.0
			_room.soil.begin_pass()
	if state == "walking":
		var target := _feet_for(_start)
		_move(target, _room.cleaner_walk_speed * dt)
		_present("walking", dt)
		if _position.distance_to(target) <= 0.015:
			state = "working"
			_visual.rotation.y = _work_yaw
			_last_contact = _start
			_accumulator = 0.0
			_room.soil.begin_pass()
	elif state == "working":
		_visual.rotation.y = _work_yaw
		var before := _contact_from_feet(_position)
		_move(_feet_for(_finish), _room.cleaner_work_speed * dt)
		var contact := _contact_from_feet(_position)
		work += before.distance_to(contact)
		_accumulator += dt
		_present("vacuuming" if tool == 2 else "brushing", dt)
		if tool == 2:
			_tick_water(dt)
		elif _accumulator >= _room.cleaner_work_interval or contact.distance_to(_finish) < 0.015:
			_room.apply_cleaner_stroke(tool, _last_contact, contact, _accumulator)
			_last_contact = contact
			_accumulator = 0.0
			strokes += 1
		if contact.distance_to(_finish) < 0.015:
			_room.soil.end_pass()
			_next_lane()
	_room._advance_wet_tool()


func _plan_lane() -> void:
	var width: float = _room.cleaner_brush_half().x * 1.55 if tool == 0 else 0.45
	_lane_count = maxi(2, ceili(1.94 / maxf(width, 0.08)) + 1)
	var x := lerpf(-0.97, 0.97, float(lane) / float(_lane_count - 1))
	var forward := (lane + passes) % 2 == 0
	_start = Vector3(x, _room.CARPET_PLANE_Y, -1.83 if forward else 1.83)
	_finish = Vector3(x, _room.CARPET_PLANE_Y, 1.83 if forward else -1.83)
	_work_yaw = PI if forward else 0.0
	state = "walking"
	_resume_state = "walking"
	_accumulator = 0.0
	_jet.reset()


func _next_lane() -> void:
	lane += 1
	if lane >= _lane_count:
		lane = 0
		passes += 1
	_plan_lane()


func _feet_for(contact: Vector3) -> Vector3:
	var forward := Vector3(-sin(_work_yaw), 0, -cos(_work_yaw))
	return contact - forward * 0.17 * _room.cleaner_visual_scale


func _contact_from_feet(feet: Vector3) -> Vector3:
	var forward := Vector3(-sin(_work_yaw), 0, -cos(_work_yaw))
	return feet + forward * 0.17 * _room.cleaner_visual_scale


func _move(target: Vector3, distance: float) -> void:
	var previous := _position
	_position = _position.move_toward(target, distance)
	_visual.position = _position
	var movement := _position - previous
	if state != "working" and Vector2(movement.x, movement.z).length_squared() > 0.000001:
		_visual.rotation.y = atan2(-movement.x, -movement.z)


func _park(dt: float) -> void:
	# Clear the nearest edge during the vacuum tail, then walk around the
	# carpet instead of crossing back through the completed roll's corridor.
	var rest: Vector3 = _room.cleaner_rest_position
	if _position.distance_to(rest) <= 0.02:
		_present("idle", dt)
		return
	var target := Vector3(_parking_side * 1.28, rest.y, _position.z)
	if _parking_step == 0 and (absf(_position.x) >= 1.20 or absf(_position.z) >= 1.85): _parking_step = 1
	if _parking_step == 1: target = Vector3(_parking_side * 1.28, rest.y, 1.95 if rest.z >= 0.0 else -1.95)
	elif _parking_step >= 2: target = rest
	_move(target, _room.cleaner_walk_speed * dt)
	_present("walking" if _position.distance_to(rest) > 0.02 else "idle", dt)
	if _position.distance_to(target) < 0.02: _parking_step = mini(_parking_step + 1, 2)
	if _room.rug_phase == _room.RugPhase.DEPARTING and absf(_position.x) < 1.20 and absf(_position.z) < 1.85:
		_visual.hide()
	else:
		_visual.show()


func _present(animation: String, dt: float) -> void:
	_visual.set_work_tool("brush" if tool == 0 and state == "working" else "")
	_hose.visible = tool == 2 and state == "working"
	_blade.visible = tool == 1 and state == "working"
	_visual.animate_work(animation, dt)


func _tick_water(dt: float) -> void:
	if not _jet.enabled: _jet.set_enabled(true)
	if _jet.upgrade_level != _room.hose_upgrade_level: _jet.set_upgrade_level(_room.hose_upgrade_level)
	_jet.set_emission_locked(_room.soil.water_stage_complete())
	var nozzle := _visual.transform * Vector3(0, 0.14, -0.22)
	var direction := (_visual.basis * Vector3(0, -0.94, -0.34)).normalized()
	_jet.set_emitter(true, nozzle, direction)
	_jet._process(dt)
	_jet.set_process(false)


func _on_water_contact(point: Vector3, radius: float, amount: float) -> void:
	if not _room.autonomous_cleaner_pause_reason().is_empty() or tool != 2: return
	_room.apply_cleaner_water(point, radius, amount)
	strokes += 1


func debug_stats() -> Dictionary:
	return {"state": state, "tool": tool, "position": _position, "strokes": strokes,
		"work": work, "paused_reason": paused_reason, "job_id": job_id,
		"lane": lane, "passes": passes, "lane_count": _lane_count,
		"visual_scale": _room.cleaner_visual_scale if _configured else 1.0,
		"visible": visible, "appearance": _appearance.duplicate(),
		"wardrobe": _visual.visual_state() if is_instance_valid(_visual) else {}}
