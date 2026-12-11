extends RefCounted
## Native, opaque, mobile-sized cleaning props. All meshes/materials are shared.
## Ground is Y=0; tools work at their origin and point toward -Z.
## Debris: mud/pile radius ~0.16m, crystal 0.32m tall, hair radius ~0.18m.
## Tools span 0.30-0.44m. Bin is 0.36m wide / 0.40m tall. Helper is 0.31m tall.
## One surface per debris/tool; strand tufts are merged tubes, never alpha cards.

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}
const HelperPresentation = preload("res://scripts/gym_helper_visual.gd")
const MudField = preload("res://scripts/gym_mud_field.gd")

const BROWN := Color("845337")
const EARTH_LIGHT := Color("ba8050")
const EARTH_DARK := Color("543623")
const VIOLET := Color("9159d9")
const CYAN := Color("8ae6ea")
const HAIR_DARK := Color("282439")
const HAIR_LIGHT := Color("806154")
const TEAL := Color("268e91")
const MINT := Color("9de3c7")
const INK := Color("283846")
const METAL := Color("ccdce0")
const ORANGE := Color("f28c28")
const CREAM := Color("fff1ce")


static func material(kind: String) -> StandardMaterial3D:
	# Fixed groups prevent material growth when many debris objects are spawned.
	var group := "crystal" if kind in ["crystal", "crystal_cracked", "shard"] else "matte"
	if _materials.has(group): return _materials[group]
	var result := StandardMaterial3D.new()
	result.resource_name = "GymCrystalOpaque" if group == "crystal" else "GymToyOpaque"
	result.vertex_color_use_as_albedo = true
	result.albedo_color = Color.WHITE
	result.roughness = 0.36 if group == "crystal" else 0.83
	result.metallic = 0.12 if group == "crystal" else 0.0
	result.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	_materials[group] = result
	return result


static func mesh(kind: String) -> Mesh:
	var allowed := ["mud", "mud_crescent", "mud_ridge", "mud_star", "mud_ring", "crystal", "crystal_cracked", "shard", "hair", "hair_loose", "dirt", "pile"]
	var key := kind if kind in allowed else "dirt"
	if _meshes.has(key): return _meshes[key]
	if key.begins_with("mud"):
		# Legacy variant names remain aliases for callers, but every mud mesh
		# now uses a filled organic noise mask; no authored rings or stars.
		var mud_seed: int = {"mud": 47, "mud_crescent": 113, "mud_ridge": 431, "mud_star": 719, "mud_ring": 1093}[key]
		var generated := MudField.generate(mud_seed, 0.64, 1, Rect2(-0.19, -0.17, 0.38, 0.34))
		var result: Mesh = generated.patches[0].mesh
		_meshes[key] = result
		return result
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	match key:
		"dirt":
			_mound(surface, Vector3.ZERO, Vector3(0.061, 0.045, 0.05), BROWN, 7, 0.3)
		"pile":
			_mound(surface, Vector3.ZERO, Vector3(0.17, 0.125, 0.15), BROWN, 10, 0.7)
			_mound(surface, Vector3(-0.08, 0.02, 0.06), Vector3(0.071, 0.048, 0.06), EARTH_LIGHT, 7, 0.8)
			_mound(surface, Vector3(0.07, 0.07, -0.01), Vector3(0.06, 0.07, 0.055), EARTH_LIGHT, 7, 1.5)
		"crystal", "crystal_cracked":
			_crystal_cluster(surface, key == "crystal_cracked")
		"shard":
			_prism(surface, Vector3(0, 0.0, 0), Vector3(0.035, 0.105, 0.02), 0.035, 0.048, 5, CYAN, 0.7)
		"hair", "hair_loose":
			_hair(surface, key == "hair_loose")
	var result := _commit(surface, key)
	_meshes[key] = result
	return result


static func create_tool(kind: String) -> Node3D:
	var key := kind if kind in ["brush", "hammer", "roller", "vacuum", "grab"] else "brush"
	var root := Node3D.new()
	root.name = key.capitalize()
	root.add_child(_instance(_tool_resource(key), "Model"))
	return root


