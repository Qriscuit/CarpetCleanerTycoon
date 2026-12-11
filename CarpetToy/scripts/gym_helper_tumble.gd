extends RefCounted
## Speed-driven floor nudges and tumbles, independent of work and the physics tree.
## The controller owns the clock and resumes the reserved task after recovery.

const FLOOR_Y := 0.072
const DEFAULT_BOUNDS := Rect2(-1.89, -2.2725, 3.78, 4.8825)
const VISUAL_SCALE := 1.18
const BODY_CENTER := Vector3(0.0, 0.155, 0.0) * VISUAL_SCALE
const BODY_RADIUS := 0.075 * VISUAL_SCALE
const BODY_HALF_SPAN := 0.080 * VISUAL_SCALE
const COLLISION_RADIUS := 0.17 * VISUAL_SCALE
const MAX_OBSTACLES := 16
const ROLL_TIME := 1.95
const NUDGE_TIME := 0.22
const MIN_LAUNCH_SPEED := 0.25
const MAX_LAUNCH_SPEED := 8.2
const LINEAR_DRAG := 0.95
const WALL_SPRING_THRESHOLD := 3.0
const WALL_SPRING_TIME := 0.10
const WALL_SPLAT_TIME := 0.18
const WALL_FALL_TIME := 0.34
const MIN_SPRING_SPEED := 4.8
const MAX_ROLL_TIME := 2.70
const PROP_RESTITUTION := 0.76
const RECOVERY_TIME := 0.42
const BOUND_AXES := [0, 2]
const PLANAR_AXES := [0, 1]

var active := false
var position := Vector3(0.0, FLOOR_Y, 0.0)
var floor_position := Vector3(0.0, FLOOR_Y, 0.0)
var rotation := Vector3.ZERO
var velocity := Vector3.ZERO
var phase := "idle"
var progress := 0.0
var recovery_progress := 0.0
var elapsed := 0.0
var bounce_count := 0
var wall_bounce_count := 0
var obstacle_bounce_count := 0
var path_distance := 0.0
var max_displacement := 0.0
var ground_lift := 0.0
var impact_strength := 0.0
var wall_normal := Vector3.ZERO
var wall_reaction_progress := 0.0
var last_wall_speed := 0.0
var spring_count := 0
var splat_count := 0
var space_bounds := DEFAULT_BOUNDS
var travel_bounds := DEFAULT_BOUNDS.grow(-COLLISION_RADIUS)

var _yaw := 0.0
var _orientation := Quaternion.IDENTITY
var _recovery_age := 0.0
var _recovery_from := Quaternion.IDENTITY
var _launch_origin := Vector3.ZERO
var _obstacles := PackedVector3Array()
var _ignored_obstacles := 0
var _impact_age := 1.0
var _roll_duration := NUDGE_TIME
var _wall_age := 0.0
var _wall_anchor := Vector3.ZERO
var _spring_speed := 0.0
var _wall_upright := Quaternion.IDENTITY
var _wall_fallen := Quaternion.IDENTITY


func configure_space(bounds: Rect2, obstacles: PackedVector3Array = PackedVector3Array()) -> void:
	var usable := bounds.abs()
	if not usable.position.is_finite() or not usable.size.is_finite() or usable.size.x < 1.0 or usable.size.y < 1.0:
		usable = DEFAULT_BOUNDS
	space_bounds = usable
	travel_bounds = usable.grow(-COLLISION_RADIUS)
	# Each circle is (local x, local z, physical radius). Configuration happens
	# before launch; frames reuse these records and never build physics nodes.
	_obstacles = obstacles.slice(0, mini(obstacles.size(), MAX_OBSTACLES))


func reset(origin: Vector3 = Vector3(0.0, FLOOR_Y, 0.0), yaw: float = 0.0) -> void:
	active = false
	phase = "idle"
	progress = 0.0
	recovery_progress = 0.0
	elapsed = 0.0
	bounce_count = 0
	wall_bounce_count = 0
	obstacle_bounce_count = 0
	path_distance = 0.0
	max_displacement = 0.0
	ground_lift = 0.0
	impact_strength = 0.0
	wall_normal = Vector3.ZERO
	wall_reaction_progress = 0.0
	last_wall_speed = 0.0
	spring_count = 0
	splat_count = 0
	_wall_age = 0.0
	_spring_speed = 0.0
	_roll_duration = NUDGE_TIME
	_recovery_age = 0.0
	_ignored_obstacles = 0
	_impact_age = 1.0
	_yaw = yaw if is_finite(yaw) else 0.0
	floor_position = _bounded(origin if origin.is_finite() else Vector3.ZERO)
	_launch_origin = floor_position
	position = floor_position
	rotation = Vector3(0.0, _yaw, 0.0)
	_orientation = Quaternion(Vector3.UP, _yaw)
	velocity = Vector3.ZERO


