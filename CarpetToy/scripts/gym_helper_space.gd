extends RefCounted
## Small, authored collision footprint for the gym's floor tumble.
## Bounds are physical planes, before the tumble adds its own body radius.
## Obstacle vectors contain (local X, local Z, physical radius).

const Tumble = preload("res://scripts/gym_helper_tumble.gd")
const FALLBACK_BOUNDS := Rect2(-1.890, -2.2725, 3.780, 4.8825)
const CAMERA_CLEARANCE := AABB(Vector3(-2.10, -0.03, -2.48), Vector3(4.20, 0.73, 5.30))
const MAX_OBSTACLES := 16
const BIN_RADIUS := 0.265
const RAIL_INNER_X := 2.10
const RAIL_HALF_LENGTH := 1.75
const SILL_FRONT_Z := -2.525
const SILL_HALF_WIDTH := 1.72
const FLOOR_FRONT_Z := 2.90
const FLOOR_HALF_WIDTH := 2.25
const POT_X := 1.94
const POT_Z := 2.42
const WALK_RADIUS := Tumble.COLLISION_RADIUS
const ROUTE_SAMPLES := 8


static func describe(room: Node3D, debris: Node3D, bin_position: Vector3) -> Dictionary:
	var bounds := _fallback_in_local(debris)
	var obstacles := PackedVector3Array()
	if bin_position.is_finite():
		obstacles.append(Vector3(bin_position.x, bin_position.z, BIN_RADIUS))
	if not is_instance_valid(room):
		return {"bounds": bounds, "obstacles": obstacles}
	var rails := _feature_transform(room, "Railings", debris)
	var window := _feature_transform(room, "Window", debris)
	var floor := _feature_transform(room, "Floor", debris)
	# Use the most inward point on each edge. Small layout rotations therefore
	# shrink the rectangular interior instead of letting a roll cross a rail.
	var left_a := rails * Vector3(-RAIL_INNER_X, 0.0, -RAIL_HALF_LENGTH)
	var left_b := rails * Vector3(-RAIL_INNER_X, 0.0, RAIL_HALF_LENGTH)
	var right_a := rails * Vector3(RAIL_INNER_X, 0.0, -RAIL_HALF_LENGTH)
	var right_b := rails * Vector3(RAIL_INNER_X, 0.0, RAIL_HALF_LENGTH)
	var back_a := window * Vector3(-SILL_HALF_WIDTH, 0.0, SILL_FRONT_Z)
	var back_b := window * Vector3(SILL_HALF_WIDTH, 0.0, SILL_FRONT_Z)
	var front_a := floor * Vector3(-FLOOR_HALF_WIDTH, 0.0, FLOOR_FRONT_Z)
	var front_b := floor * Vector3(FLOOR_HALF_WIDTH, 0.0, FLOOR_FRONT_Z)
	var low := Vector2(maxf(left_a.x, left_b.x), maxf(back_a.z, back_b.z))
	var high := Vector2(minf(right_a.x, right_b.x), minf(front_a.z, front_b.z))
	if low.is_finite() and high.is_finite() and high.x - low.x > 0.4 and high.y - low.y > 0.4:
		bounds = Rect2(low, high - low)
	var plants := room.get_node_or_null("Plants") as Node3D
	if is_instance_valid(plants) and plants.visible:
		var tier := _visible_plant_tier(plants)
		var transform := _feature_transform(room, "Plants", debris)
		var radius := (0.145 + float(tier) * 0.018) * 1.28 * _horizontal_scale(transform.basis)
		for side in [-1.0, 1.0]:
			for end in [-1.0, 1.0]:
				var center := transform * Vector3(side * POT_X, 0.0, end * POT_Z)
				if center.is_finite() and is_finite(radius) and radius > 0.0 and obstacles.size() < MAX_OBSTACLES:
					obstacles.append(Vector3(center.x, center.z, radius))
	return {"bounds": bounds, "obstacles": obstacles}


static func _feature_transform(room: Node3D, category: String, debris: Node3D) -> Transform3D:
	var feature := room.get_node_or_null(category) as Node3D
	var world := feature.global_transform if is_instance_valid(feature) else room.global_transform
	return debris.global_transform.affine_inverse() * world if is_instance_valid(debris) else world