static func _tool_resource(key: String) -> Mesh:
	var resource_key := "tool_" + key
	if not _meshes.has(resource_key):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		match key:
			"brush": _brush(surface)
			"hammer": _hammer(surface)
			"roller": _roller(surface)
			"vacuum": _vacuum(surface, 1.0)
			"grab": _glove(surface)
		_meshes[resource_key] = _commit(surface, resource_key)
	return _meshes[resource_key]


static func create_bin() -> Node3D:
	var root := Node3D.new()
	root.name = "GarbageBin"
	if not _meshes.has("bin"):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Hollow tapered body, with real interior rather than a solid top cap.
		var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[(i + 1) % 4]
			var outward := Vector3(a.x + b.x, 0, a.y + b.y).normalized()
			_quad(surface, Vector3(a.x * 0.125, 0.02, a.y * 0.125), Vector3(b.x * 0.125, 0.02, b.y * 0.125), Vector3(b.x * 0.17, 0.37, b.y * 0.17), Vector3(a.x * 0.17, 0.37, a.y * 0.17), TEAL, outward)
			_quad(surface, Vector3(a.x * 0.11, 0.075, a.y * 0.11), Vector3(b.x * 0.11, 0.075, b.y * 0.11), Vector3(b.x * 0.145, 0.375, b.y * 0.145), Vector3(a.x * 0.145, 0.375, a.y * 0.145), INK, -outward)
		_box(surface, Vector3(0, 0.065, 0), Vector3(0.235, 0.02, 0.235), INK)
		for sign_value in [-1.0, 1.0]:
			_box(surface, Vector3(sign_value * 0.16, 0.385, 0), Vector3(0.038, 0.03, 0.355), MINT)
			_box(surface, Vector3(0, 0.385, sign_value * 0.16), Vector3(0.355, 0.03, 0.038), MINT)
			_box(surface, Vector3(sign_value * 0.18, 0.30, 0), Vector3(0.03, 0.035, 0.105), INK)
		# A little white bin pictogram embossed on the front.
		_box(surface, Vector3(0, 0.23, -0.160), Vector3(0.084, 0.091, 0.009), CREAM)
		_box(surface, Vector3(0, 0.286, -0.164), Vector3(0.102, 0.014, 0.012), CREAM)
		for x in [-0.023, 0.0, 0.023]:
			_box(surface, Vector3(x, 0.23, -0.167), Vector3(0.008, 0.06, 0.006), TEAL)
		_meshes["bin"] = _commit(surface, "bin")
	root.add_child(_instance(_meshes["bin"], "OpenBin"))
	return root


