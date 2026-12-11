extends Node3D
const Wardrobe = preload("res://scripts/avatar_wardrobe.gd")
## Presentation only. The controller supplies the selected tool, state and clock.
## All meshes exist before work begins; action changes only update transforms.
const TOOL_PIVOTS := {
	"brush": Vector3(0, 0.14, -0.015),
	"hammer": Vector3(0, 0.14, -0.015),
	"roller": Vector3(0, 0.14, -0.015),
	"vacuum": Vector3(0, 0.14, -0.015),
	"grab": Vector3(0, 0.18, -0.09),
}
var work_tool := ""
var work_state := "idle"
var outfit_id := "none"
var _wardrobe: RefCounted
var _clock := 0.0
var _state_age := 0.0
var _strike_age := 1.0
var _bound := false
var _body: Node3D
var _left_foot: Node3D
var _right_foot: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _tools: Dictionary = {}
var _tumbling := false
var _tumble_phase := "idle"
var _tumble_progress := 0.0
var _recovery_progress := 0.0
var _tumble_clock := 0.0
var _tumble_strength := 1.0
var _wall_normal := Vector3.ZERO
var _wall_progress := 0.0


func _ready() -> void:
	_bind_parts()
	set_process(false)
	set_physics_process(false)
	_apply_pose()


func set_work_tool(kind: String) -> void:
	work_tool = kind if TOOL_PIVOTS.has(kind) else ""
	_bind_parts()
	_apply_pose()


func setup_wardrobe() -> void:
	if _wardrobe != null: return
	_wardrobe = Wardrobe.new()
	_wardrobe.setup_helper(self)
	_wardrobe.set_outfit(outfit_id)


func set_outfit(id: String) -> void:
	setup_wardrobe()
	_wardrobe.set_outfit(id)
	outfit_id = _wardrobe.outfit_id


func animate_work(state: String, delta: float) -> void:
	_bind_parts()
	var dt := clampf(delta, 0.0, 0.1)
	if _wardrobe != null: _wardrobe.advance_effects(dt)
	_clock = fmod(_clock + dt, 1024.0)
	_strike_age = minf(_strike_age + dt, 1.0)
	if state != work_state:
		work_state = state
		_state_age = 0.0
	else:
		_state_age += dt
	_apply_pose()


func play_strike() -> void:
	# Damage and sound occur at this same instant. The head contacts first,
	# then recovers into a raised ready pose until the next actual strike.
	_strike_age = 0.0
	_bind_parts()
	_apply_pose()


func animate_tumble(phase: String, progress: float, recovery: float, delta: float, strength: float = 1.0, wall_normal: Vector3 = Vector3.ZERO, wall_progress: float = 0.0) -> void:
	_bind_parts()
	var dt := clampf(delta, 0.0, 0.1)
	if not _tumbling: _tumble_clock = 0.0
	_tumbling = true
	_tumble_phase = phase
	_tumble_progress = clampf(progress, 0.0, 1.0)
	_recovery_progress = clampf(recovery, 0.0, 1.0)
	_tumble_strength = clampf(strength, 0.0, 1.0)
	_wall_normal = wall_normal
	_wall_progress = clampf(wall_progress, 0.0, 1.0)
	_tumble_clock += dt
	if _wardrobe != null: _wardrobe.advance_effects(dt)
	_apply_pose()


func end_tumble() -> void:
	_tumbling = false
	_tumble_phase = "idle"
	_tumble_progress = 0.0
	_recovery_progress = 0.0
	_tumble_clock = 0.0
	_tumble_strength = 1.0
	_wall_normal = Vector3.ZERO
	_wall_progress = 0.0
	_apply_pose()


func visual_state() -> Dictionary:
	var visible_tool := ""
	for kind: String in _tools:
		if (_tools[kind] as Node3D).visible: visible_tool = kind
	return {"tool": work_tool, "state": work_state, "visible_tool": visible_tool,
		"tool_count": _tools.size(), "state_age": _state_age, "strike_age": _strike_age,
		"tumbling": _tumbling, "tumble_phase": _tumble_phase, "tumble_progress": _tumble_progress,
		"recovery_progress": _recovery_progress,
		"tumble_strength": _tumble_strength,
		"wall_normal": _wall_normal, "wall_progress": _wall_progress,
		"outfit_id": outfit_id, "wardrobe": _wardrobe.debug_stats() if _wardrobe != null else {}}


func _bind_parts() -> void:
	if _bound or not has_node("Body"): return
	_bound = true
	_body = get_node("Body")
	_left_foot = get_node("LeftFoot")
	_right_foot = get_node("RightFoot")
	_left_arm = get_node("LeftArm")
	_right_arm = get_node("RightArm")
	for kind: String in TOOL_PIVOTS:
		_tools[kind] = get_node(kind.capitalize())


