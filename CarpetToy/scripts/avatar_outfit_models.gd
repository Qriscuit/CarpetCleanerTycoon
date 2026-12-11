extends RefCounted
## Fitted opaque cloth shells reuse the body's topology and original skin weights.
## Geometry is built once on attachment, never while changing outfits or posing.
const IDS := ["teacher", "cleaner", "gardener", "casual", "astronaut", "aviator", "diver", "ranger", "racer", "phoenix", "storm", "void", "verdant", "astral"]
const ADVENTURE_IDS := ["astronaut", "aviator", "diver", "ranger", "racer"]
const MYTHIC_IDS := ["phoenix", "storm", "void", "verdant", "astral"]
const HELPER_SCALE := 0.144
const CACHE_LIMIT := 128
static var _meshes: Dictionary = {}
static var _material: StandardMaterial3D


static func mesh_for(source: Mesh, outfit: String, profile: String, units: float, part: String = "", offset: Vector3 = Vector3.ZERO) -> ArrayMesh:
	var key := "%s/%s/%.4f/%s" % [profile, outfit, units, part]
	if _meshes.has(key): return _meshes[key]
	var input := source.surface_get_arrays(0)
	var raw: PackedVector3Array = input[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = input[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = input[Mesh.ARRAY_INDEX]
	var skinned: bool = input[Mesh.ARRAY_BONES] != null and not input[Mesh.ARRAY_BONES].is_empty()
	var stride := int(input[Mesh.ARRAY_BONES].size() / raw.size()) if skinned else 0
	var vertices: Array[Dictionary] = []
	var smooth: Dictionary = {}
	for index in raw.size():
		var vertex_key := str(raw[index].snapped(Vector3.ONE * 0.00001))
		smooth[vertex_key] = (smooth.get(vertex_key, Vector3.ZERO) as Vector3) + normals[index]
	for index in raw.size():
		var weights := PackedFloat32Array()
		var bones := PackedInt32Array()
		if skinned:
			for influence in stride:
				bones.append(input[Mesh.ARRAY_BONES][index * stride + influence])
				weights.append(input[Mesh.ARRAY_WEIGHTS][index * stride + influence])
		var displacement: Vector3 = smooth[str(raw[index].snapped(Vector3.ONE * 0.00001))].normalized()
		vertices.append({"p": (raw[index] + offset) / units, "n": normals[index], "d": displacement, "b": bones, "w": weights})
	var output := {"p": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "b": PackedInt32Array(), "w": PackedFloat32Array()}
	var helper := profile == "helper"
	for triangle in int(indices.size() / 3):
		var polygon: Array[Dictionary] = [vertices[indices[triangle * 3]], vertices[indices[triangle * 3 + 1]], vertices[indices[triangle * 3 + 2]]]
		if helper:
			if part == "Body":
				_emit_polygon(output, _clip(polygon, 1, 1.55, false), outfit, units, offset, 0.025, stride)
			elif part.ends_with("Arm"):
				var cuff := 1.12 if outfit in ["teacher", "casual"] or outfit in ADVENTURE_IDS or outfit in MYTHIC_IDS else 1.31
				_emit_polygon(output, _clip(polygon, 1, cuff, true), outfit, units, offset, 0.025, stride, true)
			else:
				_emit_polygon(output, polygon, outfit, units, offset, 0.022, stride)
		else:
			polygon = _clip(polygon, 1, 1.655, false)
			var middle := _clip(_clip(polygon, 0, -0.34, true), 0, 0.34, false)
			_emit_polygon(output, middle, outfit, units, offset, 0.027, stride)
			for side in [-1.0, 1.0]:
				var arm := _clip(polygon, 0, side * 0.34, side > 0)
				var cuff := 0.965 if outfit in ["teacher", "casual"] or outfit in ADVENTURE_IDS or outfit in MYTHIC_IDS else 1.29
				_emit_polygon(output, _clip(arm, 1, cuff, true), outfit, units, offset, 0.027, stride, true)
	output["source_indices"] = indices
	if part.is_empty() or part == "Body":
		output["projection_grid"] = _projection_grid(vertices, indices)
		_details(output, vertices, outfit, units, offset, stride, helper)
	if outfit in ADVENTURE_IDS:
		_adventure_limb_details(output, vertices, outfit, units, offset, stride, helper, part)
	if outfit in MYTHIC_IDS:
		_mythic_limb_details(output, vertices, outfit, units, offset, stride, helper, part)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = output.p
	arrays[Mesh.ARRAY_NORMAL] = output.n
	arrays[Mesh.ARRAY_COLOR] = output.c
	if skinned:
		arrays[Mesh.ARRAY_BONES] = output.b
		arrays[Mesh.ARRAY_WEIGHTS] = output.w
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if stride == 8 else 0)
	result.resource_name = "Outfit_%s_%s" % [outfit, part if helper else profile]
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.86
	result.surface_set_material(0, _material)
	while _meshes.size() >= CACHE_LIMIT: _meshes.erase(_meshes.keys()[0])
	_meshes[key] = result
	return result


static func cache_stats() -> Dictionary:
	return {"meshes": _meshes.size(), "limit": CACHE_LIMIT}


static func _clip(polygon: Array[Dictionary], axis: int, value: float, greater: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if polygon.is_empty(): return result
	var previous: Dictionary = polygon[-1]
	var previous_inside: bool = previous.p[axis] >= value if greater else previous.p[axis] <= value
	for current: Dictionary in polygon:
		var inside: bool = current.p[axis] >= value if greater else current.p[axis] <= value
		if inside != previous_inside:
			var t: float = (value - previous.p[axis]) / (current.p[axis] - previous.p[axis])
			result.append(_blend(previous, current, t))
		if inside: result.append(current)
		previous = current
		previous_inside = inside
	return result


static func _blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var combined: Dictionary = {}
	for index in a.b.size():
		combined[a.b[index]] = float(combined.get(a.b[index], 0.0)) + a.w[index] * (1.0 - t)
		combined[b.b[index]] = float(combined.get(b.b[index], 0.0)) + b.w[index] * t
	var keys := combined.keys()
	keys.sort_custom(func(left, right): return combined[left] > combined[right])
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total := 0.0
	for index in a.b.size():
		var bone: int = keys[index] if index < keys.size() else 0
		var weight: float = combined[bone] if index < keys.size() else 0.0
		bones.append(bone)
		weights.append(weight)
		total += weight
	for index in weights.size(): weights[index] /= maxf(total, 0.00001)
	return {"p": (a.p as Vector3).lerp(b.p, t), "n": (a.n as Vector3).lerp(b.n, t).normalized(), "d": (a.d as Vector3).lerp(b.d,t).normalized(), "b": bones, "w": weights}


static func _emit_polygon(output: Dictionary, polygon: Array[Dictionary], outfit: String, units: float, offset: Vector3, thickness: float, stride: int, sleeve: bool = false) -> void:
	var pieces: Array = [polygon]
	if not sleeve or outfit in ADVENTURE_IDS or outfit in MYTHIC_IDS:
		var body_boundaries := {"teacher": [0.20,1.02], "cleaner": [0.18,1.08], "gardener": [0.29,1.04], "casual": [0.075,0.20,1.02],
			"astronaut": [0.12,0.27,0.94,1.04], "aviator": [0.22,1.01,1.10], "diver": [0.24,0.95,1.05], "ranger": [0.30,0.94,1.02], "racer": [0.14,0.24,0.98,1.07],
			"phoenix": [0.16,0.37,0.97,1.06], "storm": [0.12,0.42,0.97,1.06], "void": [0.24,0.89,0.98], "verdant": [0.15,0.40,0.99,1.07], "astral": [0.13,0.28,0.96,1.05]}
		var sleeve_boundaries := {"astronaut": [1.13], "aviator": [1.10], "diver": [1.11], "ranger": [], "racer": [1.14],
			"phoenix": [1.16], "storm": [1.17], "void": [1.14], "verdant": [1.16], "astral": [1.14]}
		var boundaries: Array = sleeve_boundaries.get(outfit, []) if sleeve else body_boundaries[outfit]
		for boundary: float in boundaries:
			var split: Array = []
			for piece: Array[Dictionary] in pieces:
				var below := _clip(piece,1,boundary,false)
				var above := _clip(piece,1,boundary,true)
				if below.size() >= 3: split.append(below)
				if above.size() >= 3: split.append(above)
			pieces = split
	for piece: Array[Dictionary] in pieces:
		var center := Vector3.ZERO
		for vertex: Dictionary in piece: center += vertex.p
		center /= maxf(piece.size(),1)
		var color := _cloth_color(outfit, center, sleeve)
		for index in maxi(piece.size() - 2, 0):
			for vertex: Dictionary in [piece[0],piece[index+1],piece[index+2]]:
				var point: Vector3 = vertex.p
				var relief := thickness
				# Keep the original narrow inner-leg gap open beneath trousers.
				if point.y < 0.82 and absf(point.x) < 0.08: relief *= 0.20
				_emit(output, vertex, point + (vertex.d as Vector3)*relief, vertex.n, color, units, offset, stride)


static func _cloth_color(outfit: String, point: Vector3, sleeve: bool) -> Color:
	match outfit:
		"teacher":
			if not sleeve and point.y < 0.20: return Color("684333")
			if not sleeve and point.y < 1.02: return Color("29384f")
			return Color("823c4d")
		"cleaner":
			if not sleeve and point.y < 0.18: return Color("304853")
			if not sleeve and point.y < 1.08: return Color("2d8f8b")
			return Color("f0e4cb")
		"gardener":
			if not sleeve and point.y < 0.29: return Color("634c38")
			if not sleeve and point.y < 1.04: return Color("424f42")
			return Color("c39648")
		"casual":
			if not sleeve and point.y < 0.075: return Color("eee9dd")
			if not sleeve and point.y < 0.20: return Color("657d8e")
			if not sleeve and point.y < 1.02: return Color("3c404b")
			return Color("537fad")
		"astronaut":
			if sleeve: return Color("c56d35") if point.y < 1.13 else Color("e8e3cb")
			if point.y < 0.12: return Color("354c55")
			if point.y < 0.27 or (point.y >= 0.94 and point.y < 1.04): return Color("c56d35")
			return Color("e8e3cb")
		"aviator":
			if sleeve: return Color("d4bd8c") if point.y < 1.10 else Color("74503a")
			if point.y < 0.22: return Color("3c3029")
			if point.y < 1.01: return Color("6f6b52")
			if point.y < 1.10: return Color("d4bd8c")
			return Color("74503a")
		"diver":
			if sleeve: return Color("1d3043") if point.y < 1.11 else Color("245b60")
			if point.y < 0.24: return Color("152936")
			if point.y >= 0.95 and point.y < 1.05: return Color("ab844b")
			return Color("1d394d") if point.y < 0.95 else Color("245b60")
		"ranger":
			if sleeve: return Color("ae9e71")
			if point.y < 0.30: return Color("594331")
			if point.y < 0.94: return Color("536043")
			if point.y < 1.02: return Color("704f32")
			return Color("3d664d")
		"racer":
			if sleeve: return Color("343943") if point.y < 1.14 else Color("b84039")
			if point.y < 0.14: return Color("303741")
			if point.y < 0.24 or (point.y >= 0.98 and point.y < 1.07): return Color("e8dfc9")
			return Color("343943") if point.y < 0.98 else Color("b84039")
		"phoenix":
			if sleeve: return Color("d79b42") if point.y < 1.16 else Color("9e3341")
			if point.y < 0.16: return Color("5b2932")
			if point.y < 0.37 or (point.y >= 0.97 and point.y < 1.06): return Color("d79b42")
			return Color("642939") if point.y < 0.97 else Color("a93842")
		"storm":
			if sleeve: return Color("7c9da9") if point.y < 1.17 else Color("263c55")
			if point.y < 0.12: return Color("24323e")
			if point.y < 0.42 or (point.y >= 0.97 and point.y < 1.06): return Color("7c9da9")
			return Color("273c53")
		"void":
			if sleeve: return Color("78608f") if point.y < 1.14 else Color("35243e")
			if point.y < 0.24: return Color("292331")
			if point.y >= 0.89 and point.y < 0.98: return Color("846695")
			return Color("302438") if point.y < 0.89 else Color("553856")
		"verdant":
			if sleeve: return Color("765238") if point.y < 1.16 else Color("455a3c")
			if point.y < 0.15: return Color("423729")
			if point.y < 0.40 or (point.y >= 0.99 and point.y < 1.07): return Color("765238")
			return Color("384635") if point.y < 0.99 else Color("705039")
		"astral":
			if sleeve: return Color("c5a568") if point.y < 1.14 else Color("ddd9c5")
			if point.y < 0.13: return Color("25324b")
			if point.y < 0.28 or (point.y >= 0.96 and point.y < 1.05): return Color("c5a568")
			return Color("273655")
	return Color.WHITE


static func _emit(output: Dictionary, source: Dictionary, point: Vector3, normal: Vector3, color: Color, units: float, offset: Vector3, stride: int) -> void:
	output.p.append(point * units - offset)
	output.n.append(normal)
	output.c.append(color)
	for influence in stride:
		output.b.append(source.b[influence])
		output.w.append(source.w[influence])


static func _nearest(vertices: Array[Dictionary], point: Vector3) -> Dictionary:
	var nearest := vertices[0]
	var distance := INF
	for vertex: Dictionary in vertices:
		var candidate: float = (vertex.p as Vector3).distance_squared_to(point)
		if candidate < distance:
			distance = candidate
			nearest = vertex
	return nearest


static func _projection_grid(vertices: Array[Dictionary], indices: PackedInt32Array) -> Dictionary:
	# Front panels only test body triangles overlapping their XY cell. This keeps
	# fitted skin interpolation bounded during initial wardrobe construction.
	var grid: Dictionary = {}
	for triangle in int(indices.size() / 3):
		var a: Vector3 = vertices[indices[triangle * 3]].p
		var b: Vector3 = vertices[indices[triangle * 3 + 1]].p
		var c: Vector3 = vertices[indices[triangle * 3 + 2]].p
		var first := Vector2i(floori(minf(a.x, minf(b.x, c.x)) * 10.0), floori(minf(a.y, minf(b.y, c.y)) * 10.0))
		var last := Vector2i(floori(maxf(a.x, maxf(b.x, c.x)) * 10.0), floori(maxf(a.y, maxf(b.y, c.y)) * 10.0))
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var key := Vector2i(x,y)
				if not grid.has(key): grid[key] = []
				grid[key].append(triangle)
	return grid


static func _panel(output: Dictionary, vertices: Array[Dictionary], outline: PackedVector2Array, color: Color, units: float, offset: Vector3, stride: int, depth: float = 0.04, helper: bool = false, subdivisions: int = 2) -> void:
	var area := 0.0
	for index in outline.size(): area += outline[index].cross(outline[(index + 1) % outline.size()])
	if area < 0.0: outline.reverse()
	for index in maxi(outline.size() - 2, 0):
		_panel_triangle(output,vertices,outline[0],outline[index+1],outline[index+2],color,units,offset,stride,depth,helper,subdivisions)


static func _panel_triangle(output: Dictionary, vertices: Array[Dictionary], a: Vector2, b: Vector2, c: Vector2, color: Color, units: float, offset: Vector3, stride: int, depth: float, helper: bool, subdivisions: int) -> void:
	if subdivisions > 0:
		var ab := (a+b)*0.5
		var bc := (b+c)*0.5
		var ca := (c+a)*0.5
		for triangle: Array in [[a,ab,ca],[ab,b,bc],[ca,bc,c],[ab,bc,ca]]:
			_panel_triangle(output,vertices,triangle[0],triangle[1],triangle[2],color,units,offset,stride,depth,helper,subdivisions-1)
		return
	for xy: Vector2 in [a,b,c]:
		var target := Vector3(xy.x,xy.y-(0.085 if helper else 0.0),-0.22)
		var closest: Dictionary = vertices[0]
		var best := INF
		var found_surface := false
		var source_indices: PackedInt32Array = output.source_indices
		var cell := Vector2i(floori(target.x * 10.0), floori(target.y * 10.0))
		for triangle: int in output.projection_grid.get(cell, []):
			var va: Dictionary = vertices[source_indices[triangle*3]]
			var vb: Dictionary = vertices[source_indices[triangle*3+1]]
			var vc: Dictionary = vertices[source_indices[triangle*3+2]]
			var ab := Vector2(vb.p.x-va.p.x,vb.p.y-va.p.y)
			var ac := Vector2(vc.p.x-va.p.x,vc.p.y-va.p.y)
			var at := Vector2(target.x-va.p.x,target.y-va.p.y)
			var determinant := ab.cross(ac)
			if absf(determinant) < 0.0000001: continue
			var u := at.cross(ac)/determinant
			var v := ab.cross(at)/determinant
			if u < -0.00001 or v < -0.00001 or u+v > 1.00001: continue
			var z: float = va.p.z + (vb.p.z-va.p.z)*u + (vc.p.z-va.p.z)*v
			if z >= best: continue
			best = z
			found_surface = true
			closest = _blend(_blend(va,vb,clampf(u/maxf(1.0-v,0.00001),0.0,1.0)),vc,clampf(v,0.0,1.0))
		if found_surface:
			_emit(output,closest,(closest.p as Vector3)+(closest.d as Vector3)*(depth+0.020),closest.n,color,units,offset,stride)
			continue
		best = INF
		for vertex: Dictionary in vertices:
			if vertex.n.z >= -0.20: continue
			var distance := Vector2(target.x-vertex.p.x,target.y-vertex.p.y).length_squared()
			if distance < best:
				best = distance
				closest = vertex
		var normal: Vector3 = closest.d
		var projected: float = closest.p.z - ((target.x-closest.p.x)*normal.x+(target.y-closest.p.y)*normal.y) / minf(normal.z,-0.20)
		target.z = clampf(projected,-0.34,-0.10) - depth - 0.020
		_emit(output,closest,target,Vector3.FORWARD,color,units,offset,stride)


static func _details(output: Dictionary, vertices: Array[Dictionary], outfit: String, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	if outfit in MYTHIC_IDS:
		_mythic_details(output, vertices, outfit, units, offset, stride, helper)
		return
	if outfit in ADVENTURE_IDS:
		_adventure_details(output, vertices, outfit, units, offset, stride, helper)
		return
	var cream := Color("f3ead7")
	match outfit:
		"teacher":
			_panel(output, vertices, PackedVector2Array([Vector2(-0.09,1.59),Vector2(0.09,1.59),Vector2(0.075,1.25),Vector2(-0.075,1.25)]),cream,units,offset,stride,0.030,helper)
			_panel(output, vertices, PackedVector2Array([Vector2(-0.13,1.60),Vector2(-0.015,1.53),Vector2(-0.075,1.43),Vector2(-0.18,1.54)]), cream, units, offset, stride, 0.045, helper)
			_panel(output, vertices, PackedVector2Array([Vector2(0.015,1.53),Vector2(0.13,1.60),Vector2(0.18,1.54),Vector2(0.075,1.43)]), cream, units, offset, stride, 0.045, helper)
			_panel(output, vertices, PackedVector2Array([Vector2(-0.035,1.50),Vector2(0.035,1.50),Vector2(0.045,1.25),Vector2(0,1.20),Vector2(-0.045,1.25)]), Color("343d54"), units, offset, stride, 0.055, helper)
			for y in [1.16, 1.31]: _button(output, vertices, Vector3(0.025,y,-0.235), Color("d8b57a"), units, offset, stride, helper)
		"cleaner", "gardener":
			var fabric := Color("278380") if outfit == "cleaner" else Color("829879")
			if outfit == "cleaner":
				_panel(output,vertices,PackedVector2Array([Vector2(-0.20,1.43),Vector2(0.20,1.43),Vector2(0.22,1.02),Vector2(-0.22,1.02)]),fabric,units,offset,stride,0.035,helper)
			for sign_value in [-1.0, 1.0]:
				var x: float = sign_value * 0.16
				_panel(output, vertices, PackedVector2Array([Vector2(x-0.035,1.59),Vector2(x+0.035,1.59),Vector2(x+0.035,1.32),Vector2(x-0.035,1.32)]), fabric, units, offset, stride, 0.038, helper)
				_button(output, vertices, Vector3(x,1.38,-0.24), Color("d9b66c"), units, offset, stride, helper)
			if outfit == "gardener":
				_panel(output, vertices, PackedVector2Array([Vector2(-0.18,1.38),Vector2(0.18,1.38),Vector2(0.245,0.89),Vector2(-0.245,0.89)]), fabric, units, offset, stride, 0.036, helper)
			_panel(output, vertices, PackedVector2Array([Vector2(-0.12,1.28),Vector2(0.12,1.28),Vector2(0.10,1.12),Vector2(-0.10,1.12)]), fabric.darkened(0.16), units, offset, stride, 0.065, helper)
		"casual":
			# A real raised hood shell behind the neck, rather than a color patch.
			_hood(output, vertices, units, offset, stride, helper)
			_panel(output, vertices, PackedVector2Array([Vector2(-0.17,1.23),Vector2(0.17,1.23),Vector2(0.19,1.08),Vector2(-0.19,1.08)]), Color("416a98"), units, offset, stride, 0.045, helper)
			for x in [-0.07,0.07]:
				_panel(output, vertices, PackedVector2Array([Vector2(x-0.009,1.53),Vector2(x+0.009,1.53),Vector2(x+0.013,1.32),Vector2(x-0.005,1.32)]), cream, units, offset, stride, 0.06, helper)


static func _button(output: Dictionary, vertices: Array[Dictionary], point: Vector3, color: Color, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	var outline := PackedVector2Array()
	for index in 8:
		var angle := -TAU * float(index) / 8.0
		outline.append(Vector2(point.x + cos(angle)*0.017,point.y + sin(angle)*0.017))
	_panel(output, vertices, outline, color, units, offset, stride, 0.075, helper)


static func _hood(output: Dictionary, vertices: Array[Dictionary], units: float, offset: Vector3, stride: int, helper: bool) -> void:
	var center := Vector3(0, 1.56 - (0.07 if helper else 0), 0.09)
	var radius := Vector3(0.245, 0.185, 0.18)
	for row in 4:
		for segment in 12:
			var points: Array[Vector3] = []
			for sample_point: Vector2 in [Vector2(segment,row),Vector2(segment+1,row),Vector2(segment+1,row+1),Vector2(segment,row+1)]:
				var angle := sample_point.x * TAU / 12.0
				var latitude := lerpf(-0.4, PI*0.5, sample_point.y/4.0)
				points.append(center + Vector3(cos(angle)*cos(latitude),sin(latitude),sin(angle)*cos(latitude))*radius)
			for triangle: Array in [[points[0],points[1],points[2]],[points[0],points[2],points[3]]]:
				for point: Vector3 in triangle:
					var source := _nearest(vertices, point)
					_emit(output, source, point, ((point-center)/radius).normalized(), Color("537fad"), units, offset, stride)


static func _adventure_details(output: Dictionary, vertices: Array[Dictionary], outfit: String, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	var shift := Vector3(0,-0.085 if helper else 0.0,0)
	var ivory := Color("e8dfc9")
	var charcoal := Color("303d49")
	var brass := Color("ba9255")
	match outfit:
		"astronaut":
			# Two opaque ribbed pressure seals and a rigid life-support pack keep
			# the head free for independently selected hats.
			_neck_ring(output,vertices,Vector3(0,1.60,0)+shift,Vector2(0.245,0.225),0.031,charcoal,units,offset,stride,helper)
			_neck_ring(output,vertices,Vector3(0,1.645,0)+shift,Vector2(0.225,0.205),0.027,ivory,units,offset,stride,helper)
			_block(output,vertices,Vector3(0,1.29,0.345)+shift,Vector3(0.46,0.62,0.23),ivory,units,offset,stride)
			_block(output,vertices,Vector3(0,1.30,0.475)+shift,Vector3(0.32,0.38,0.055),Color("c56d35"),units,offset,stride)
			for x in [-0.095,0.0,0.095]:
				_block(output,vertices,Vector3(x,1.29,0.508)+shift,Vector3(0.032,0.24,0.014),charcoal,units,offset,stride)
			for side in [-1.0,1.0]:
				_rect_panel(output,vertices,Vector2(side*0.235,1.35),Vector2(0.055,0.37),Color("c56d35"),units,offset,stride,0.04,helper)
			_block(output,vertices,Vector3(0,1.31,-0.28)+shift,Vector3(0.30,0.27,0.10),charcoal,units,offset,stride)
			_block(output,vertices,Vector3(-0.045,1.345,-0.337)+shift,Vector3(0.14,0.10,0.022),Color("75b3a5"),units,offset,stride)
			for x in [-0.075,0.0,0.075]:
				_block(output,vertices,Vector3(x,1.235,-0.338)+shift,Vector3(0.038,0.035,0.027),Color("e9a04c") if x < 0 else ivory,units,offset,stride)
		"aviator":
			var leather := Color("4d352a")
			var shearling := Color("d9c59a")
			var collar := PackedVector3Array()
			for index in 11:
				var angle := lerpf(-0.18,PI+0.18,float(index)/10.0)
				collar.append(Vector3(cos(angle)*0.225,1.59,sin(angle)*0.17)+shift)
			_accessory_tube(output,vertices,collar,0.049,shearling,units,offset,stride,5)
			for side in [-1.0,1.0]:
				_panel(output,vertices,PackedVector2Array([Vector2(side*0.055,1.56),Vector2(side*0.22,1.56),Vector2(side*0.13,1.36),Vector2(side*0.035,1.43)]),shearling,units,offset,stride,0.055,helper,1)
				_panel(output,vertices,PackedVector2Array([Vector2(side*0.22,1.45),Vector2(side*0.27,1.43),Vector2(side*0.09,1.08),Vector2(side*0.04,1.11)]),leather,units,offset,stride,0.06,helper,1)
				_block(output,vertices,Vector3(side*0.08,1.135,-0.30)+shift,Vector3(0.09,0.09,0.035),brass,units,offset,stride)
				_block(output,vertices,Vector3(side*0.16,1.31,0.244)+shift,Vector3(0.065,0.49,0.045),leather,units,offset,stride)
			_panel(output,vertices,PackedVector2Array([Vector2(-0.10,1.57),Vector2(0.07,1.57),Vector2(0.10,1.48),Vector2(-0.07,1.44)]),Color("b9673a"),units,offset,stride,0.075,helper,1)
			_panel(output,vertices,PackedVector2Array([Vector2(-0.09,1.47),Vector2(0.0,1.46),Vector2(-0.035,1.18),Vector2(-0.14,1.24)]),Color("c37b48"),units,offset,stride,0.08,helper,1)
			_rect_panel(output,vertices,Vector2(0.175,1.28),Vector2(0.12,0.11),Color("5c3d2d"),units,offset,stride,0.05,helper)
		"diver":
			_neck_ring(output,vertices,Vector3(0,1.615,0)+shift,Vector2(0.25,0.225),0.044,brass,units,offset,stride,helper)
			for side in [-1.0,1.0]:
				_capsule_accessory(output,vertices,Vector3(side*0.13,1.27,0.34)+shift,Vector3.UP,0.65,0.105,Color("bb9b5f"),units,offset,stride,8)
				_block(output,vertices,Vector3(side*0.13,1.64,0.34)+shift,Vector3(0.08,0.07,0.08),charcoal,units,offset,stride)
				var hose := PackedVector3Array([Vector3(side*0.13,1.67,0.34),Vector3(side*0.29,1.63,0.20),Vector3(side*0.32,1.52,-0.02),Vector3(side*0.27,1.37,-0.23),Vector3(side*0.12,1.29,-0.30)])
				for index in hose.size(): hose[index] += shift
				_accessory_tube(output,vertices,hose,0.032,Color("172c34"),units,offset,stride,5)
				_rect_panel(output,vertices,Vector2(side*0.19,1.30),Vector2(0.055,0.44),charcoal,units,offset,stride,0.045,helper)
			for y in [1.08,1.43]:
				_block(output,vertices,Vector3(0,y,0.449)+shift,Vector3(0.47,0.065,0.045),Color("344849"),units,offset,stride)
			_block(output,vertices,Vector3(0,1.30,-0.29)+shift,Vector3(0.22,0.22,0.075),brass,units,offset,stride)
			_block(output,vertices,Vector3(0,1.30,-0.335)+shift,Vector3(0.15,0.15,0.025),ivory,units,offset,stride)
			_block(output,vertices,Vector3(0.015,1.325,-0.355)+shift,Vector3(0.023,0.07,0.014),charcoal,units,offset,stride)
		"ranger":
			var canvas := Color("ae9263")
			var leather := Color("6b4c32")
			_capsule_accessory(output,vertices,Vector3(0,1.30,0.34)+shift,Vector3.RIGHT,0.57,0.13,canvas,units,offset,stride,8)
			for side in [-1.0,1.0]:
				_block(output,vertices,Vector3(side*0.17,1.30,0.451)+shift,Vector3(0.065,0.22,0.04),leather,units,offset,stride)
				_rect_panel(output,vertices,Vector2(side*0.20,1.35),Vector2(0.055,0.39),leather,units,offset,stride,0.04,helper)
				_block(output,vertices,Vector3(side*0.15,1.235,-0.264)+shift,Vector3(0.16,0.17,0.066),Color("729069"),units,offset,stride)
				_block(output,vertices,Vector3(side*0.29,1.025,-0.11)+shift,Vector3(0.16,0.20,0.19),canvas,units,offset,stride)
				_block(output,vertices,Vector3(side*0.29,1.10,-0.212)+shift,Vector3(0.14,0.055,0.035),leather,units,offset,stride)
			_panel(output,vertices,PackedVector2Array([Vector2(-0.18,1.59),Vector2(0.18,1.59),Vector2(0,1.36)]),Color("cb7540"),units,offset,stride,0.065,helper,1)
			_block(output,vertices,Vector3(0,1.42,-0.30)+shift,Vector3(0.075,0.08,0.045),Color("dfad61"),units,offset,stride)
			_rect_panel(output,vertices,Vector2(0,1.02),Vector2(0.12,0.085),brass,units,offset,stride,0.055,helper)
		"racer":
			for side in [-1.0,1.0]:
				_rect_panel(output,vertices,Vector2(side*0.215,1.37),Vector2(0.052,0.37),ivory,units,offset,stride,0.045,helper)
			_rect_panel(output,vertices,Vector2(0,1.38),Vector2(0.265,0.23),ivory,units,offset,stride,0.055,helper)
			# The number 07 is modeled as opaque strips, readable without a texture.
			for bar: Vector4 in [Vector4(-0.061,1.38,0.022,0.13),Vector4(0.003,1.38,0.022,0.13),Vector4(-0.029,1.445,0.064,0.022),Vector4(-0.029,1.315,0.064,0.022),Vector4(0.075,1.445,0.065,0.022),Vector4(0.100,1.38,0.022,0.13)]:
				_rect_panel(output,vertices,Vector2(-bar.x,bar.y),Vector2(bar.z,bar.w),charcoal,units,offset,stride,0.075,helper)
			_block(output,vertices,Vector3(0,1.30,0.23)+shift,Vector3(0.23,0.48,0.09),charcoal,units,offset,stride)
			for y in [1.15,1.28,1.41]:
				_block(output,vertices,Vector3(0,y,0.285)+shift,Vector3(0.16,0.065,0.025),Color("b84039"),units,offset,stride)


static func _adventure_limb_details(output: Dictionary, vertices: Array[Dictionary], outfit: String, units: float, offset: Vector3, stride: int, helper: bool, part: String) -> void:
	if outfit != "racer" and outfit != "astronaut": return
	for side in [-1.0,1.0]:
		var side_name := "Left" if side < 0 else "Right"
		if part.is_empty() or part == side_name+"Foot":
			var point := Vector3(side*(0.174 if helper else 0.18),0.43 if helper else 0.48,-0.17)
			_block(output,vertices,point,Vector3(0.18,0.22,0.085),Color("43545e") if outfit == "astronaut" else Color("b84039"),units,offset,stride)
		if outfit == "racer" and (part.is_empty() or part == side_name+"Arm"):
			_fitted_elbow_pad(output,vertices,side,units,offset,stride,helper)


static func _fitted_elbow_pad(output: Dictionary, vertices: Array[Dictionary], side: float, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	# Copy the sleeve's curved surface and original interpolated bone weights.
	# A single rigid elbow anchor lets a bent sleeve cross through a flat block.
	var center := Vector3(0,1.24 if helper else 1.20,-0.095 if helper else 0.015)
	var half := Vector2(0.115,0.10)
	var indices: PackedInt32Array = output.source_indices
	for triangle in int(indices.size()/3):
		var polygon: Array[Dictionary] = [vertices[indices[triangle*3]],vertices[indices[triangle*3+1]],vertices[indices[triangle*3+2]]]
		polygon = _clip(polygon,0,side*(0.39 if helper else 0.50),side > 0.0)
		polygon = _clip(_clip(polygon,1,center.y-half.x,true),1,center.y+half.x,false)
		polygon = _clip(_clip(polygon,2,center.z-half.y,true),2,center.z+half.y,false)
		# Four diagonal clips make softly chamfered corners in the YZ outline.
		for vertical in [-1.0,1.0]:
			for depth in [-1.0,1.0]:
				var normal := Vector3(0,vertical/half.x,depth/half.y)
				polygon = _clip_plane(polygon,normal,normal.dot(center)+1.65)
		for index in maxi(polygon.size()-2,0):
			for vertex: Dictionary in [polygon[0],polygon[index+1],polygon[index+2]]:
				var point: Vector3 = vertex.p
				var y_margin := 1.0-absf(point.y-center.y)/half.x
				var z_margin := 1.0-absf(point.z-center.z)/half.y
				var corner_margin := 1.65-absf(point.y-center.y)/half.x-absf(point.z-center.z)/half.y
				var side_margin := (side*point.x-(0.39 if helper else 0.50))*10.0
				var edge_margin := minf(minf(y_margin,z_margin),minf(corner_margin,side_margin))
				# Tuck the boundary back against the sleeve so the padded center
				# cannot look like a floating plate from a grazing camera angle.
				var relief := lerpf(0.036,0.060,smoothstep(0.0,0.35,edge_margin))
				_emit(output,vertex,point+(vertex.d as Vector3)*relief,vertex.n,Color("303d49"),units,offset,stride)


static func _clip_plane(polygon: Array[Dictionary], normal: Vector3, distance: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if polygon.is_empty(): return result
	var previous: Dictionary = polygon[-1]
	var previous_distance := normal.dot(previous.p)-distance
	for current: Dictionary in polygon:
		var current_distance := normal.dot(current.p)-distance
		if (current_distance <= 0.0) != (previous_distance <= 0.0):
			result.append(_blend(previous,current,previous_distance/(previous_distance-current_distance)))
		if current_distance <= 0.0: result.append(current)
		previous = current
		previous_distance = current_distance
	return result


static func _rect_panel(output: Dictionary, vertices: Array[Dictionary], center: Vector2, size: Vector2, color: Color, units: float, offset: Vector3, stride: int, depth: float, helper: bool) -> void:
	var half := size*0.5
	_panel(output,vertices,PackedVector2Array([center+Vector2(-half.x,-half.y),center+Vector2(half.x,-half.y),center+Vector2(half.x,half.y),center+Vector2(-half.x,half.y)]),color,units,offset,stride,depth,helper,1)


static func _solid_triangle(output: Dictionary, source: Dictionary, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, color: Color, units: float, offset: Vector3, stride: int) -> void:
	var normal := (b-a).cross(c-a).normalized()
	if normal.dot(outward) < 0.0: normal = -normal
	# Godot's front-facing triangle winding is clockwise.
	var points := [a,c,b] if (b-a).cross(c-a).dot(normal) > 0.0 else [a,b,c]
	for point: Vector3 in points: _emit(output,source,point,normal,color,units,offset,stride)


static func _block(output: Dictionary, vertices: Array[Dictionary], center: Vector3, size: Vector3, color: Color, units: float, offset: Vector3, stride: int) -> void:
	# Chamfered outline, one rigid skin anchor and 28 triangles per accessory.
	var half := size*0.5
	var bevel := minf(half.x,half.y)*0.26
	var outline := PackedVector2Array([Vector2(-half.x+bevel,-half.y),Vector2(half.x-bevel,-half.y),Vector2(half.x,-half.y+bevel),Vector2(half.x,half.y-bevel),Vector2(half.x-bevel,half.y),Vector2(-half.x+bevel,half.y),Vector2(-half.x,half.y-bevel),Vector2(-half.x,-half.y+bevel)])
	var source := _nearest(vertices,center)
	for sign_value in [-1.0,1.0]:
		for index in 6:
			var a := center+Vector3(outline[0].x,outline[0].y,half.z*sign_value)
			var b := center+Vector3(outline[index+1].x,outline[index+1].y,half.z*sign_value)
			var c := center+Vector3(outline[index+2].x,outline[index+2].y,half.z*sign_value)
			_solid_triangle(output,source,a,b,c,Vector3(0,0,sign_value),color,units,offset,stride)
	for index in 8:
		var p: Vector2 = outline[index]
		var q: Vector2 = outline[(index+1)%8]
		var a := center+Vector3(p.x,p.y,-half.z)
		var b := center+Vector3(q.x,q.y,-half.z)
		var c := center+Vector3(q.x,q.y,half.z)
		var d := center+Vector3(p.x,p.y,half.z)
		var outward := Vector3((p.x+q.x)*0.5,(p.y+q.y)*0.5,0)
		_solid_triangle(output,source,a,b,c,outward,color,units,offset,stride)
		_solid_triangle(output,source,a,c,d,outward,color,units,offset,stride)


static func _neck_ring(output: Dictionary, vertices: Array[Dictionary], center: Vector3, radius: Vector2, thickness: float, color: Color, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	var path := PackedVector3Array()
	var segments := 10 if helper else 14
	for index in segments+1:
		var angle := TAU*float(index)/float(segments)
		path.append(center+Vector3(cos(angle)*radius.x,0,sin(angle)*radius.y))
	_accessory_tube(output,vertices,path,thickness,color,units,offset,stride,4,true)


static func _accessory_tube(output: Dictionary, vertices: Array[Dictionary], path: PackedVector3Array, radius: float, color: Color, units: float, offset: Vector3, stride: int, sides: int = 5, closed: bool = false, anchor: Vector3 = Vector3.INF) -> void:
	var center := Vector3.ZERO
	for point: Vector3 in path: center += point
	center /= float(path.size())
	var source := _nearest(vertices,center if anchor == Vector3.INF else anchor)
	var rings: Array[PackedVector3Array] = []
	for index in path.size():
		var before: Vector3 = path[index-1] if index > 0 else (path[-2] if closed else path[0])
		var after: Vector3 = path[index+1] if index < path.size()-1 else (path[1] if closed else path[-1])
		var tangent := (after-before).normalized()
		var reference := Vector3.RIGHT if absf(tangent.dot(Vector3.UP)) > 0.9 else Vector3.UP
		var right := tangent.cross(reference).normalized()
		var up := right.cross(tangent).normalized()
		var ring := PackedVector3Array()
		for side in sides:
			var angle := TAU*float(side)/float(sides)
			ring.append(path[index]+(right*cos(angle)+up*sin(angle))*radius)
		rings.append(ring)
	for segment in path.size()-1:
		for side in sides:
			var next := (side+1)%sides
			var a := rings[segment][side]
			var b := rings[segment+1][side]
			var c := rings[segment+1][next]
			var d := rings[segment][next]
			var outward := (a+d)*0.5-path[segment]
			_solid_triangle(output,source,a,b,c,outward,color,units,offset,stride)
			_solid_triangle(output,source,a,c,d,outward,color,units,offset,stride)
	if not closed:
		for end in [0,path.size()-1]:
			var outward := path[0]-path[1] if end == 0 else path[-1]-path[-2]
			for side in sides: _solid_triangle(output,source,path[end],rings[end][side],rings[end][(side+1)%sides],outward,color,units,offset,stride)


static func _capsule_accessory(output: Dictionary, vertices: Array[Dictionary], center: Vector3, axis: Vector3, length: float, radius: float, color: Color, units: float, offset: Vector3, stride: int, sides: int = 8) -> void:
	var source := _nearest(vertices,center)
	var reference := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var right := axis.cross(reference).normalized()
	var up := right.cross(axis).normalized()
	var rings: Array[PackedVector3Array] = []
	for section in 4:
		var along: float = [-0.5,-0.35,0.35,0.5][section]*length
		var width := radius*(0.45 if section in [0,3] else 1.0)
		var ring := PackedVector3Array()
		for side in sides:
			var angle := TAU*float(side)/float(sides)
			ring.append(center+axis*along+(right*cos(angle)+up*sin(angle))*width)
		rings.append(ring)
	for section in 3:
		for side in sides:
			var next := (side+1)%sides
			var a := rings[section][side]
			var b := rings[section+1][side]
			var c := rings[section+1][next]
			var d := rings[section][next]
			var outward := ((a+b+c+d)*0.25-center)
			_solid_triangle(output,source,a,b,c,outward,color,units,offset,stride)
			_solid_triangle(output,source,a,c,d,outward,color,units,offset,stride)
	for section in [0,3]:
		var sign_value := -1.0 if section == 0 else 1.0
		for side in sides: _solid_triangle(output,source,center+axis*length*0.5*sign_value,rings[section][side],rings[section][(side+1)%sides],axis*sign_value,color,units,offset,stride)


static func _mythic_details(output: Dictionary, vertices: Array[Dictionary], outfit: String, units: float, offset: Vector3, stride: int, helper: bool) -> void:
	var shift := Vector3(0,-0.085 if helper else 0.0,0)
	var chest_anchor := Vector3(0,1.34,-0.19)+shift
	var back_anchor := Vector3(0,1.34,0.18)+shift
	var gold := Color("d6a34b")
	var ivory := Color("e8dfbf")
	match outfit:
		"phoenix":
			# Layered solid feather blades sweep behind the arms. All feathers
			# share a torso anchor, so their tips never bind to the head or hands.
			for side in [-1.0,1.0]:
				for index in 4:
					var base := Vector3(side*(0.20+float(index)*0.025),1.43-float(index)*0.035,0.28+float(index)*0.025)+shift
					var tip := Vector3(side*[0.83,0.89,0.86,0.75][index],[1.96,1.79,1.61,1.43][index],0.37+float(index)*0.035)+shift
					_blade(output,vertices,base,tip,0.105,Vector3.FORWARD,gold,0.035,back_anchor,units,offset,stride)
					_blade(output,vertices,base+Vector3(0,0,-0.025),tip.lerp(base,0.13)+Vector3(0,0,-0.025),0.063,Vector3.FORWARD,Color("b63f36") if index%2 == 0 else Color("e07135"),0.037,back_anchor,units,offset,stride)
				_blade(output,vertices,Vector3(side*0.12,1.20,0.25)+shift,Vector3(side*0.34,0.80,0.40)+shift,0.10,Vector3.BACK,Color("922d3b"),0.028,back_anchor,units,offset,stride)
			var plate := PackedVector3Array([Vector3(-0.25,1.51,-0.245),Vector3(0,1.57,-0.245),Vector3(0.25,1.51,-0.245),Vector3(0.24,1.25,-0.245),Vector3(0,1.07,-0.245),Vector3(-0.24,1.25,-0.245)])
			_shift_points(plate,shift)
			_faceted_plate(output,vertices,plate,Vector3.FORWARD,0.052,gold,chest_anchor,units,offset,stride)
			for side in [-1.0,1.0]:
				_blade(output,vertices,Vector3(side*0.02,1.14,-0.31)+shift,Vector3(side*0.21,1.48,-0.28)+shift,0.075,Vector3.FORWARD,Color("9e3341"),0.024,chest_anchor,units,offset,stride)
			_gem(output,vertices,Vector3(0,1.35,-0.335)+shift,Vector3(0.082,0.118,0.070),Color("ffc06a"),chest_anchor,units,offset,stride)
		"storm":
			var steel := Color("90adba")
			var navy := Color("344c66")
			var cyan := Color("5ed6d0")
			var plate := PackedVector3Array([Vector3(-0.27,1.50,-0.25),Vector3(0,1.56,-0.25),Vector3(0.27,1.50,-0.25),Vector3(0.25,1.17,-0.25),Vector3(0,1.08,-0.25),Vector3(-0.25,1.17,-0.25)])
			_shift_points(plate,shift)
			_faceted_plate(output,vertices,plate,Vector3.FORWARD,0.075,steel,chest_anchor,units,offset,stride)
			var rune := PackedVector2Array([Vector2(-0.005,1.50),Vector2(0.09,1.50),Vector2(0.025,1.36),Vector2(0.085,1.36),Vector2(-0.075,1.16),Vector2(-0.015,1.33),Vector2(-0.075,1.33)])
			_prism_xy(output,vertices,rune,Vector3(0,shift.y,-0.342),0.015,cyan,chest_anchor,units,offset,stride)
			var crest := PackedVector2Array([Vector2(0.33,1.97),Vector2(0.09,1.60),Vector2(0.24,1.60),Vector2(-0.10,1.21),Vector2(0.02,1.50),Vector2(-0.17,1.50)])
			_prism_xy(output,vertices,crest,Vector3(0,shift.y,0.38),0.09,steel,back_anchor,units,offset,stride)
			var inset := PackedVector2Array()
			for point: Vector2 in crest: inset.append(Vector2(0.06,1.57)+(point-Vector2(0.06,1.57))*0.72)
			_prism_xy(output,vertices,inset,Vector3(0,shift.y,0.438),0.025,cyan,back_anchor,units,offset,stride)
			_block(output,vertices,Vector3(0,1.25,0.25)+shift,Vector3(0.32,0.36,0.12),navy,units,offset,stride)
			for side in [-1.0,1.0]:
				_blade(output,vertices,Vector3(side*0.12,1.11,-0.28)+shift,Vector3(side*0.27,0.90,-0.25)+shift,0.075,Vector3.FORWARD,steel,0.025,Vector3(side*0.16,1.01,-0.18)+shift,units,offset,stride)
		"void":
			var ink := Color("302238")
			var plum := Color("63436f")
			var amethyst := Color("ad78d6")
			for tier in 3:
				var y := 1.49-float(tier)*0.14
				var width := 0.32-float(tier)*0.025
				var plate := PackedVector3Array([Vector3(-width,y,-0.25-float(tier)*0.01),Vector3(0,y+0.08,-0.25-float(tier)*0.01),Vector3(width,y,-0.25-float(tier)*0.01),Vector3(width*0.75,y-0.11,-0.25-float(tier)*0.01),Vector3(0,y-0.22,-0.25-float(tier)*0.01),Vector3(-width*0.75,y-0.11,-0.25-float(tier)*0.01)])
				_shift_points(plate,shift)
				_faceted_plate(output,vertices,plate,Vector3.FORWARD,0.040,plum if tier%2 == 0 else ink,chest_anchor,units,offset,stride)
			for side in [-1.0,1.0]:
				for tier in 3:
					var base := Vector3(side*(0.14+float(tier)*0.09),1.43,0.26+float(tier)*0.02)+shift
					var tip := Vector3(side*(0.28+float(tier)*0.26),1.99-float(tier)*0.10,0.35+float(tier)*0.035)+shift
					_blade(output,vertices,base,tip,0.095,Vector3.FORWARD,ink,0.045,back_anchor,units,offset,stride)
					_blade(output,vertices,base+Vector3(0,0,-0.025),tip.lerp(base,0.16)+Vector3(0,0,-0.025),0.043,Vector3.FORWARD,plum,0.040,back_anchor,units,offset,stride)
			_neck_ring(output,vertices,Vector3(0,1.60,0)+shift,Vector2(0.28,0.24),0.032,ink,units,offset,stride,helper)
			_gem(output,vertices,Vector3(0,1.35,-0.35)+shift,Vector3(0.105,0.15,0.085),amethyst,chest_anchor,units,offset,stride)
			for side in [-1.0,1.0]:
				_panel(output,vertices,PackedVector2Array([Vector2(side*0.03,1.03),Vector2(side*0.26,1.01),Vector2(side*0.28,0.65),Vector2(side*0.08,0.72)]),plum,units,offset,stride,0.05,helper)
		"verdant":
			var bark := Color("795235")
			var leaf := Color("68964d")
			var moss := Color("354d37")
			for side in [-1.0,1.0]:
				var reach := 1.0 if side < 0.0 else 0.77
				var branch := PackedVector3Array([Vector3(side*0.16,1.13,0.26),Vector3(side*0.34,1.42,0.30),Vector3(side*0.57*reach,1.65,0.34),Vector3(side*0.85*reach,1.83,0.39)])
				_shift_points(branch,shift)
				_accessory_tube(output,vertices,branch,0.052,bark,units,offset,stride,5,false,back_anchor)
				var fork := PackedVector3Array([branch[1],Vector3(side*0.38*reach,1.76,0.34)+shift,Vector3(side*0.48*reach,1.96,0.38)+shift])
				_accessory_tube(output,vertices,fork,0.030,bark,units,offset,stride,5,false,back_anchor)
				for index in 3:
					var base := branch[mini(index+1,3)]
					var tip := base+Vector3(side*(0.18 if index%2 == 0 else -0.11),0.19+float(index)*0.015,0.025)
					tip.x = clampf(tip.x,-0.88,0.88)
					_blade(output,vertices,base,tip,0.085 if index == 2 else 0.105,Vector3.FORWARD,leaf if index%2 == 0 else Color("8ca453"),0.030,back_anchor,units,offset,stride)
				var vine := PackedVector3Array([Vector3(side*0.24,1.47,-0.22),Vector3(side*0.22,1.31,-0.28),Vector3(side*0.12,1.16,-0.29),Vector3(side*0.18,1.00,-0.23)])
				_shift_points(vine,shift)
				_accessory_tube(output,vertices,vine,0.022,moss,units,offset,stride,5,false,chest_anchor)
			for x in [-0.20,-0.07,0.07,0.20]:
				_blade(output,vertices,Vector3(x*0.85,1.07,-0.25)+shift,Vector3(x,1.51,-0.24)+shift,0.080,Vector3.FORWARD,Color("926b44") if absf(x) > 0.1 else bark,0.046,chest_anchor,units,offset,stride)
			_gem(output,vertices,Vector3(0,1.34,-0.34)+shift,Vector3(0.085,0.115,0.075),Color("83d1a0"),chest_anchor,units,offset,stride)
		"astral":
			var navy := Color("2d3c5b")
			var blue := Color("7fc3e2")
			# Three intersecting solid bands form a true armillary. The tilted
			# rings stay behind the torso instead of crossing the tool area.
			var segments := 16 if helper else 20
			for ring_index in 3:
				var path := PackedVector3Array()
				for index in segments+1:
					var angle := TAU*float(index)/float(segments)
					var point := Vector3(cos(angle)*0.76,sin(angle)*0.69,0)
					if ring_index == 1: point = point.rotated(Vector3.UP,0.35)
					if ring_index == 2: point = point.rotated(Vector3.RIGHT,-0.35)
					path.append(Vector3(0,1.23,0.55 if ring_index > 0 else 0.40)+point+shift)
				_accessory_tube(output,vertices,path,0.022 if ring_index > 0 else 0.030,gold,units,offset,stride,4,true,back_anchor)
			_block(output,vertices,Vector3(0,1.25,0.27)+shift,Vector3(0.25,0.43,0.17),navy,units,offset,stride)
			for side in [-1.0,1.0]:
				_gem(output,vertices,Vector3(side*0.76,1.23,0.40)+shift,Vector3(0.065,0.085,0.040),blue,back_anchor,units,offset,stride)
				_panel(output,vertices,PackedVector2Array([Vector2(side*0.035,1.54),Vector2(side*0.25,1.48),Vector2(side*0.28,1.03),Vector2(side*0.065,1.08)]),ivory,units,offset,stride,0.045,helper)
				_panel(output,vertices,PackedVector2Array([Vector2(side*0.055,1.05),Vector2(side*0.27,1.03),Vector2(side*0.29,0.62),Vector2(side*0.09,0.69)]),ivory,units,offset,stride,0.055,helper)
				_rect_panel(output,vertices,Vector2(side*0.055,1.30),Vector2(0.025,0.39),gold,units,offset,stride,0.065,helper)
			_gem(output,vertices,Vector3(0,1.34,-0.33)+shift,Vector3(0.075,0.105,0.075),blue,chest_anchor,units,offset,stride)
			_star(output,vertices,Vector3(0,1.02,-0.28)+shift,0.09,gold,chest_anchor,units,offset,stride)


static func _mythic_limb_details(output: Dictionary, vertices: Array[Dictionary], outfit: String, units: float, offset: Vector3, stride: int, helper: bool, part: String) -> void:
	for side in [-1.0,1.0]:
		var side_name := "Left" if side < 0.0 else "Right"
		if not part.is_empty() and part != side_name+"Arm": continue
		var shift := Vector3(-side*0.10,-0.035,0) if helper else Vector3.ZERO
		var anchor := Vector3(side*0.43,1.44,0)+shift
		match outfit:
			"phoenix":
				for index in 3:
					var base := Vector3(side*(0.36+float(index)*0.035),1.43,-0.04+float(index)*0.08)+shift
					var tip := Vector3(side*(0.74+float(index)*0.035),1.65-float(index)*0.06,0.01+float(index)*0.08)+shift
					_blade(output,vertices,base,tip,0.085,Vector3(0,0.55,-1).normalized(),Color("d6a34b") if index%2 == 0 else Color("c65335"),0.045,anchor,units,offset,stride)
			"storm":
				var outline := PackedVector3Array([Vector3(side*0.30,1.52,-0.15),Vector3(side*0.49,1.65,-0.19),Vector3(side*0.81,1.57,-0.12),Vector3(side*0.78,1.47,0.17),Vector3(side*0.48,1.49,0.22),Vector3(side*0.31,1.50,0.12)])
				_shift_points(outline,shift)
				_faceted_plate(output,vertices,outline,Vector3(0,0.9,-0.2).normalized(),0.070,Color("91acb9"),anchor,units,offset,stride)
				var inset := PackedVector3Array()
				var center := Vector3(side*0.52,1.54,0)+shift
				for point: Vector3 in outline: inset.append(center+(point-center)*0.72+Vector3(0,0.043,0))
				_faceted_plate(output,vertices,inset,Vector3.UP,0.045,Color("3c5872"),anchor,units,offset,stride)
				_blade(output,vertices,Vector3(side*0.43,1.63,-0.16)+shift,Vector3(side*0.69,1.61,-0.09)+shift,0.019,Vector3(0,0.7,-0.7),Color("5ed6d0"),0.012,anchor,units,offset,stride)
			"void":
				for tier in 2:
					_blade(output,vertices,Vector3(side*0.32,1.47-float(tier)*0.07,-0.025)+shift,Vector3(side*(0.77-float(tier)*0.03),1.64-float(tier)*0.15,0.02)+shift,0.145-float(tier)*0.025,Vector3(0,0.5,-1).normalized(),Color("39253f") if tier == 0 else Color("795583"),0.045,anchor,units,offset,stride)
			"verdant":
				var count := 3 if side < 0.0 else 2
				for index in count:
					var base := Vector3(side*0.34,1.44,-0.06+float(index)*0.11)+shift
					var tip := Vector3(side*(0.78 if side < 0.0 else 0.66),1.68-float(index)*0.075,-0.02+float(index)*0.10)+shift
					_blade(output,vertices,base,tip,0.13 if side < 0.0 else 0.10,Vector3(0,0.6,-1).normalized(),Color("6e9a4c") if index%2 == 0 else Color("9aa559"),0.045,anchor,units,offset,stride)
			"astral":
				for tier in 2:
					_blade(output,vertices,Vector3(side*0.31,1.47,-0.03)+shift,Vector3(side*(0.64-float(tier)*0.04),1.48-float(tier)*0.12,0.04)+shift,0.12,Vector3(0,0.6,-1).normalized(),Color("d7a654") if tier == 0 else Color("e8dfbf"),0.045,anchor,units,offset,stride)
				_star(output,vertices,Vector3(side*0.50,1.55,-0.12)+shift,0.065,Color("e8dfbf"),anchor,units,offset,stride)


static func _shift_points(points: PackedVector3Array, shift: Vector3) -> void:
	for index in points.size(): points[index] += shift


static func _blade(output: Dictionary, vertices: Array[Dictionary], base: Vector3, tip: Vector3, width: float, normal: Vector3, color: Color, ridge: float, anchor: Vector3, units: float, offset: Vector3, stride: int) -> void:
	var axis := tip-base
	var across := axis.normalized().cross(normal).normalized()*width
	var outline := PackedVector3Array([base,base+axis*0.28+across,base+axis*0.70+across*0.56,tip,base+axis*0.70-across*0.56,base+axis*0.28-across])
	_faceted_plate(output,vertices,outline,normal.normalized(),ridge,color,anchor,units,offset,stride)


static func _faceted_plate(output: Dictionary, vertices: Array[Dictionary], outline: PackedVector3Array, normal: Vector3, ridge: float, color: Color, anchor: Vector3, units: float, offset: Vector3, stride: int) -> void:
	var center := Vector3.ZERO
	for point: Vector3 in outline: center += point
	center /= float(outline.size())
	var source := _nearest(vertices,anchor)
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index+1)%outline.size()]
		var shade := color.lightened(0.07) if index%3 == 0 else (color.darkened(0.06) if index%3 == 1 else color)
		_solid_triangle(output,source,center+normal*ridge,a+normal*0.012,b+normal*0.012,normal,shade,units,offset,stride)
		_solid_triangle(output,source,center-normal*0.018,a-normal*0.012,b-normal*0.012,-normal,color.darkened(0.10),units,offset,stride)
		var outward := (a+b)*0.5-center
		_solid_triangle(output,source,a+normal*0.012,a-normal*0.012,b-normal*0.012,outward,color,units,offset,stride)
		_solid_triangle(output,source,a+normal*0.012,b-normal*0.012,b+normal*0.012,outward,color,units,offset,stride)


static func _gem(output: Dictionary, vertices: Array[Dictionary], center: Vector3, size: Vector3, color: Color, anchor: Vector3, units: float, offset: Vector3, stride: int) -> void:
	var source := _nearest(vertices,anchor)
	var ring := PackedVector3Array()
	for index in 6:
		var angle := TAU*float(index)/6.0
		ring.append(center+Vector3(sin(angle)*size.x,cos(angle)*size.y,0))
	for index in 6:
		var a := ring[index]
		var b := ring[(index+1)%6]
		_solid_triangle(output,source,center+Vector3.FORWARD*size.z,a,b,Vector3.FORWARD,color.lightened(0.17) if index%2 == 0 else color,units,offset,stride)
		_solid_triangle(output,source,center+Vector3.BACK*size.z*0.55,a,b,Vector3.BACK,color.darkened(0.12),units,offset,stride)


static func _prism_xy(output: Dictionary, vertices: Array[Dictionary], outline: PackedVector2Array, translation: Vector3, depth: float, color: Color, anchor: Vector3, units: float, offset: Vector3, stride: int) -> void:
	var area := 0.0
	for index in outline.size(): area += outline[index].cross(outline[(index+1)%outline.size()])
	if area < 0.0: outline.reverse()
	var triangles := Geometry2D.triangulate_polygon(outline)
	var source := _nearest(vertices,anchor)
	for sign_value in [-1.0,1.0]:
		for index in int(triangles.size()/3):
			var points := PackedVector3Array()
			for corner in 3:
				var p := outline[triangles[index*3+corner]]
				points.append(translation+Vector3(p.x,p.y,depth*0.5*sign_value))
			_solid_triangle(output,source,points[0],points[1],points[2],Vector3(0,0,sign_value),color,units,offset,stride)
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index+1)%outline.size()]
		var normal := Vector3(b.y-a.y,a.x-b.x,0).normalized()
		var points := [translation+Vector3(a.x,a.y,-depth*0.5),translation+Vector3(b.x,b.y,-depth*0.5),translation+Vector3(b.x,b.y,depth*0.5),translation+Vector3(a.x,a.y,depth*0.5)]
		_solid_triangle(output,source,points[0],points[1],points[2],normal,color.darkened(0.12),units,offset,stride)
		_solid_triangle(output,source,points[0],points[2],points[3],normal,color.darkened(0.12),units,offset,stride)


static func _star(output: Dictionary, vertices: Array[Dictionary], center: Vector3, radius: float, color: Color, anchor: Vector3, units: float, offset: Vector3, stride: int) -> void:
	var outline := PackedVector2Array()
	for index in 10:
		var angle := -PI*0.5+TAU*float(index)/10.0
		var length := radius if index%2 == 0 else radius*0.43
		outline.append(Vector2(cos(angle),sin(angle))*length)
	_prism_xy(output,vertices,outline,center,0.025,color,anchor,units,offset,stride)