static func create_helper() -> Node3D:
	var root := HelperPresentation.new()
	root.name = "CleaningHelper"
	# Orange toy body stays clear of job-specific gear. Five tools are built
	# once and swapped by visibility; independent arms pose around the sack.
	if not _meshes.has("helper_body"):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_ellipsoid(surface, Vector3(0, 0.175, 0), Vector3(0.048, 0.065, 0.033), ORANGE, 10, 6)
		_ellipsoid(surface, Vector3(0, 0.268, -0.002), Vector3(0.04, 0.043, 0.039), ORANGE, 10, 6)
		_tube(surface, PackedVector3Array([Vector3(0, 0.22, 0), Vector3(0, 0.239, 0)]), 0.018, ORANGE, 6)
		_meshes["helper_body"] = _commit(surface, "helper_body")
		var foot_surface := SurfaceTool.new()
		foot_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tube(foot_surface, PackedVector3Array([Vector3(0, 0, 0), Vector3(0, -0.072, 0)]), 0.019, ORANGE, 7)
		_ellipsoid(foot_surface, Vector3(0, -0.089, -0.008), Vector3(0.023, 0.021, 0.033), ORANGE, 8, 4)
		_meshes["helper_foot"] = _commit(foot_surface, "helper_foot")
		for sign_value in [-1.0, 1.0]:
			var arm_surface := SurfaceTool.new()
			arm_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			_tube(arm_surface, PackedVector3Array([Vector3.ZERO, Vector3(sign_value * 0.022, -0.036, -0.014), Vector3(sign_value * 0.007, -0.065, -0.07)]), 0.016, ORANGE, 6)
			_ellipsoid(arm_surface, Vector3(sign_value * 0.007, -0.065, -0.07), Vector3(0.018, 0.017, 0.02), ORANGE, 6, 4)
			_meshes["helper_arm_left" if sign_value < 0 else "helper_arm_right"] = _commit(arm_surface, "helper_arm")
	root.add_child(_instance(_meshes["helper_body"], "Body"))
	var left := _instance(_meshes["helper_foot"], "LeftFoot")
	left.position = Vector3(-0.025, 0.11, 0)
	root.add_child(left)
	var right := _instance(_meshes["helper_foot"], "RightFoot")
	right.position = Vector3(0.025, 0.11, 0)
	root.add_child(right)
	var left_arm := _instance(_meshes["helper_arm_left"], "LeftArm")
	left_arm.position = Vector3(-0.038, 0.208, 0)
	root.add_child(left_arm)
	var right_arm := _instance(_meshes["helper_arm_right"], "RightArm")
	right_arm.position = Vector3(0.038, 0.208, 0)
	root.add_child(right_arm)
	for kind: String in ["brush", "hammer", "roller", "vacuum", "grab"]:
		var tool := _instance(_helper_tool_resource(kind), kind.capitalize())
		tool.position = HelperPresentation.TOOL_PIVOTS[kind]
		tool.visible = false
		root.add_child(tool)
	root.set_work_tool("")
	root.setup_wardrobe()
	return root


static func _helper_tool_resource(kind: String) -> Mesh:
	var key := "helper_tool_" + kind
	if _meshes.has(key): return _meshes[key]
	var pivot: Vector3 = HelperPresentation.TOOL_PIVOTS[kind]
	if kind == "grab":
		var glove_surface := SurfaceTool.new()
		glove_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for sign_value in [-1.0, 1.0]:
			var palm := Vector3(sign_value * 0.05, 0, 0)
			_ellipsoid(glove_surface, palm, Vector3(0.023, 0.015, 0.026), CREAM, 8, 4)
			for finger in 3:
				_ellipsoid(glove_surface, palm + Vector3(float(finger - 1) * 0.012, -0.003, -0.022), Vector3(0.0065, 0.01, 0.021), CREAM, 6, 4)
		_meshes[key] = _commit(glove_surface, key)
		return _meshes[key]
	var source := _tool_resource(kind)
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var size := Vector3(0.5, 0.5, 0.5)
	if kind == "hammer": size.y = 0.8
	if kind == "roller": size.y = 0.62
	var offset := Vector3(0, 0, -0.17)
	for i in vertices.size(): vertices[i] = vertices[i] * size + offset - pivot
	for i in normals.size(): normals[i] = (normals[i] / size).normalized()
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, material(kind))
	if kind == "vacuum":
		# The backpack and flexible feed belong to the selected vacuum model.
		var vacuum_surface := SurfaceTool.new()
		vacuum_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		vacuum_surface.append_from(result, 0, Transform3D.IDENTITY)
		vacuum_surface.deindex()
		_ellipsoid(vacuum_surface, Vector3(0, 0.18, 0.045) - pivot, Vector3(0.043, 0.057, 0.025), TEAL, 8, 5)
		_box(vacuum_surface, Vector3(0, 0.18, 0.069) - pivot, Vector3(0.035, 0.019, 0.007), MINT)
		_tube(vacuum_surface, PackedVector3Array([Vector3(0.03, 0.15, 0.055) - pivot, Vector3(0.076, 0.125, 0.02) - pivot, Vector3(0.075, 0.13, -0.04) - pivot, Vector3(0.04, 0.14, -0.06) - pivot]), 0.011, INK, 5)
		result = _commit(vacuum_surface, key)
	result.resource_name = "Gym_" + key
	_meshes[key] = result
	return result


