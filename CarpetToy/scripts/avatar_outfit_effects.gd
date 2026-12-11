extends Node3D
## Fixed native geometry, advanced only by the actor's visible, unpaused clock.
## configure() owns this node's uniform scale. envelope_aabb() stays unscaled.
const IDS := ["phoenix", "storm", "void", "verdant", "astral"]
const MOTE_CAPACITY := 12
const ARC_CAPACITY := 16
const GLYPH_CAPACITY := 4
const ENVELOPE := AABB(Vector3(-1.0, 0.25, -0.95), Vector3(2.0, 2.05, 1.9))
static var _shared_meshes: Dictionary = {}
static var _shared_material: StandardMaterial3D

var outfit_id := "none"
var _preset := ""
var _configured := false
var _motion_enabled := true
var _helper := false
var _units := 1.0
var _phase := 0.0
var _advance_count := 0
var _mote_count := 0
var _arc_count := 0
var _glyph_count := 0
var _motes: MultiMeshInstance3D
var _arcs: MultiMeshInstance3D
var _glyphs: MultiMeshInstance3D
var _poses: Array[Transform3D] = []
var _colors := PackedColorArray()


func configure(units: float = 1.0, helper: bool = false) -> void:
	_units = maxf(absf(units), 0.0001)
	_helper = helper
	scale = Vector3.ONE * _units
	set_process(false)
	set_physics_process(false)
	if _configured: return
	_ensure_resources()
	_poses.resize(MOTE_CAPACITY + ARC_CAPACITY + GLYPH_CAPACITY)
	_poses.fill(Transform3D.IDENTITY)
	_colors.resize(_poses.size())
	_colors.fill(Color.WHITE)
	_motes = _batch("Motes", MOTE_CAPACITY, _shared_meshes.ember)
	_arcs = _batch("Arcs", ARC_CAPACITY, _shared_meshes.segment)
	_glyphs = _batch("Glyphs", GLYPH_CAPACITY, _shared_meshes.glyph)
	_configured = true
	_apply_preset()


func set_outfit(id: String) -> void:
	var preset := id if IDS.has(id) else ""
	if outfit_id == id and _preset == preset: return
	outfit_id = id
	_preset = preset
	_phase = 0.0
	if _configured: _apply_preset()


func set_motion_enabled(enabled: bool) -> void:
	_motion_enabled = enabled


func advance(delta: float) -> void:
	if not _configured or _preset.is_empty() or not _motion_enabled: return
	if not is_finite(delta) or delta <= 0.0: return
	_phase = fposmod(_phase + delta, 3600.0)
	_advance_count += 1
	_update_geometry()


func envelope_aabb() -> AABB:
	return ENVELOPE


func debug_pose(pool: String, index: int) -> Transform3D:
	var offset := _pool_offset(pool)
	if not _configured or offset < 0 or index < 0 or index >= _pool_capacity(pool): return Transform3D.IDENTITY
	return _poses[offset + index]


func debug_color(pool: String, index: int) -> Color:
	var offset := _pool_offset(pool)
	if not _configured or offset < 0 or index < 0 or index >= _pool_capacity(pool): return Color.WHITE
	return _colors[offset + index]


func _pool_offset(pool: String) -> int:
	match pool.to_lower():
		"motes": return 0
		"arcs": return MOTE_CAPACITY
		"glyphs": return MOTE_CAPACITY + ARC_CAPACITY
	return -1


func _pool_capacity(pool: String) -> int:
	match pool.to_lower():
		"motes": return MOTE_CAPACITY
		"arcs": return ARC_CAPACITY
		"glyphs": return GLYPH_CAPACITY
	return 0