func start(origin: Vector3, direction: Vector3, strength: float, yaw: float) -> void:
	reset(origin, yaw)
	var forward := Vector3(direction.x, 0.0, direction.z) if direction.is_finite() else Vector3.ZERO
	if forward.length_squared() < 0.0001:
		forward = Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	forward = forward.normalized()
	# The controller maps actual contact speed to this normalized strength.
	# Gentle contact makes a brief nudge; a fast swipe keeps its momentum long
	# enough to cross the room and rebound from the existing wall/prop shapes.
	impact_strength = clampf(strength, 0.0, 1.0) if is_finite(strength) else 0.0
	_roll_duration = lerpf(NUDGE_TIME, ROLL_TIME, impact_strength)
	velocity = forward * lerpf(MIN_LAUNCH_SPEED, MAX_LAUNCH_SPEED, impact_strength)
	for index in _obstacles.size():
		var circle := _obstacles[index]
		if _valid_circle(circle) and Vector2(floor_position.x - circle.x, floor_position.z - circle.y).length() < circle.z + COLLISION_RADIUS:
			# A working helper can already stand beside/partly inside the bin's
			# broad circle. Let him leave it naturally, without a contact snap.
			_ignored_obstacles |= 1 << index
	active = true
	phase = "tumbling"
	_update_pose()


func tick(delta: float) -> void:
	if not active or not is_finite(delta) or delta <= 0.0: return
	# Small bounded steps keep fast wall/prop rebounds consistent at 30/60 Hz and in
	# coarse validation clocks; a pause cannot inject a giant launch step.
	var remaining := minf(delta, 0.1)
	while remaining > 0.000001 and active:
		var dt := minf(remaining, 1.0 / 120.0)
		remaining -= dt
		elapsed += dt
		match phase:
			"tumbling": _tick_ground_roll(dt)
			"wall_spring", "wall_splat", "wall_fall": _tick_wall_reaction(dt)
			_: _tick_recovery(dt)
		progress = clampf(elapsed / (_roll_duration + RECOVERY_TIME), 0.0, 1.0) if active else 1.0
		_update_pose()


func _tick_ground_roll(dt: float) -> void:
	var before := floor_position
	floor_position.x += velocity.x * dt
	floor_position.z += velocity.z * dt
	_resolve_walls()
	_resolve_props()
	# A prop close to a wall cannot push the helper outside the room.
	floor_position = _clamp_to_travel(floor_position)
	path_distance += Vector2(floor_position.x - before.x, floor_position.z - before.z).length()
	max_displacement = maxf(max_displacement, Vector2(floor_position.x - _launch_origin.x, floor_position.z - _launch_origin.z).length())
	if phase != "tumbling":
		_wall_anchor = floor_position
		return
	velocity *= exp(-LINEAR_DRAG * dt)
	velocity.y = 0.0
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed > 0.0001:
		var forward := velocity / speed
		var spin := Vector3(forward.z, 0.0, -forward.x) * speed * 2.35 + Vector3.UP * speed * 0.40
		_orientation = (Quaternion(spin.normalized(), spin.length() * dt) * _orientation).normalized()
	_impact_age += dt
	# Scraping/rolling stays almost on the floor. This tiny flutter is not a
	# ballistic arc; the readable motion is horizontal travel and wall rebounds.
	ground_lift = maxf(absf(sin(elapsed * 19.0)) * 0.010 * minf(speed / 5.0, 1.0), maxf(0.0, 1.0 - _impact_age / 0.10) * 0.018)
	if elapsed >= _roll_duration or (elapsed >= 0.9 and speed < 0.35):
		_begin_recovery()


