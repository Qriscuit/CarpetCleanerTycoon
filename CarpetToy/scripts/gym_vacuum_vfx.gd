extends Node3D
## A toy industrial suction chute. The debris controller owns its clock.
## All positions use the parent controller's local coordinates. No automatic tick.
## Fixed meshes + three MultiMesh batches; no per-frame geometry/resource creation.
const Models = preload("res://scripts/gym_debris_models.gd")
const TUBE_SEGMENTS := 18
const RIB_COUNT := 23
const WIND_STREAMS := 3
const WIND_SEGMENTS := 12
const OUTLET := Vector3(1.2, 0.13, 0.6)
const DRAW_BOUNDS := AABB(Vector3(-2.5, -0.2, -2.5), Vector3(9, 1.6, 5.5))

var _active := true
var _running := false
var _built := false
var _clock := 0.0
var _strength := 0.0
var _target := Vector3(0, 0.072, 0)
var _intake := Vector3.ZERO
var _mouth_basis := Basis.IDENTITY
var _mouth: MeshInstance3D
var _outlet: MeshInstance3D
var _cone: MeshInstance3D
var _cone_material: ShaderMaterial
var _tube_batch: MultiMesh
var _rib_batch: MultiMesh
var _wind_batch: MultiMesh
var _path_dirty := true


func _ready() -> void:
	_ensure_geometry()
	set_process(false)
	set_physics_process(false)
	visible = _running


func set_active(value: bool) -> void:
	# Parent owns pause/exercise visibility; retain the last geometry on pause.
	_active = value


func set_running(value: bool) -> void:
	_ensure_geometry()
	_running = value
	visible = value
	if not value:
		_strength = 0.0
		_cone.visible = false
		_wind_batch.visible_instance_count = 0
	else:
		_update_path()


func set_target(worldlocal: Vector3) -> void:
	if not worldlocal.is_finite(): return
	var target := Vector3(clampf(worldlocal.x, -1.65, 1.65), maxf(0.04, worldlocal.y), clampf(worldlocal.z, -1.85, 1.85))
	if target.distance_squared_to(_target) < 0.000001: return
	_target = target
	_path_dirty = true
	_ensure_geometry()
	_update_path()


func get_intake_position() -> Vector3:
	_ensure_geometry()
	_update_path()
	return _intake


func get_outlet_position() -> Vector3:
	return OUTLET


func tick(delta: float) -> void:
	if not _active or not _running: return
	_ensure_geometry()
	var dt := clampf(delta, 0.0, 0.1)
	_clock = fmod(_clock + dt, 1024.0)
	_strength = move_toward(_strength, 1.0, dt * 7.5)
	_update_path()
	_update_wind()
	_cone.visible = _strength > 0.01
	_cone_material.set_shader_parameter("power", _strength)
	_cone_material.set_shader_parameter("flow_time", _clock)


func _ensure_geometry() -> void:
	if _built: return
	_built = true
	var toy_material := Models.material("vacuum").duplicate() as StandardMaterial3D
	toy_material.roughness = 0.60
	var tube_mesh := CylinderMesh.new()
	tube_mesh.top_radius = 0.103
	tube_mesh.bottom_radius = 0.103
	tube_mesh.height = 1.0
	tube_mesh.radial_segments = 10
	tube_mesh.rings = 1
	var tube_material := StandardMaterial3D.new()
	tube_material.albedo_color = Color("226c72")
	tube_material.roughness = 0.72
	tube_mesh.material = tube_material
	_tube_batch = _batch("TealConduit18", tube_mesh, TUBE_SEGMENTS)
	_rib_batch = _batch("CreamAccordionRibs23", _ring_mesh(0.112, 0.016, 12, 4, Color("e8f1d7")), RIB_COUNT)
	_mouth = _instance("FlaredSuctionMouth", _mouth_mesh(), toy_material)
	_outlet = _instance("SackSideOutlet", _outlet_mesh(), toy_material)
	_outlet.position = OUTLET + Vector3(0.075, 0.028, -0.06)
	var cone_shader := Shader.new()
	cone_shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform float power = 0.0;