static func _commit(surface: SurfaceTool, key: String) -> ArrayMesh:
	surface.index()
	var result := surface.commit()
	result.resource_name = "Gym_" + key
	result.surface_set_material(0, material(key))
	return result


static func _instance(value: Mesh, node_name: String) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.name = node_name
	result.mesh = value
	result.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return result


static func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, outward: Vector3) -> void:
	var normal := outward.normalized()
	# Godot's front faces use clockwise winding; normal points outside.
	var reverse := (b - a).cross(c - a).dot(normal) > 0.0
	for point: Vector3 in ([a, c, b] if reverse else [a, b, c]):
		surface.set_normal(normal)
		surface.set_color(color)
		surface.add_vertex(point)


static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, outward: Vector3) -> void:
	_triangle(surface, a, b, c, color, outward)
	_triangle(surface, a, c, d, color, outward)


static func _box(surface: SurfaceTool, center: Vector3, size: Vector3, color: Color) -> void:
	var h := size * 0.5
	var p: Array[Vector3] = []
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-1.0, 1.0]: p.append(center + Vector3(x * h.x, y * h.y, z * h.z))
	_quad(surface, p[0], p[1], p[3], p[2], color, Vector3.LEFT)
	_quad(surface, p[4], p[6], p[7], p[5], color, Vector3.RIGHT)
	_quad(surface, p[0], p[4], p[5], p[1], color.darkened(0.05), Vector3.DOWN)
	_quad(surface, p[2], p[3], p[7], p[6], color.lightened(0.04), Vector3.UP)
	_quad(surface, p[0], p[2], p[6], p[4], color, Vector3.FORWARD)
	_quad(surface, p[1], p[5], p[7], p[3], color, Vector3.BACK)


static func _mound(surface: SurfaceTool, center: Vector3, size: Vector3, color: Color, segments: int, phase: float) -> void:
	var rings: Array[PackedVector3Array] = []
	for row in 3:
		var ring := PackedVector3Array()
		var fraction := [1.0, 0.76, 0.36][row] as float
		for i in segments:
			var angle := TAU * float(i) / float(segments) + phase
			var wobble := 1.0 + sin(float(i) * 2.3 + phase) * 0.15
			var height: float = size.y * [0.04, 0.49, 0.90][row] * (1.0 + sin(float(i) * 1.9) * 0.09)
			ring.append(center + Vector3(cos(angle) * size.x * fraction * wobble, height, sin(angle) * size.z * fraction * wobble))
		rings.append(ring)
	for row in 2:
		for i in segments:
			var j := (i + 1) % segments
			var a := rings[row][i]
			var b := rings[row][j]
			var c := rings[row + 1][j]
			var d := rings[row + 1][i]
			var normal := (a + b + c + d) * 0.25 - center
			normal.y = size.y * 1.7
			_quad(surface, a, b, c, d, color.lightened(0.05 * float((i + row) % 3)), normal)
	for i in segments:
		_triangle(surface, rings[2][i], rings[2][(i + 1) % segments], center + Vector3(0.008, size.y, 0), color.lightened(0.08), Vector3.UP)