func _resolve_walls() -> void:
	# A wall hit has one clear inward direction. Do not preserve tangent speed
	# or choose a billiard-like sideways ricochet at glancing angles/corners.
	var contact := Vector3.ZERO
	var strongest := 0.0
	for axis in BOUND_AXES:
		var bound_axis := 0 if axis == 0 else 1
		var low: float = travel_bounds.position[bound_axis]
		var high: float = travel_bounds.end[bound_axis]
		if floor_position[axis] < low:
			floor_position[axis] = low
			if velocity[axis] < 0.0:
				if -velocity[axis] > strongest:
					strongest = -velocity[axis]
					contact = Vector3.ZERO
					contact[axis] = 1.0
		elif floor_position[axis] > high:
			floor_position[axis] = high
			if velocity[axis] > 0.0:
				if velocity[axis] > strongest:
					strongest = velocity[axis]
					contact = Vector3.ZERO
					contact[axis] = -1.0
	if strongest > 0.0: _begin_wall_reaction(contact)


func _begin_wall_reaction(normal: Vector3) -> void:
	wall_normal = normal
	last_wall_speed = Vector2(velocity.x, velocity.z).length()
	_wall_age = 0.0
	wall_reaction_progress = 0.0
	_wall_anchor = floor_position
	# The authored face points down local -Z. Stand him flat into the wall
	# before either the spring release or the short, grounded flop away from it.
	_wall_upright = Quaternion(Vector3.UP, atan2(normal.x, normal.z))
	_wall_fallen = (Quaternion(Vector3(normal.z, 0.0, -normal.x), PI * 0.5) * _wall_upright).normalized()
	_orientation = _wall_upright
	ground_lift = 0.0
	velocity = Vector3.ZERO
	if last_wall_speed >= WALL_SPRING_THRESHOLD:
		phase = "wall_spring"
		_spring_speed = clampf(maxf(last_wall_speed * 1.15, MIN_SPRING_SPEED), MIN_SPRING_SPEED, MAX_LAUNCH_SPEED)
		spring_count += 1
		_register_bounce(true)
		# A late impact gets a readable release, but wall energy cannot extend
		# the toy's action forever. Slow impacts always finish with their fall.
		_roll_duration = minf(MAX_ROLL_TIME, maxf(_roll_duration, elapsed + WALL_SPRING_TIME + 0.55))
	else:
		phase = "wall_splat"
		splat_count += 1


func _tick_wall_reaction(dt: float) -> void:
	_wall_age += dt
	ground_lift = 0.0
	if phase == "wall_spring":
		wall_reaction_progress = minf(_wall_age / WALL_SPRING_TIME, 1.0)
		if _wall_age >= WALL_SPRING_TIME:
			velocity = wall_normal * _spring_speed
			phase = "tumbling"
			wall_reaction_progress = 0.0
		return
	if phase == "wall_splat":
		wall_reaction_progress = minf(_wall_age / WALL_SPLAT_TIME, 1.0)
		if _wall_age >= WALL_SPLAT_TIME:
			phase = "wall_fall"
			_wall_age = 0.0
			wall_reaction_progress = 0.0
		return
	wall_reaction_progress = minf(_wall_age / WALL_FALL_TIME, 1.0)
	var eased := smoothstep(0.0, 1.0, wall_reaction_progress)
	_orientation = _wall_upright.slerp(_wall_fallen, eased).normalized()
	var before := floor_position
	floor_position = _clamp_to_travel(_wall_anchor + wall_normal * (eased * 0.12 * VISUAL_SCALE))
	_resolve_props()
	path_distance += Vector2(floor_position.x - before.x, floor_position.z - before.z).length()
	if _wall_age >= WALL_FALL_TIME: _begin_recovery()


func _resolve_props() -> void:
	for index in _obstacles.size():
		var circle := _obstacles[index]
		if not _valid_circle(circle): continue
		var offset := Vector2(floor_position.x - circle.x, floor_position.z - circle.y)
		var radius := circle.z + COLLISION_RADIUS
		if (_ignored_obstacles & (1 << index)) != 0:
			if offset.length_squared() >= radius * radius: _ignored_obstacles &= ~(1 << index)
			continue
		if offset.length_squared() >= radius * radius: continue
		var exit_point := _circle_exit(Vector2(circle.x, circle.y), radius + 0.001, Vector2(floor_position.x, floor_position.z))
		var normal := Vector3(exit_point.x - circle.x, 0.0, exit_point.y - circle.y).normalized()
		floor_position.x = exit_point.x
		floor_position.z = exit_point.y
		var inward := velocity.dot(normal)
		if inward < 0.0:
			velocity -= normal * inward * (1.0 + PROP_RESTITUTION)
			_register_bounce(false)


