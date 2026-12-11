extends RefCounted
## Seeded, filled mud masks. Build on exercise reset, never during a frame.
## Noise modulates a broad radial density field inside disjoint Voronoi cells.
## A calibrated threshold controls the actual polygon-union area. Each contour
## remains one filled patch: no holes, disconnected crumbs, or authored motifs.

const DEFAULT_BOUNDS := Rect2(-0.90, -1.42, 1.8, 2.84)
const MAX_PATCHES := 18
const CONTOUR_SAMPLES := 32
const RADIAL_SAMPLES := 24
const HEIGHT_RINGS := [0.22, 0.48, 0.74, 1.0]
const MIN_COVERAGE := 0.08
const MAX_COVERAGE := 0.82
static var _material: StandardMaterial3D


static func generate(seed_value: int, coverage: float, count: int = 18, bounds: Rect2 = DEFAULT_BOUNDS) -> Dictionary:
	var requested := clampf(coverage, MIN_COVERAGE, MAX_COVERAGE)
	var patch_count := clampi(count, 1, MAX_PATCHES)
	var safe_bounds := bounds.abs()
	if safe_bounds.size.x < 0.1 or safe_bounds.size.y < 0.1: safe_bounds = DEFAULT_BOUNDS
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.65
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.42
	noise.fractal_lacunarity = 1.9
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sites := _make_sites(rng, patch_count, safe_bounds)
	var masks: Array[Dictionary] = []
	for index in patch_count:
		masks.append(_sample_mask(index, sites, safe_bounds, noise))
	# All noise evaluations are cached above. Threshold search only interpolates
	# the bounded samples and measures their non-overlapping contour polygons.
	var low := -5.0
	var high := 2.0
	var threshold := 0.0
	# Even sparse coverage keeps every logical source visibly substantial.
	# This floor scales with the requested area, avoiding tiny crumb islands.
	var minimum_fraction := sqrt(requested) * 0.68
	var polygons: Array[PackedVector2Array] = []
	for iteration in 18:
		threshold = (low + high) * 0.5
		polygons = _contours(masks, threshold, minimum_fraction)
		var filled_area := 0.0
		for polygon: PackedVector2Array in polygons: filled_area += _area(polygon)
		if filled_area / safe_bounds.get_area() > requested:
			low = threshold
		else:
			high = threshold
	threshold = (low + high) * 0.5
	polygons = _contours(masks, threshold, minimum_fraction)
	var patches: Array[Dictionary] = []
	var occupied_area := 0.0
	var triangles := 0
	for index in patch_count:
		var center: Vector2 = sites[index]
		var footprint := polygons[index]
		var area := _area(footprint)
		var patch_mesh := _build_mesh(center, footprint, noise)
		var work_points := PackedVector3Array([Vector3.ZERO])
		for point_index in 7:
			var edge_index := (point_index * CONTOUR_SAMPLES / 7 + index * 3) % CONTOUR_SAMPLES
			var point := footprint[edge_index] * (0.56 if point_index % 2 == 0 else 0.68)
			work_points.append(Vector3(point.x, 0.0, point.y))
		var footprint_bounds := Rect2(footprint[0], Vector2.ZERO)
		var reach := 0.0
		for point: Vector2 in footprint:
			footprint_bounds = footprint_bounds.expand(point)
			reach = maxf(reach, point.length())
		patches.append({"position": Vector3(center.x, 0, center.y), "mesh": patch_mesh,
			"dimensions": patch_mesh.get_aabb().size, "footprint": footprint,
			"footprint_bounds": footprint_bounds, "area": area,
			"work_points": work_points, "work_radius": 0.16, "max_radius": reach})
		occupied_area += area
		triangles += int(patch_mesh.surface_get_array_index_len(0) / 3)
	return {"patches": patches, "requested_coverage": requested,
		"actual_coverage": occupied_area / safe_bounds.get_area(),
		"occupied_area": occupied_area, "bounds": safe_bounds, "seed": seed_value,
		"threshold": threshold, "triangle_count": triangles,
		"noise_samples": patch_count * CONTOUR_SAMPLES * (RADIAL_SAMPLES + 1)}