static func _crystal_cluster(surface: SurfaceTool, cracked: bool) -> void:
	var starts := [Vector3(0, 0, 0), Vector3(-0.09, 0, 0.01), Vector3(0.075, 0, 0.035), Vector3(0.005, 0, -0.086), Vector3(-0.035, 0, 0.095)]
	var ends := [Vector3(0.022, 0.325, -0.014), Vector3(-0.137, 0.21, 0.025), Vector3(0.13, 0.24, 0.06), Vector3(0.022, 0.205, -0.13), Vector3(-0.045, 0.145, 0.146)]
	for i in starts.size():
		var start: Vector3 = starts[i]
		var end: Vector3 = ends[i]
		var radius := 0.057 if i == 0 else 0.038
		var tint := VIOLET.lerp(CYAN, float(i % 3) * 0.30)
		if cracked:
			# Broken spires lean apart and show a dark, open break across the shaft.
			var axis := end - start
			var cut := start + axis * 0.52
			_prism(surface, start, cut, radius, radius * 0.90, 5, tint.darkened(0.10), float(i) * 0.7, false)
			var offset := Vector3((-1.0 if i % 2 else 1.0) * 0.018, 0.014, 0.008)
			_prism(surface, cut + offset, end + offset * 1.8, radius * 0.86, radius * 0.88, 5, tint, float(i) * 0.7, true)
		else:
			_prism(surface, start, end, radius, radius * 0.95, 5, tint, float(i) * 0.7)


static func _prism(surface: SurfaceTool, start: Vector3, end: Vector3, radius: float, shoulder_radius: float, sides: int, color: Color, phase: float = 0.0, pointed: bool = true) -> void:
	var axis := (end - start).normalized()
	var u := axis.cross(Vector3.RIGHT).normalized()
	if u.length_squared() < 0.01: u = axis.cross(Vector3.UP).normalized()
	var v := axis.cross(u).normalized()
	var shoulder := start.lerp(end, 0.70) if pointed else end
	for i in sides:
		var a := TAU * float(i) / float(sides) + phase
		var b := TAU * float(i + 1) / float(sides) + phase
		var ra := u * cos(a) + v * sin(a)
		var rb := u * cos(b) + v * sin(b)
		var base_a := start + ra * radius
		var base_b := start + rb * radius
		# Tilted spires have a clipped flat foot on the carpet plane.
		base_a.y = maxf(base_a.y, 0.001)
		base_b.y = maxf(base_b.y, 0.001)
		var tint := color.lightened(0.16 if i % 3 == 0 else 0.0).darkened(0.13 if i % 3 == 2 else 0.0)
		_quad(surface, base_a, base_b, shoulder + rb * shoulder_radius, shoulder + ra * shoulder_radius, tint, (ra + rb).normalized())
		if pointed:
			_triangle(surface, shoulder + ra * shoulder_radius, shoulder + rb * shoulder_radius, end, tint.lightened(0.16), (ra + rb + axis).normalized())
		else:
			_triangle(surface, shoulder + ra * shoulder_radius, shoulder + rb * shoulder_radius, end, color.lightened(0.30), axis)
		_triangle(surface, base_a, base_b, start, color.darkened(0.25), -axis)


static func _hair(surface: SurfaceTool, loose: bool) -> void:
	# Long looping silhouettes with lifted over/under crossings. Ends taper.
	# Seven fourteen-segment tubes + three wisps = 1,008 triangles, one draw.
	for strand in 7:
		var points := PackedVector3Array()
		var phase := float(strand) * 0.81
		for sample_index in 15:
			var t := float(sample_index) / 14.0
			var angle := t * TAU * (0.95 + float(strand % 3) * 0.23) + phase
			var radius := 0.072 + float(strand % 4) * 0.022
			var x := cos(angle) * radius + sin(t * PI * 3.0 + phase) * 0.029
			var z := sin(angle * 1.38) * radius * 0.75 + cos(t * PI * 2.0 + phase) * 0.028
			if strand % 3 == 1:
				x = sin(angle * 1.52) * radius * 0.82 + cos(phase) * 0.022
			var y := 0.017 + sin(t * PI) * 0.027 + float(strand % 3) * 0.008
			if loose:
				x *= 1.12
				z *= 0.85
				y += sin(t * PI) * 0.035
			points.append(Vector3(x, y, z))
		var tint := HAIR_DARK if strand % 3 != 0 else HAIR_LIGHT
		_tube(surface, points, 0.008 if strand % 2 == 0 else 0.0065, tint, 4, true)
	for strand in 3:
		var points := PackedVector3Array()
		var angle := float(strand) * 2.3 + 0.4
		for sample_index in 7:
			var t := float(sample_index) / 6.0
			var r := 0.075 + t * 0.105
			points.append(Vector3(cos(angle + t * 0.8) * r, 0.015 + sin(t * PI) * 0.022, sin(angle + t * 0.8) * r))
		_tube(surface, points, 0.0055, HAIR_LIGHT if strand == 0 else HAIR_DARK, 4, true)