func debug_stats() -> Dictionary:
	var resource_ids: Array[int] = []
	var transform_signature := Vector3.ZERO
	if _configured:
		for batch: MultiMeshInstance3D in [_motes, _arcs, _glyphs]:
			resource_ids.append(batch.get_instance_id())
			resource_ids.append(batch.multimesh.get_instance_id())
			resource_ids.append(batch.material_override.get_instance_id())
			for index in batch.multimesh.visible_instance_count:
				var pose := _poses[_pool_offset(batch.name) + index]
				transform_signature += pose.origin * float(index + 1) + pose.basis.x * 0.13 + pose.basis.y * 0.17
		for mesh: Mesh in _shared_meshes.values(): resource_ids.append(mesh.get_instance_id())
	return {"outfit_id": outfit_id, "preset": _preset, "style": _preset,
		"configured": _configured, "active": not _preset.is_empty(),
		"motion_enabled": _motion_enabled, "phase": _phase, "advance_count": _advance_count,
		"helper": _helper, "units": _units,
		"visible_instances": _mote_count + _arc_count + _glyph_count,
		"draw_batches": int(_mote_count > 0) + int(_arc_count > 0) + int(_glyph_count > 0),
		"pool_instances": MOTE_CAPACITY + ARC_CAPACITY + GLYPH_CAPACITY,
		"pool_nodes": 3 if _configured else 0, "surfaces": 3 if _configured else 0,
		"motes": _mote_count, "arcs": _arc_count, "glyphs": _glyph_count,
		"resource_ids": resource_ids, "transform_signature": transform_signature,
		"envelope": ENVELOPE}


func _batch(label: String, capacity: int, mesh: Mesh) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.material_override = _shared_material
	var pool := MultiMesh.new()
	pool.transform_format = MultiMesh.TRANSFORM_3D
	pool.use_colors = true
	pool.mesh = mesh
	pool.instance_count = capacity
	pool.visible_instance_count = 0
	pool.custom_aabb = ENVELOPE
	node.multimesh = pool
	add_child(node)
	return node


func _apply_preset() -> void:
	_mote_count = 0
	_arc_count = 0
	_glyph_count = 0
	match _preset:
		"phoenix":
			_motes.multimesh.mesh = _shared_meshes.ember
			_mote_count = 12
			_arc_count = 8
		"storm":
			_motes.multimesh.mesh = _shared_meshes.spark
			_mote_count = 8
			_arc_count = 16
		"void":
			_motes.multimesh.mesh = _shared_meshes.crystal
			_mote_count = 6
			_arc_count = 16
			_glyph_count = 4
		"verdant":
			_motes.multimesh.mesh = _shared_meshes.leaf
			_mote_count = 12
		"astral":
			_motes.multimesh.mesh = _shared_meshes.star
			_mote_count = 8
			_arc_count = 16
			_glyph_count = 4
	_motes.multimesh.visible_instance_count = _mote_count
	_arcs.multimesh.visible_instance_count = _arc_count
	_glyphs.multimesh.visible_instance_count = _glyph_count
	visible = not _preset.is_empty()
	_update_geometry()


func _update_geometry() -> void:
	match _preset:
		"phoenix": _phoenix()
		"storm": _storm()
		"void": _void()
		"verdant": _verdant()
		"astral": _astral()


func _pose(batch: MultiMeshInstance3D, index: int, position: Vector3, rotation: Vector3, size: Vector3, color: Color) -> void:
	var display_size := size * (1.35 if _helper else 1.0)
	var pose := Transform3D(Basis.from_euler(rotation).scaled(display_size), position)
	color.a = 1.0
	_poses[(0 if batch == _motes else MOTE_CAPACITY + ARC_CAPACITY) + index] = pose
	_colors[(0 if batch == _motes else MOTE_CAPACITY + ARC_CAPACITY) + index] = color
	batch.multimesh.set_instance_transform(index, pose)
	batch.multimesh.set_instance_color(index, color)


func _segment(index: int, start: Vector3, finish: Vector3, thickness: float, color: Color) -> void:
	var delta := finish - start
	var length := delta.length()
	var x := delta / maxf(length, 0.00001)
	var reference := Vector3.UP if absf(x.y) < 0.95 else Vector3.FORWARD
	var z := x.cross(reference).normalized()
	var y := z.cross(x).normalized()
	var width := thickness * (2.0 if _helper else 1.0)
	var pose := Transform3D(Basis(x * length, y * width, z * width), (start + finish) * 0.5)
	color.a = 1.0
	_poses[MOTE_CAPACITY + index] = pose
	_colors[MOTE_CAPACITY + index] = color
	_arcs.multimesh.set_instance_transform(index, pose)
	_arcs.multimesh.set_instance_color(index, color)