func _circle_exit(center: Vector2, radius: float, point: Vector2) -> Vector2:
	var normal := (point - center).normalized()
	if normal.length_squared() < 0.0001:
		normal = -Vector2(velocity.x, velocity.z).normalized()
	if normal.length_squared() < 0.0001: normal = Vector2.LEFT
	var radial := center + normal * radius
	if travel_bounds.has_point(radial): return radial
	# Pots can partly overlap the rail clearance. A radial push followed by a
	# wall clamp would put the toy back inside that pot. Circle/rectangle edge
	# intersections give a valid closest exit that satisfies both constraints.
	var best := travel_bounds.get_center()
	var nearest := INF
	for axis in PLANAR_AXES:
		var other: int = 1 - axis
		for side in 2:
			var edge: float = travel_bounds.position[axis] + 0.0001 if side == 0 else travel_bounds.end[axis] - 0.0001
			var offset := edge - center[axis]
			var remaining := radius * radius - offset * offset
			if remaining < 0.0: continue
			var span := sqrt(remaining)
			for sign_index in 2:
				var candidate := center
				candidate[axis] = edge
				candidate[other] += span * (-1.0 if sign_index == 0 else 1.0)
				if not travel_bounds.has_point(candidate): continue
				var distance := point.distance_squared_to(candidate)
				if distance < nearest:
					nearest = distance
					best = candidate
	return best


func _register_bounce(wall: bool) -> void:
	bounce_count += 1
	if wall: wall_bounce_count += 1
	else: obstacle_bounce_count += 1
	_impact_age = 0.0


func _valid_circle(circle: Vector3) -> bool:
	return circle.is_finite() and circle.z > 0.0


func _begin_recovery() -> void:
	phase = "getting_up"
	_recovery_age = 0.0
	_recovery_from = _orientation
	velocity = Vector3.ZERO
	ground_lift = 0.0


func _tick_recovery(dt: float) -> void:
	_recovery_age = minf(RECOVERY_TIME, _recovery_age + dt)
	recovery_progress = _recovery_age / RECOVERY_TIME
	var eased := smoothstep(0.0, 1.0, recovery_progress)
	_orientation = _recovery_from.slerp(Quaternion(Vector3.UP, _yaw), eased).normalized()
	ground_lift = sin(recovery_progress * PI) * 0.008
	if recovery_progress >= 1.0:
		active = false
		phase = "idle"
		ground_lift = 0.0
		_orientation = Quaternion(Vector3.UP, _yaw)


func _update_pose() -> void:
	var basis := Basis(_orientation)
	rotation = _orientation.get_euler()
	# The rounded torso/head contact is a small capsule, not a tall box. Its
	# support keeps the toy rolling close to the floor while its authored feet
	# pivot rotates around the torso; root Y alone is not the body's altitude.
	var support := BODY_RADIUS + absf(basis.y.y) * BODY_HALF_SPAN
	position = floor_position + Vector3.UP * (ground_lift + support) - basis * BODY_CENTER
	if phase in ["wall_spring", "wall_splat", "wall_fall"]:
		# The broad collision circle leaves room to roll. A flattened body is
		# much thinner: press its visual against the wall, then ease it inward
		# during the fall while the logical floor anchor remains collision-safe.
		var press := 1.0 - smoothstep(0.0, 1.0, wall_reaction_progress) if phase == "wall_fall" else 1.0
		position -= wall_normal * ((COLLISION_RADIUS - 0.035 * VISUAL_SCALE) * press)
	position.x = clampf(position.x, space_bounds.position.x, space_bounds.end.x)
	position.z = clampf(position.z, space_bounds.position.y, space_bounds.end.y)
	if not active:
		position = floor_position
		rotation = Vector3(0.0, _yaw, 0.0)


func _bounded(origin: Vector3) -> Vector3:
	return Vector3(clampf(origin.x, space_bounds.position.x, space_bounds.end.x), FLOOR_Y, clampf(origin.z, space_bounds.position.y, space_bounds.end.y))


func _clamp_to_travel(origin: Vector3) -> Vector3:
	return Vector3(clampf(origin.x, travel_bounds.position.x, travel_bounds.end.x), FLOOR_Y, clampf(origin.z, travel_bounds.position.y, travel_bounds.end.y))