func _apply_pose() -> void:
	if not _bound: return
	_body.scale = Vector3.ONE
	if _tumbling:
		_apply_tumble_pose()
		return
	var walking := work_state == "walking" or work_state == "carrying"
	var carrying := work_state == "carrying" or work_state == "depositing"
	var quiet := work_state == "idle" or work_state == "waiting" or work_state == "done"
	var tool_kind := "grab" if carrying else work_tool
	var phase := _clock * 9.0
	_body.rotation = Vector3.ZERO
	_left_arm.rotation = Vector3.ZERO
	_right_arm.rotation = Vector3.ZERO
	_left_foot.rotation = Vector3(sin(phase) * 0.42 if walking else 0.0, 0, 0)
	_right_foot.rotation = Vector3(-sin(phase) * 0.42 if walking else 0.0, 0, 0)
	for kind: String in _tools:
		var tool: Node3D = _tools[kind]
		tool.position = TOOL_PIVOTS[kind]
		tool.rotation = Vector3.ZERO
		tool.visible = not quiet and kind == tool_kind
	if quiet:
		if work_state == "done":
			# A single small cheer settles into a relaxed victory pose.
			var cheer := maxf(0.0, 1.0 - _state_age / 0.85)
			var lift := 0.18 + sin(minf(_state_age / 0.85, 1.0) * PI) * cheer
			_left_arm.rotation.z = -lift
			_right_arm.rotation.z = lift
		return
	if carrying:
		_left_arm.rotation.x = 0.62
		_right_arm.rotation.x = 0.62
		if work_state == "depositing":
			var lift := sin(minf(_state_age / 0.45, 1.0) * PI) * 0.30
			_left_arm.rotation.x += lift
			_right_arm.rotation.x += lift
			(_tools.grab as Node3D).position.y += lift * 0.04
		return
	if walking:
		_left_arm.rotation.x = sin(phase) * 0.12
		_right_arm.rotation.x = sin(phase) * 0.12
		return
	match work_state:
		"brushing":
			_body.rotation.x = 0.09
			var stroke := sin(_clock * 11.0)
			(_tools.brush as Node3D).position.z += stroke * 0.027
			_left_arm.rotation.x = stroke * 0.15
			_right_arm.rotation.x = stroke * 0.15
		"hammering":
			# The hammer mesh is authored around its grip, so the head lifts.
			var strike := smoothstep(0.025, 0.30, _strike_age)
			(_tools.hammer as Node3D).rotation.x = strike * 1.12
			_right_arm.rotation.x = strike * 0.75
			_left_arm.rotation.x = strike * 0.45
			_body.rotation.x = 0.05 - strike * 0.04
		"rolling":
			var roll := sin(_clock * 7.0)
			(_tools.roller as Node3D).position.z += roll * 0.035
			_left_arm.rotation.x = roll * 0.17
			_right_arm.rotation.x = roll * 0.17
			_body.rotation.x = 0.08
		"vacuuming":
			_body.rotation.x = 0.06
			(_tools.vacuum as Node3D).position.x += sin(_clock * 5.0) * 0.017
		"gathering", "bagging":
			var scoop := 0.5 + sin(_clock * 6.0) * 0.5
			_left_arm.rotation.x = 0.2 + scoop * 0.45
			_right_arm.rotation.x = 0.2 + scoop * 0.45
			(_tools.grab as Node3D).position = Vector3(0, 0.13 + scoop * 0.05, -0.10)
			_body.rotation.x = (1.0 - scoop) * 0.15


func _apply_tumble_pose() -> void:
	for kind: String in _tools:
		(_tools[kind] as Node3D).visible = false
	if _tumble_phase in ["wall_spring", "wall_splat", "wall_fall"]:
		_apply_wall_pose()
		return
	var vigor := lerpf(0.15, 1.0, _tumble_strength)
	var wave := _tumble_clock * lerpf(9.0, 21.0, _tumble_strength)
	var settle := smoothstep(0.0, 1.0, _recovery_progress) if _tumble_phase == "getting_up" else 0.0
	var flail := (1.0 - settle) * vigor
	_body.rotation = Vector3(sin(wave * 0.73) * 0.10, sin(wave * 0.52) * 0.12, sin(wave * 0.87) * 0.08) * flail
	_left_arm.rotation = Vector3(-0.55 + sin(wave) * 1.05, -0.25, -1.0 + cos(wave * 0.83) * 0.52) * flail
	_right_arm.rotation = Vector3(0.45 - sin(wave + 1.1) * 1.15, 0.25, 1.0 - cos(wave * 0.91) * 0.52) * flail
	_left_foot.rotation = Vector3(sin(wave * 0.82 + 0.5) * 1.15, 0.0, -0.42 - cos(wave) * 0.28) * flail
	_right_foot.rotation = Vector3(-sin(wave * 0.96 + 0.8) * 1.15, 0.0, 0.42 + cos(wave * 0.85) * 0.28) * flail
	if _tumble_phase == "getting_up":
		# A brief planted-arm push makes recovery legible from overhead too.
		var push := sin(_recovery_progress * PI) * 0.65 * vigor
		_body.rotation.x += push * 0.22
		_left_arm.rotation.x += push
		_right_arm.rotation.x += push


func _apply_wall_pose() -> void:
	# Local -Z faces the wall. Spread him flat for the impact silhouette, then
	# let the limbs droop as the controller topples him onto the floor.
	var fall := smoothstep(0.0, 1.0, _wall_progress) if _tumble_phase == "wall_fall" else 0.0
	var squash := sin(_wall_progress * PI) if _tumble_phase == "wall_spring" else 1.0 - fall
	_body.scale = Vector3(1.0 + squash * 0.20, 1.0 - squash * 0.08, 1.0 - squash * 0.62)
	_body.rotation = Vector3(0.0, 0.0, sin(_tumble_clock * 25.0) * 0.025 * (1.0 - fall))
	_left_arm.rotation = Vector3(0.08, 0.0, -1.55).lerp(Vector3(-0.25, 0.0, -0.50), fall)
	_right_arm.rotation = Vector3(0.08, 0.0, 1.55).lerp(Vector3(-0.45, 0.0, 0.65), fall)
	_left_foot.rotation = Vector3(0.0, 0.0, -0.40).lerp(Vector3(-0.30, 0.0, -0.10), fall)
	_right_foot.rotation = Vector3(0.0, 0.0, 0.40).lerp(Vector3(0.40, 0.0, 0.15), fall)