static func _make_sites(rng: RandomNumberGenerator, count: int, bounds: Rect2) -> PackedVector2Array:
	var sites := PackedVector2Array()
	if count == 1:
		sites.append(bounds.get_center())
		return sites
	# Best-candidate spacing avoids both a visible grid and tiny crowded clumps.
	# Boundary distance keeps broad patches away from the edge of the carpet.
	for index in count:
		var best := bounds.get_center()
		var best_score := -1.0
		for candidate_index in 64:
			var candidate := bounds.position + Vector2(rng.randf_range(0.045, 0.955), rng.randf_range(0.045, 0.955)) * bounds.size
			var edge := minf(minf(candidate.x - bounds.position.x, bounds.end.x - candidate.x), minf(candidate.y - bounds.position.y, bounds.end.y - candidate.y))
			var score := edge * 2.0
			for site: Vector2 in sites: score = minf(score, candidate.distance_to(site))
			if score > best_score:
				best_score = score
				best = candidate
		sites.append(best)
	return sites


static func _sample_mask(index: int, sites: PackedVector2Array, bounds: Rect2, noise: FastNoiseLite) -> Dictionary:
	var center := sites[index]
	var caps := PackedFloat32Array()
	var cell_contour := PackedVector2Array()
	for angle_index in CONTOUR_SAMPLES:
		var angle := TAU * float(angle_index) / float(CONTOUR_SAMPLES)
		var direction := Vector2(cos(angle), sin(angle))
		var cap := 100.0
		if direction.x > 0.0001: cap = minf(cap, (bounds.end.x - center.x) / direction.x)
		elif direction.x < -0.0001: cap = minf(cap, (bounds.position.x - center.x) / direction.x)
		if direction.y > 0.0001: cap = minf(cap, (bounds.end.y - center.y) / direction.y)
		elif direction.y < -0.0001: cap = minf(cap, (bounds.position.y - center.y) / direction.y)
		for other_index in sites.size():
			if other_index == index: continue
			var offset := sites[other_index] - center
			var alignment := direction.dot(offset)
			if alignment > 0.00001: cap = minf(cap, offset.length_squared() / (2.0 * alignment))
		cap *= 0.975
		caps.append(cap)
		cell_contour.append(direction * cap)
	var base_radius := sqrt(_area(cell_contour) / PI)
	var eccentricity := 0.92 + 0.18 * noise.get_noise_2d(center.x + 19.3, center.y - 8.7)
	var orientation := noise.get_noise_2d(center.x - 5.6, center.y + 14.1) * PI
	var rays: Array[PackedFloat32Array] = []
	for angle_index in CONTOUR_SAMPLES:
		var angle := TAU * float(angle_index) / float(CONTOUR_SAMPLES)
		var direction := Vector2(cos(angle), sin(angle))
		var ellipse_radius := base_radius / sqrt(pow(cos(angle - orientation) / eccentricity, 2.0) + pow(sin(angle - orientation) * eccentricity, 2.0))
		var scores := PackedFloat32Array()
		var previous := INF
		for sample_index in RADIAL_SAMPLES + 1:
			var radius := caps[angle_index] * float(sample_index) / float(RADIAL_SAMPLES)
			var point := center + direction * radius
			var coherent := noise.get_noise_2d(point.x, point.y)
			var broad := noise.get_noise_2d(point.x * 0.47 + 31.7, point.y * 0.47 - 12.8)
			var score := 1.0 - pow(radius / maxf(ellipse_radius, 0.01), 2.0) + coherent * 0.58 + broad * 0.24
			# Enforce a filled center-to-edge mask. Noise cannot punch holes or
			# spawn disconnected specks as the coverage threshold changes.
			previous = minf(previous, score)
			scores.append(previous)
		rays.append(scores)
	return {"caps": caps, "rays": rays}