static func return_path(origin: Vector3, target: Vector3, space: Dictionary) -> PackedVector3Array:
	var bounds: Rect2 = (space.get("bounds", FALLBACK_BOUNDS) as Rect2).grow(-WALK_RADIUS)
	var obstacles: PackedVector3Array = space.get("obstacles", PackedVector3Array())
	var circles := PackedVector3Array()
	for index in mini(obstacles.size(), MAX_OBSTACLES):
		var circle := obstacles[index]
		if circle.is_finite() and circle.z > 0.0:
			circles.append(Vector3(circle.x, circle.y, circle.z + WALK_RADIUS))
	var points := PackedVector2Array([Vector2(origin.x, origin.z), Vector2(target.x, target.z)])
	if _route_segment_clear(points[0], points[1], circles):
		return PackedVector3Array([target])
	# A tiny visibility graph is built once after recovery, never each frame.
	# Eight points around each prop give a finite route on either side. Their
	# extra radius also keeps the chords between neighboring points clear.
	for circle in circles:
		var center := Vector2(circle.x, circle.y)
		var radius := (circle.z + 0.012) / cos(PI / float(ROUTE_SAMPLES))
		for index in ROUTE_SAMPLES:
			var angle := TAU * float(index) / float(ROUTE_SAMPLES)
			var point := center + Vector2(cos(angle), sin(angle)) * radius
			if bounds.has_point(point) and _route_point_clear(point, circles): points.append(point)
		# Work stances can sit inside the bin's broad circle at any angle.
		# Dedicated radial exits/approaches avoid depending on ring quantization.
		for endpoint in [points[0], points[1]]:
			var radial: Vector2 = endpoint - center
			if radial.length_squared() < 0.000001: continue
			var point := center + radial.normalized() * radius
			if bounds.has_point(point) and _route_point_clear(point, circles): points.append(point)
	var costs := PackedFloat32Array()
	costs.resize(points.size())
	costs.fill(INF)
	costs[0] = 0.0
	var previous := PackedInt32Array()
	previous.resize(points.size())
	previous.fill(-1)
	var visited := PackedByteArray()
	visited.resize(points.size())
	for _step in points.size():
		var current := -1
		var nearest := INF
		for index in points.size():
			if visited[index] == 0 and costs[index] < nearest:
				current = index
				nearest = costs[index]
		if current < 0 or current == 1: break
		visited[current] = 1
		for index in points.size():
			if visited[index] != 0 or index == current: continue
			var cost := nearest + points[current].distance_to(points[index])
			if cost >= costs[index] or not _route_segment_clear(points[current], points[index], circles): continue
			costs[index] = cost
			previous[index] = current
	var result := PackedVector3Array()
	if previous[1] < 0: return result
	var cursor := 1
	while cursor > 0:
		result.append(Vector3(points[cursor].x, target.y, points[cursor].y))
		cursor = previous[cursor]
	result.reverse()
	return result


static func _route_point_clear(point: Vector2, circles: PackedVector3Array) -> bool:
	for circle in circles:
		if point.distance_squared_to(Vector2(circle.x, circle.y)) < circle.z * circle.z: return false
	return true


static func _route_segment_clear(from: Vector2, to: Vector2, circles: PackedVector3Array) -> bool:
	for circle in circles:
		var center := Vector2(circle.x, circle.y)
		var closest := Geometry2D.get_closest_point_to_segment(center, from, to)
		var minimum := minf(circle.z * circle.z, minf(from.distance_squared_to(center), to.distance_squared_to(center)))
		# An authored work stance may overlap the bin's conservative circle.
		# Permit its outward departure or final approach, but never a shortcut
		# through the center to the opposite side of the prop.
		if closest.distance_squared_to(center) + 0.000001 < minimum: return false
	return true


static func _visible_plant_tier(plants: Node3D) -> int:
	# During a visual transition, use the larger currently visible pot.
	var level := 0
	for index in range(4):
		var tier := plants.get_node_or_null("Tier%d" % index) as Node3D
		if is_instance_valid(tier) and tier.visible: level = index
	return level


static func _horizontal_scale(basis: Basis) -> float:
	# Largest stretch of the projected X/Z basis, including a scaled/rotated
	# layout. This encloses an elliptical transformed pot in one small circle.
	var x := Vector2(basis.x.x, basis.x.z)
	var z := Vector2(basis.z.x, basis.z.z)
	var xx := x.length_squared()
	var zz := z.length_squared()
	var xz := x.dot(z)
	return sqrt(maxf(0.0, 0.5 * (xx + zz + sqrt((xx - zz) * (xx - zz) + 4.0 * xz * xz))))


static func _fallback_in_local(debris: Node3D) -> Rect2:
	if not is_instance_valid(debris): return FALLBACK_BOUNDS
	var to_local := debris.global_transform.affine_inverse()
	var result := Rect2()
	var first := true
	for x in [FALLBACK_BOUNDS.position.x, FALLBACK_BOUNDS.end.x]:
		for z in [FALLBACK_BOUNDS.position.y, FALLBACK_BOUNDS.end.y]:
			var local := to_local * Vector3(x, 0.0, z)
			var point := Vector2(local.x, local.z)
			if first:
				result = Rect2(point, Vector2.ZERO)
				first = false
			else:
				result = result.expand(point)
	return result