static func _tube(surface: SurfaceTool, points: PackedVector3Array, radius: float, color: Color, sides: int = 6, taper: bool = false) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in points.size():
		var tangent := points[mini(i + 1, points.size() - 1)] - points[maxi(0, i - 1)]
		tangent = tangent.normalized()
		var u := tangent.cross(Vector3.UP).normalized()
		if u.length_squared() < 0.01: u = tangent.cross(Vector3.RIGHT).normalized()
		var v := tangent.cross(u).normalized()
		var width := radius
		if taper:
			var t := float(i) / float(points.size() - 1)
			width *= 0.25 + 0.75 * pow(sin(t * PI), 0.30)
		var ring := PackedVector3Array()
		for side in sides:
			var a := TAU * float(side) / float(sides)
			ring.append(points[i] + (u * cos(a) + v * sin(a)) * width)
		rings.append(ring)
	for i in points.size() - 1:
		for side in sides:
			var next := (side + 1) % sides
			var center := (points[i] + points[i + 1]) * 0.5
			var a := rings[i][side]
			var b := rings[i][next]
			var c := rings[i + 1][next]
			var d := rings[i + 1][side]
			var normal := ((a + b + c + d) * 0.25 - center).normalized()
			_quad(surface, a, b, c, d, color, normal)
	for side in sides:
		_triangle(surface, rings[0][side], rings[0][(side + 1) % sides], points[0], color, points[0] - points[1])
		_triangle(surface, rings[-1][side], rings[-1][(side + 1) % sides], points[-1], color, points[-1] - points[-2])


static func _ellipsoid(surface: SurfaceTool, center: Vector3, radius: Vector3, color: Color, sides: int, rows: int) -> void:
	for row in rows:
		var latitude_a := -PI * 0.5 + PI * float(row) / float(rows)
		var latitude_b := -PI * 0.5 + PI * float(row + 1) / float(rows)
		for side in sides:
			var a := TAU * float(side) / float(sides)
			var b := TAU * float(side + 1) / float(sides)
			var p := center + Vector3(cos(a) * cos(latitude_a), sin(latitude_a), sin(a) * cos(latitude_a)) * radius
			var q := center + Vector3(cos(b) * cos(latitude_a), sin(latitude_a), sin(b) * cos(latitude_a)) * radius
			var r := center + Vector3(cos(b) * cos(latitude_b), sin(latitude_b), sin(b) * cos(latitude_b)) * radius
			var s := center + Vector3(cos(a) * cos(latitude_b), sin(latitude_b), sin(a) * cos(latitude_b)) * radius
			var normal := ((p + q + r + s) * 0.25 - center) / radius
			if row > 0: _triangle(surface, p, q, r, color, normal)
			if row < rows - 1: _triangle(surface, p, r, s, color, normal)


static func _brush(surface: SurfaceTool) -> void:
	_box(surface, Vector3(0, 0.082, 0), Vector3(0.32, 0.065, 0.12), ORANGE)
	_box(surface, Vector3(0, 0.117, 0), Vector3(0.26, 0.012, 0.075), CREAM)
	for row in 3:
		for tooth in 10:
			_box(surface, Vector3(-0.14 + float(tooth) * 0.031, 0.027, -0.042 + float(row) * 0.041), Vector3(0.018, 0.054, 0.021), EARTH_DARK if tooth % 3 else EARTH_LIGHT)
	_tube(surface, PackedVector3Array([Vector3(0, 0.11, 0.025), Vector3(0, 0.22, 0.20), Vector3(0, 0.26, 0.28)]), 0.019, METAL, 7)
	_tube(surface, PackedVector3Array([Vector3(0, 0.215, 0.195), Vector3(0, 0.28, 0.31)]), 0.029, TEAL, 7)