uniform float flow_time = 0.0;
void fragment() {
    float length_fade = sin(UV.y * 3.14159);
    float wave = 0.72 + 0.28 * sin(UV.y * 24.0 - flow_time * 11.0);
    ALBEDO = mix(vec3(0.53, 0.94, 0.89), vec3(0.86, 1.0, 0.98), UV.y);
    ALPHA = power * length_fade * wave * 0.10;
}
"""
	_cone_material = ShaderMaterial.new()
	_cone_material.shader = cone_shader
	_cone = _instance("SuctionCone", _cone_mesh(), _cone_material)
	_cone.visible = false
	var wind_mesh := CylinderMesh.new()
	wind_mesh.top_radius = 1.0
	wind_mesh.bottom_radius = 1.0
	wind_mesh.height = 1.0
	wind_mesh.radial_segments = 4
	wind_mesh.rings = 1
	var wind_material := StandardMaterial3D.new()
	wind_material.albedo_color = Color("d0fff0")
	wind_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wind_material.vertex_color_use_as_albedo = true
	wind_mesh.material = wind_material
	_wind_batch = _batch("SpiralWind36", wind_mesh, WIND_STREAMS * WIND_SEGMENTS, true)
	_wind_batch.visible_instance_count = 0
	for i in WIND_STREAMS * WIND_SEGMENTS:
		_wind_batch.set_instance_color(i, Color("d0fff0") if i / WIND_SEGMENTS != 1 else Color("82e2db"))
	_update_path()
	visible = _running


func _batch(node_name: String, source_mesh: Mesh, count: int, colors: bool = false) -> MultiMesh:
	var result := MultiMesh.new()
	result.transform_format = MultiMesh.TRANSFORM_3D
	result.use_colors = colors
	result.mesh = source_mesh
	result.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = result
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = DRAW_BOUNDS
	add_child(node)
	return result


func _instance(node_name: String, source_mesh: Mesh, source_material: Material) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.name = node_name
	result.mesh = source_mesh
	result.material_override = source_material
	result.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(result)
	return result


func _update_path() -> void:
	if not _built or not _path_dirty: return
	_path_dirty = false
	# Lift and tilt the bell so its real dark throat reads from the phone camera.
	_intake = _target + Vector3(0.24, 0.23, -0.02)
	var outward := Vector3(-0.80, 0.48, 0.35).normalized()
	_mouth_basis = Basis.looking_at(outward, Vector3.UP)
	_mouth.transform = Transform3D(_mouth_basis, _intake)
	for i in TUBE_SEGMENTS:
		var a := _hose_point(float(i) / float(TUBE_SEGMENTS))
		var b := _hose_point(float(i + 1) / float(TUBE_SEGMENTS))
		_tube_batch.set_instance_transform(i, _line_transform(a, b, 1.0))
	for i in RIB_COUNT:
		var t := float(i) / float(RIB_COUNT - 1)
		var at := _hose_point(t)
		var tangent := _hose_point(minf(t + 0.01, 1.0)) - _hose_point(maxf(0.0, t - 0.01))
		_rib_batch.set_instance_transform(i, Transform3D(_basis_y(tangent), at))
	var cone_end := _target + Vector3(-0.22, 0.025, 0.015)
	var axis := cone_end - _intake
	var cone_basis := _basis_z(axis)
	cone_basis.z *= axis.length()
	_cone.transform = Transform3D(cone_basis, _intake)
	if _running: _update_wind()


func _hose_point(t: float) -> Vector3:
	var a := _intake + _mouth_basis.z * 0.23
	var b := a + Vector3(0.52, 0.12, -0.03)
	var c := Vector3(2.5, _target.y + 0.13, _target.z + 0.10)
	var d := Vector3(5.5, _target.y + 0.13, _target.z + 0.18)
	var u := 1.0 - t
	return a * (u * u * u) + b * (3.0 * u * u * t) + c * (3.0 * u * t * t) + d * (t * t * t)


func _update_wind() -> void:
	_wind_batch.visible_instance_count = WIND_STREAMS * WIND_SEGMENTS if _strength > 0.01 else 0
	var start := _target + Vector3(-0.22, 0.025, 0.015)
	var direction := (_intake - start).normalized()
	var basis := _basis_z(direction)
	for stream in WIND_STREAMS:
		var phase := TAU * float(stream) / float(WIND_STREAMS) + _clock * 7.0
		for section in WIND_SEGMENTS:
			var t0 := float(section) / float(WIND_SEGMENTS)
			var t1 := (float(section) + 0.74) / float(WIND_SEGMENTS)
			var a := _spiral_point(start, basis, t0, phase)
			var b := _spiral_point(start, basis, t1, phase)
			var width := (0.0065 - t0 * 0.003) * _strength
			_wind_batch.set_instance_transform(stream * WIND_SEGMENTS + section, _line_transform(a, b, width))


func _spiral_point(start: Vector3, basis: Basis, t: float, phase: float) -> Vector3:
	var radius := lerpf(0.23, 0.032, t)
	var angle := phase + t * TAU * 1.15
	# Flatten the wide end above the carpet; the tight end enters the throat.
	var radial := (basis.x * cos(angle) + basis.y * sin(angle)) * radius
	radial.y *= lerpf(0.35, 1.0, t)
	var result := start.lerp(_intake + _mouth_basis.z * 0.025, t) + radial
	result.y = maxf(_target.y + 0.018, result.y)
	return result


func _line_transform(a: Vector3, b: Vector3, radius: float) -> Transform3D:
	var basis := _basis_y(b - a)
	basis.x *= radius
	basis.y *= maxf(a.distance_to(b), 0.001)
	basis.z *= radius
	return Transform3D(basis, (a + b) * 0.5)


func _basis_y(axis: Vector3) -> Basis:
	var y := axis.normalized()
	if y.length_squared() < 0.1: y = Vector3.UP
	var x := y.cross(Vector3.UP).normalized()
	if x.length_squared() < 0.1: x = Vector3.RIGHT
	return Basis(x, y, x.cross(y).normalized())


func _basis_z(axis: Vector3) -> Basis:
	var z := axis.normalized()
	var x := Vector3.UP.cross(z).normalized()
	if x.length_squared() < 0.1: x = Vector3.RIGHT
	return Basis(x, z.cross(x).normalized(), z)


func _ring_mesh(major: float, minor: float, around: int, tube_sides: int, color: Color) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for segment in around:
		var a := TAU * float(segment) / float(around)
		var b := TAU * float(segment + 1) / float(around)
		for side in tube_sides:
			var u := TAU * float(side) / float(tube_sides)
			var v := TAU * float(side + 1) / float(tube_sides)
			var p := Vector3(cos(a) * (major + cos(u) * minor), sin(u) * minor, sin(a) * (major + cos(u) * minor))
			var q := Vector3(cos(b) * (major + cos(u) * minor), sin(u) * minor, sin(b) * (major + cos(u) * minor))
			var r := Vector3(cos(b) * (major + cos(v) * minor), sin(v) * minor, sin(b) * (major + cos(v) * minor))
			var s := Vector3(cos(a) * (major + cos(v) * minor), sin(v) * minor, sin(a) * (major + cos(v) * minor))
			var center := Vector3(cos((a + b) * 0.5) * major, 0, sin((a + b) * 0.5) * major)
			Models._quad(surface, p, q, r, s, color, (p + q + r + s) * 0.25 - center)
	return Models._commit(surface, "vacuum_rib")


func _mouth_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := [Vector2(0.0, 0.192), Vector2(0.03, 0.202), Vector2(0.065, 0.162), Vector2(0.23, 0.107)]
	for ring in profile.size() - 1:
		for side in 16:
			var a := TAU * float(side) / 16.0
			var b := TAU * float(side + 1) / 16.0
			var p := Vector3(cos(a) * profile[ring].y, sin(a) * profile[ring].y, profile[ring].x)
			var q := Vector3(cos(b) * profile[ring].y, sin(b) * profile[ring].y, profile[ring].x)
			var r := Vector3(cos(b) * profile[ring + 1].y, sin(b) * profile[ring + 1].y, profile[ring + 1].x)
			var s := Vector3(cos(a) * profile[ring + 1].y, sin(a) * profile[ring + 1].y, profile[ring + 1].x)
			Models._quad(surface, p, q, r, s, Color("ecf1d7") if ring == 0 else Color("32959a"), Vector3(cos(a + 0.1), sin(a + 0.1), 0))
	for side in 16:
		var a := TAU * float(side) / 16.0
		var b := TAU * float(side + 1) / 16.0
		var p := Vector3(cos(a) * 0.192, sin(a) * 0.192, 0)
		var q := Vector3(cos(b) * 0.192, sin(b) * 0.192, 0)
		var r := Vector3(cos(b) * 0.165, sin(b) * 0.165, 0.004)
		var s := Vector3(cos(a) * 0.165, sin(a) * 0.165, 0.004)
		Models._quad(surface, p, q, r, s, Color("f7f8e3"), Vector3.FORWARD)
		var throat_a := Vector3(cos(a) * 0.072, sin(a) * 0.072, 0.19)
		var throat_b := Vector3(cos(b) * 0.072, sin(b) * 0.072, 0.19)
		Models._quad(surface, s, r, throat_b, throat_a, Color("173f49"), Vector3(-cos(a), -sin(a), -0.3))
		Models._triangle(surface, throat_a, throat_b, Vector3(0, 0, 0.195), Color("101e2c"), Vector3.FORWARD)
	for sign_value in [-1.0, 1.0]:
		Models._box(surface, Vector3(sign_value * 0.19, 0, 0.045), Vector3(0.052, 0.077, 0.075), Color("1e666e"))
		Models._box(surface, Vector3(sign_value * 0.194, 0, -0.002), Vector3(0.026, 0.034, 0.018), Color("ffbf61"))
	return Models._commit(surface, "vacuum_bell")


func _outlet_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	Models._box(surface, Vector3.ZERO, Vector3(0.18, 0.09, 0.14), Color("2e8f92"))
	Models._box(surface, Vector3(0, 0, 0.073), Vector3(0.14, 0.063, 0.01), Color("152f3a"))
	for sign_value in [-1.0, 1.0]:
		Models._box(surface, Vector3(sign_value * 0.08, 0, 0.08), Vector3(0.025, 0.09, 0.035), Color("edf1d7"))
		Models._box(surface, Vector3(0, sign_value * 0.04, 0.08), Vector3(0.17, 0.018, 0.035), Color("edf1d7"))
	return Models._commit(surface, "vacuum_outlet")


func _cone_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 24:
		var a := TAU * float(side) / 24.0
		var b := TAU * float(side + 1) / 24.0
		var positions := [Vector3(cos(a) * 0.065, sin(a) * 0.065, 0), Vector3(cos(b) * 0.065, sin(b) * 0.065, 0), Vector3(cos(b) * 0.27, sin(b) * 0.27, 1), Vector3(cos(a) * 0.27, sin(a) * 0.27, 1)]
		for index in [0, 2, 1, 0, 3, 2]:
			surface.set_uv(Vector2(float(side) / 24.0, 0.0 if index < 2 else 1.0))
			surface.set_normal(Vector3(cos(a), sin(a), 0))
			surface.add_vertex(positions[index])
	surface.index()
	return surface.commit()