static func _contours(masks: Array[Dictionary], threshold: float, minimum_fraction: float) -> Array[PackedVector2Array]:
	var contours: Array[PackedVector2Array] = []
	for mask: Dictionary in masks:
		var caps: PackedFloat32Array = mask.caps
		var radii := PackedFloat32Array()
		for angle_index in CONTOUR_SAMPLES:
			var scores: PackedFloat32Array = mask.rays[angle_index]
			var fraction := 1.0
			for sample_index in RADIAL_SAMPLES:
				if scores[sample_index + 1] <= threshold:
					var interpolation := clampf((scores[sample_index] - threshold) / maxf(scores[sample_index] - scores[sample_index + 1], 0.000001), 0.0, 1.0)
					fraction = (float(sample_index) + interpolation) / float(RADIAL_SAMPLES)
					break
			radii.append(caps[angle_index] * maxf(fraction, minimum_fraction))
		# Two angular smoothing passes round shoulders without patterned lobes.
		# Reapply each Voronoi cap so different logical patches never overlap.
		for iteration in 2:
			var rounded := PackedFloat32Array()
			for angle_index in CONTOUR_SAMPLES:
				var blended := (radii[(angle_index + CONTOUR_SAMPLES - 1) % CONTOUR_SAMPLES] + radii[angle_index] * 2.0 + radii[(angle_index + 1) % CONTOUR_SAMPLES]) * 0.25
				rounded.append(minf(blended, caps[angle_index]))
			radii = rounded
		var polygon := PackedVector2Array()
		for angle_index in CONTOUR_SAMPLES:
			var angle := TAU * float(angle_index) / float(CONTOUR_SAMPLES)
			polygon.append(Vector2(cos(angle), sin(angle)) * radii[angle_index])
		contours.append(polygon)
	return contours


static func _area(polygon: PackedVector2Array) -> float:
	var area := 0.0
	for index in polygon.size(): area += polygon[index].cross(polygon[(index + 1) % polygon.size()])
	return absf(area) * 0.5


static func _build_mesh(center: Vector2, footprint: PackedVector2Array, noise: FastNoiseLite) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(0)
	var center_vertex := _surface_point(center, Vector2.ZERO, 0.0, noise)
	var rings: Array[PackedVector3Array] = []
	for fraction: float in HEIGHT_RINGS:
		var ring := PackedVector3Array()
		for edge: Vector2 in footprint: ring.append(_surface_point(center, edge * fraction, fraction, noise))
		rings.append(ring)
	for index in CONTOUR_SAMPLES:
		var next := (index + 1) % CONTOUR_SAMPLES
		_triangle(surface, center_vertex, rings[0][index], rings[0][next], center, noise)
		for ring_index in rings.size() - 1:
			_triangle(surface, rings[ring_index][index], rings[ring_index + 1][index], rings[ring_index + 1][next], center, noise)
			_triangle(surface, rings[ring_index][index], rings[ring_index + 1][next], rings[ring_index][next], center, noise)
		var edge_a := rings[-1][index]
		var edge_b := rings[-1][next]
		var bottom_a := Vector3(edge_a.x, 0, edge_a.z)
		var bottom_b := Vector3(edge_b.x, 0, edge_b.z)
		_triangle(surface, edge_a, bottom_a, bottom_b, center, noise)
		_triangle(surface, edge_a, bottom_b, edge_b, center, noise)
	surface.index()
	surface.generate_normals()
	var result := surface.commit()
	result.resource_name = "SeededOrganicMud"
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.88
	result.surface_set_material(0, _material)
	return result


static func _surface_point(center: Vector2, local: Vector2, fraction: float, noise: FastNoiseLite) -> Vector3:
	var point := center + local
	var broad := noise.get_noise_2d(point.x * 1.7 + 7.4, point.y * 1.7 - 2.1)
	var small := noise.get_noise_2d(point.x * 3.3 - 16.0, point.y * 3.3 + 4.1)
	var dome := pow(maxf(0.0, 1.0 - fraction * fraction), 0.72)
	var height := 0.004 + dome * (0.064 + broad * 0.034 + small * 0.014)
	return Vector3(local.x, height, local.y)


static func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, center: Vector2, noise: FastNoiseLite) -> void:
	# Clockwise winding seen from above is Godot's front face convention.
	for vertex: Vector3 in [a, b, c]:
		var point := center + Vector2(vertex.x, vertex.z)
		var variation := noise.get_noise_2d(point.x * 2.4 + 18.5, point.y * 2.4 - 7.9) * 0.5 + 0.5
		var color := Color("68452f").lerp(Color("a4764d"), variation)
		surface.set_color(color.lightened(vertex.y * 0.45))
		surface.add_vertex(vertex)