func _phoenix() -> void:
	for index in _mote_count:
		var progress := fposmod(_phase * 0.24 + float(index) / 12.0, 1.0)
		var angle := float(index) * 2.39996 + _phase * 0.90 + progress * 2.4
		var radius := 0.42 + sin(progress * PI) * 0.23
		var point := Vector3(cos(angle) * radius, 0.38 + progress * 1.72, sin(angle) * radius * 0.80)
		var glow := 0.78 + sin(_phase * 2.0 + float(index)) * 0.16
		var color := Color("ff8739").lerp(Color("ffe6a0"), progress * 0.65) * glow
		color.a = 1.0
		_pose(_motes, index, point, Vector3(0.15, -angle, sin(angle) * 0.34), Vector3(0.11, 0.19, 0.09) * (1.0 - progress * 0.35), color)
	for index in _arc_count:
		var progress := float(index % 4) / 4.0
		var side := -1.0 if index < 4 else 1.0
		var angle := _phase * 0.85 + progress * 1.7 + (PI if side < 0.0 else 0.0)
		var start := Vector3(cos(angle) * 0.58, 0.72 + progress * 1.05, sin(angle) * 0.46)
		var finish := Vector3(cos(angle + 0.19) * 0.59, start.y + 0.15, sin(angle + 0.19) * 0.47)
		_segment(index, start, finish, 0.018, Color("ef7135").lerp(Color("ffcf71"), progress))


func _storm_point(side: float, step: int) -> Vector3:
	var fraction := float(step) / 8.0
	var zig := 1.0 if step % 2 == 0 else -1.0
	return Vector3(side * (0.27 + fraction * 0.58), 1.72 - fraction * 0.76 + zig * 0.055 + sin(_phase * 1.6 + fraction * TAU) * 0.035, -0.16 + sin(_phase * 1.4 + fraction * PI) * 0.09)


func _storm() -> void:
	for index in _arc_count:
		var side := -1.0 if index < 8 else 1.0
		var step := index % 8
		var energy := 0.70 + 0.27 * (sin(_phase * 2.1 - float(step) * 0.63) * 0.5 + 0.5)
		_segment(index, _storm_point(side, step), _storm_point(side, step + 1), 0.022 + energy * 0.010, Color("75d7ff") * energy)
	for index in _mote_count:
		var side := -1.0 if index < 4 else 1.0
		var step := index % 4 * 2
		var point := _storm_point(side, step)
		_pose(_motes, index, point, Vector3(0, 0, _phase * 0.65 + index), Vector3.ONE * (0.065 + 0.012 * sin(_phase * 1.8 + index)), Color("e6f8ff"))


func _void_point(angle: float) -> Vector3:
	return Vector3(cos(angle) * 0.74, 1.19 + sin(angle) * 0.15, sin(angle) * 0.49).rotated(Vector3.UP, _phase * 0.24)


func _void() -> void:
	for index in _mote_count:
		var angle := _phase * 0.47 + float(index) * TAU / 6.0
		var point := Vector3(cos(angle) * 0.67, 1.27 + sin(angle * 1.6 + index) * 0.34, sin(angle) * 0.58)
		_pose(_motes, index, point, Vector3(sin(angle) * 0.35, -angle, _phase * 0.32 + index), Vector3(0.15, 0.24, 0.15), Color("bd8cff").lerp(Color("7d64bc"), float(index % 3) / 3.0))
	for index in _arc_count:
		var angle := float(index) * TAU / 16.0 + _phase * 0.31
		_segment(index, _void_point(angle), _void_point(angle + TAU / 16.0 * 0.76), 0.020, Color("9a70d4"))
	for index in _glyph_count:
		var angle := float(index) * TAU / 4.0 + _phase * 0.31
		_pose(_glyphs, index, _void_point(angle), Vector3(0.25, -angle, _phase * 0.35), Vector3.ONE * 0.15, Color("d8b7ff"))


func _verdant() -> void:
	for index in _mote_count:
		var progress := fposmod(_phase * 0.085 + float(index) / 12.0, 1.0)
		var angle := float(index) * 2.39996 - _phase * 0.34
		var radius := 0.48 + sin(_phase * 0.46 + index) * 0.19
		var point := Vector3(cos(angle) * radius, 0.48 + progress * 1.46 + sin(_phase * 0.7 + index) * 0.06, sin(angle) * radius)
		var color := Color("74cb78").lerp(Color("d6e995"), float(index % 4) / 4.0)
		_pose(_motes, index, point, Vector3(sin(_phase * 0.52 + index) * 0.7, angle + _phase * 0.4, _phase * 0.48 + index * 0.63), Vector3.ONE * (0.18 + 0.025 * sin(_phase + index)), color)