static func _hammer(surface: SurfaceTool) -> void:
	_box(surface, Vector3(0, 0.067, -0.025), Vector3(0.25, 0.12, 0.105), METAL)
	_box(surface, Vector3(-0.135, 0.067, -0.025), Vector3(0.035, 0.13, 0.12), INK)
	_box(surface, Vector3(0.135, 0.067, -0.025), Vector3(0.035, 0.13, 0.12), INK)
	_tube(surface, PackedVector3Array([Vector3(0, 0.07, 0), Vector3(0, 0.15, 0.22)]), 0.023, EARTH_LIGHT, 7)
	_tube(surface, PackedVector3Array([Vector3(0, 0.125, 0.16), Vector3(0, 0.175, 0.29)]), 0.033, ORANGE, 7)
	for i in 3:
		_box(surface, Vector3(0, 0.145 + float(i) * 0.008, 0.20 + float(i) * 0.025), Vector3(0.064, 0.009, 0.009), EARTH_DARK)


static func _roller(surface: SurfaceTool) -> void:
	_tube(surface, PackedVector3Array([Vector3(-0.15, 0.063, 0), Vector3(0.15, 0.063, 0)]), 0.06, CREAM, 12)
	_tube(surface, PackedVector3Array([Vector3(-0.16, 0.063, 0), Vector3(-0.16, 0.063, 0.12), Vector3(0, 0.10, 0.14), Vector3(0, 0.19, 0.27)]), 0.012, METAL, 6)
	_tube(surface, PackedVector3Array([Vector3(0, 0.145, 0.20), Vector3(0, 0.22, 0.33)]), 0.03, TEAL, 8)
	# A fine visible seam signals adhesive paper wrapped around the cylinder.
	_tube(surface, PackedVector3Array([Vector3(-0.135, 0.12, 0.008), Vector3(0.13, 0.12, 0.008)]), 0.0035, EARTH_LIGHT, 4)


static func _vacuum(surface: SurfaceTool, scale_factor: float) -> void:
	_box(surface, Vector3(0, 0.031, -0.035) * scale_factor, Vector3(0.31, 0.05, 0.14) * scale_factor, TEAL)
	_box(surface, Vector3(0, 0.013, -0.104) * scale_factor, Vector3(0.27, 0.022, 0.014) * scale_factor, INK)
	_box(surface, Vector3(0, 0.06, -0.046) * scale_factor, Vector3(0.22, 0.018, 0.06) * scale_factor, MINT)
	_tube(surface, PackedVector3Array([Vector3(0, 0.055, 0.01) * scale_factor, Vector3(0, 0.23, 0.22) * scale_factor]), 0.019 * scale_factor, METAL, 8)
	_tube(surface, PackedVector3Array([Vector3(0, 0.22, 0.20) * scale_factor, Vector3(0, 0.29, 0.27) * scale_factor, Vector3(0.07, 0.28, 0.31) * scale_factor, Vector3(0.12, 0.19, 0.34) * scale_factor]), 0.027 * scale_factor, INK, 7)


static func _glove(surface: SurfaceTool) -> void:
	_ellipsoid(surface, Vector3(0, 0.095, 0.035), Vector3(0.075, 0.032, 0.09), CREAM, 10, 5)
	for i in 4:
		var x := -0.052 + float(i) * 0.035
		_tube(surface, PackedVector3Array([Vector3(x, 0.09, -0.015), Vector3(x, 0.06, -0.085), Vector3(x, 0.025, -0.12 + absf(x) * 0.35)]), 0.018, CREAM, 6)
	_tube(surface, PackedVector3Array([Vector3(0.055, 0.085, 0.04), Vector3(0.105, 0.06, -0.005), Vector3(0.09, 0.028, -0.045)]), 0.022, CREAM, 6)
	_box(surface, Vector3(0, 0.095, 0.12), Vector3(0.115, 0.06, 0.045), TEAL)