func _astral_point(angle: float, ring: int) -> Vector3:
	if ring == 0:
		return Vector3(cos(angle) * 0.79, 1.30 + sin(angle) * 0.53, sin(angle) * 0.24).rotated(Vector3.UP, 0.35)
	return Vector3(cos(angle) * 0.58, 1.30 + sin(angle) * 0.32, sin(angle) * 0.73).rotated(Vector3.UP, -0.25)


func _astral() -> void:
	for index in _mote_count:
		var angle := _phase * 0.38 + float(index) * TAU / 8.0
		var point := Vector3(cos(angle) * 0.73, 1.30 + sin(angle * 1.7 + index * 0.4) * 0.45, sin(angle) * 0.65)
		_pose(_motes, index, point, Vector3(0.15 * sin(angle), 0.35 * sin(_phase * 0.4 + index), _phase * 0.30 + index), Vector3.ONE * (0.12 + float(index % 3) * 0.016), Color("f9d981"))
	for index in _arc_count:
		var ring := floori(float(index) / 8.0)
		var angle := float(index % 8) * PI / 8.0 + _phase * (0.31 if ring == 0 else -0.24)
		_segment(index, _astral_point(angle, ring), _astral_point(angle + PI / 8.0 * 0.92, ring), 0.021, Color("79adf1"))
	for index in _glyph_count:
		var angle := -_phase * 0.28 + float(index) * TAU / 4.0
		var point := Vector3(cos(angle) * 0.54, 1.27 + sin(angle) * 0.50, sin(angle) * 0.36)
		_pose(_glyphs, index, point, Vector3(0, 0, -_phase * 0.22), Vector3.ONE * 0.10, Color("e8efff"))


static func _ensure_resources() -> void:
	if not _shared_meshes.is_empty(): return
	_shared_material = StandardMaterial3D.new()
	_shared_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shared_material.vertex_color_use_as_albedo = true
	_shared_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shared_material.roughness = 1.0
	var segment := BoxMesh.new()
	segment.size = Vector3.ONE
	_shared_meshes.segment = segment
	_shared_meshes.ember = _bipyramid(5, 0.24, 0.53, -0.40, 0.12)
	_shared_meshes.crystal = _bipyramid(4, 0.34, 0.57, -0.57, 0.0)
	_shared_meshes.spark = _star(4, 0.5, 0.14, 0.065)
	_shared_meshes.star = _star(5, 0.5, 0.22, 0.055)
	_shared_meshes.glyph = _star(4, 0.5, 0.28, 0.065)
	var leaf := SurfaceTool.new()
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.0, 0.55, 0.0)
	var bottom := Vector3(0.0, -0.48, 0.0)
	var left := Vector3(-0.26, -0.05, 0.0)
	var right := Vector3(0.26, -0.05, 0.0)
	var ridge := Vector3(0, -0.03, -0.12)
	_triangle(leaf, tip, left, ridge)
	_triangle(leaf, left, bottom, ridge)
	_triangle(leaf, bottom, right, ridge)
	_triangle(leaf, right, tip, ridge)
	leaf.generate_normals()
	_shared_meshes.leaf = leaf.commit()


static func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	surface.set_color(Color.WHITE)
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)


static func _bipyramid(sides: int, radius: float, top: float, bottom: float, lean: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in sides:
		var angle := TAU * float(index) / float(sides)
		var next_angle := TAU * float(index + 1) / float(sides)
		var a := Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		var b := Vector3(cos(next_angle) * radius, 0, sin(next_angle) * radius)
		_triangle(surface, Vector3(lean, top, 0), b, a)
		_triangle(surface, Vector3(0, bottom, 0), a, b)
	surface.generate_normals()
	return surface.commit()


static func _star(points: int, outer: float, inner: float, depth: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in points * 2:
		var angle := PI * 0.5 + TAU * float(index) / float(points * 2)
		var next_angle := PI * 0.5 + TAU * float(index + 1) / float(points * 2)
		var radius := outer if index % 2 == 0 else inner
		var next_radius := outer if (index + 1) % 2 == 0 else inner
		var a := Vector3(cos(angle) * radius, sin(angle) * radius, 0)
		var b := Vector3(cos(next_angle) * next_radius, sin(next_angle) * next_radius, 0)
		_triangle(surface, Vector3(0, 0, -depth), a, b)
		_triangle(surface, Vector3(0, 0, depth), b, a)
	surface.generate_normals()
	return surface.commit()
