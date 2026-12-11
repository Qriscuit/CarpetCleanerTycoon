extends SceneTree
## Real Gym gestures exercise bounded helper knockback, recovery and accounting.
## Run pinned tools/run_godot.ps1 with literal '--', '--shop-test'.
## Add --bonk-capture with a renderer for actual mouse/touch routes and images.
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
const DIRECTIONS := {"right": Vector3.RIGHT, "left": Vector3.LEFT, "forward": Vector3.FORWARD, "back": Vector3.BACK}
var game: Node
var debris: Node
var checks := 0
var failures := 0
var capture_folder := ""
var ledger_before: Dictionary
var save_before: PackedByteArray

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Helper bonk validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GYM HELPER BONK: " + message)

func state() -> Dictionary:
	return debris.stats()

func advance(seconds: float, interval: float = 0.02) -> void:
	for _step in ceili(seconds / interval): debris.tick(interval)

func prepare(index: int = 0) -> void:
	game.select_rug(index)
	game._set_practice_helper(true)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game.set_physics_process(false)
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)

func wait_until(predicate: Callable, seconds: float, message: String) -> bool:
	for _step in ceili(seconds / 0.05):
		if predicate.call(): return true
		debris.tick(0.05)
	check(false, message + " within %.1fs; state=%s" % [seconds, str(state())])
	return false

func hit_count() -> int:
	return int(state().get("helper_hit_count", 0))

func tumbling() -> bool:
	return bool(state().get("helper_tumbling", false))

func helper_position() -> Vector3:
	return state().helper_position

func tool_stroke(tool: String, from: Vector3, to: Vector3, duration: float = 0.1) -> void:
	game.select_debris_tool(tool)
	debris.begin_at(from)
	debris.move_to(to, duration)
	debris.end_stroke()

func live_waste() -> Dictionary:
	var result: Dictionary = {}
	for piece: Dictionary in debris.loose:
		if piece.state != "unused":
			result[int(piece.id)] = [piece.kind, piece.source, piece.paid, piece.sack]
	return result

func body_floor_gap(helper: Node3D) -> float:
	# The authored root is at the feet, so its Y rises when upside-down even
	# with the torso on the carpet. Measure the body's capsule-shaped support.
	var center := helper.transform * Vector3(0, 0.155, 0)
	var sphere_support := Vector3(helper.basis.x.y, helper.basis.y.y, helper.basis.z.y).length() * 0.075
	var support := sphere_support + absf(helper.basis.y.y) * 0.080
	return center.y - support - debris.SURFACE_Y

func supported_pose(helper: Node3D) -> bool:
	if not helper.position.is_finite() or not helper.rotation.is_finite(): return false
	var gap := body_floor_gap(helper)
	if state().get("helper_tumble_phase", "") in ["wall_spring", "wall_splat", "wall_fall"]:
		# A wall press can hold the torso within one body height before it
		# slumps; only the free tumble must stay against the floor throughout.
		return gap >= -0.03 and gap <= 0.45
	return absf(gap) <= 0.05

func finish_hit(label: String, check_screen: bool = false) -> Dictionary:
	# Measure only the impact and get-up, before autonomous walking resumes.
	var helper: Node3D = debris.get_node("DebrisCompanion")
	var previous := helper_position()
	var origin := previous
	var path := 0.0
	var elapsed := 0.0
	var grounded := true
	var visible_on_floor := true
	for _frame in 300:
		if not tumbling(): break
		debris.tick(0.02)
		elapsed += 0.02
		var current := helper_position()
		path += Vector2(current.x - previous.x, current.z - previous.z).length()
		grounded = grounded and supported_pose(helper)
		if check_screen:
			var screen: Vector2 = game.camera.unproject_position(helper.to_global(Vector3(0, 0.155, 0)))
			visible_on_floor = visible_on_floor and root.get_visible_rect().has_point(screen) and not game.hud.blocks_point(screen)
		previous = current
	check(not tumbling() and elapsed <= 4.5, label + " finishes its wall reaction and recovery promptly")
	check(grounded, label + " stays supported by the floor or the wall through recovery")
	if check_screen: check(visible_on_floor, label + " stays visible above the HUD")
	return {"path": path, "duration": elapsed, "bounces": int(state().helper_tumble_bounces), "displacement": helper_position() - origin}

func check_swipe_speed() -> void:
	for tool: String in ["brush", "hammer"]:
		var distances: Array[float] = []
		var durations: Array[float] = []
		for seconds: float in [2.0, 0.4, 0.1]:
			prepare()
			var point := helper_position()
			# Identical endpoints isolate speed from gesture length. The slow
			# sample also catches accidental clipping of long event intervals.
			tool_stroke(tool, point + Vector3(0.34, 0, 0), point - Vector3(0.26, 0, 0), seconds)
			check(hit_count() == 1 and tumbling(), "%s %.2fs stroke registers one moving contact" % [tool, seconds])
			var result := finish_hit("%s %.2fs stroke" % [tool, seconds])
			distances.append(float(result.path))
			durations.append(float(result.duration))
			if seconds == 2.0:
				var displacement: Vector3 = result.displacement
				check(displacement.x < -0.02 and absf(displacement.z) < 0.02, tool + " slow movement retains the actual swipe direction")
			if seconds == 0.1:
				check(int(result.bounces) > 0, tool + " fast swipe reaches a room edge and rebounds")
		check(distances[0] > 0.02 and distances[0] < 0.60, tool + " slow movement gives a small nudge")
		check(distances[1] > distances[0] + 0.5 and distances[2] > distances[1] + 0.5 and distances[2] > 3.0, tool + " the same stroke travels progressively farther at medium and fast speed")
		check(durations[0] + 0.5 < durations[2], tool + " a small nudge settles sooner than a hard swipe")
		var sampled: Array[float] = []
		for rate in [30, 60]:
			prepare()
			var point := helper_position()
			var start := point + Vector3(0.34, 0, 0)
			game.select_debris_tool(tool)
			debris.begin_at(start)
			var count: int = rate / 2
			for sample in count:
				debris.move_to(start - Vector3(0.6 * float(sample + 1) / float(count), 0, 0), 1.0 / float(rate))
			debris.end_stroke()
			check(hit_count() == 1, "%s sampled at %d Hz starts one impact" % [tool, rate])
			sampled.append(float(finish_hit("%s %d Hz stroke" % [tool, rate]).path))
		check(absf(sampled[0] - sampled[1]) < 0.10, tool + " equivalent 30/60 Hz motion gives the same hit strength")
	for tool: String in ["brush", "hammer"]:
		var slow_sampled: Array[float] = []
		for rate in [60, 120]:
			prepare()
			var point := helper_position()
			var start := point + Vector3(0.34, 0, 0)
			game.select_debris_tool(tool)
			debris.begin_at(start)
			var count: int = rate * 2
			for sample in count:
				debris.move_to(start - Vector3(0.6 * float(sample + 1) / float(count), 0, 0), 1.0 / float(rate))
			debris.end_stroke()
			check(hit_count() == 1, "Slow %s with sub-5mm samples still nudges at %d Hz" % [tool, rate])
			var result := finish_hit("Slow %s %d Hz" % [tool, rate])
			slow_sampled.append(float(result.path))
			var displacement: Vector3 = result.displacement
			check(displacement.x < -0.02 and absf(displacement.z) < 0.02, "Fine slow %s keeps the leftward movement direction at %d Hz" % [tool, rate])
		check(slow_sampled[0] > 0.02 and slow_sampled[0] < 0.6 and absf(slow_sampled[0] - slow_sampled[1]) < 0.05, "Slow %s nudges are independent of fine pointer sampling" % tool)

func observe_roll(direction: Vector3, label: String, check_screen: bool = false) -> void:
	var helper: Node3D = debris.get_node("DebrisCompanion")
	var previous := helper_position()
	var path := 0.0
	var max_gap := 0.0
	var min_gap := INF
	var supported := true
	var duration := 0.0
	var reflected := false
	var bounded := true
	var visible_on_floor := true
	for _frame in 300:
		if not tumbling() or state().get("helper_tumble_phase", "") == "getting_up": break
		debris.tick(0.02)
		duration += 0.02
		var current := helper_position()
		var step := Vector3(current.x - previous.x, 0, current.z - previous.z)
		path += step.length()
		reflected = reflected or step.dot(direction) < -0.003
		supported = supported and supported_pose(helper)
		if state().get("helper_tumble_phase", "") not in ["wall_spring", "wall_splat", "wall_fall"]:
			max_gap = maxf(max_gap, body_floor_gap(helper))
			min_gap = minf(min_gap, body_floor_gap(helper))
		bounded = bounded and helper.position.is_finite() and helper.rotation.is_finite() and absf(current.x) <= 1.90 and current.z >= -2.29 and current.z <= 2.62
		if check_screen:
			var screen: Vector2 = game.camera.unproject_position(helper.to_global(Vector3(0, 0.155, 0)))
			visible_on_floor = visible_on_floor and root.get_visible_rect().has_point(screen) and not game.hud.blocks_point(screen)
		previous = current
	check(path >= 3.0 and duration >= 1.1, label + " rolls a long distance before getting up")
	check(supported and min_gap >= -0.012 and max_gap <= 0.05, label + " rolls along the floor and presses against a wall only during contact")
	check(reflected, label + " rebounds from a wall and reverses its travel")
	check(bounded, label + " remains finite and inside the room")
	if check_screen: check(visible_on_floor, label + " stays in view and clear of the HUD through every wall rebound")

func check_directional_hits() -> void:
	for tool: String in ["brush", "hammer"]:
		for label: String in DIRECTIONS:
			prepare()
			var point := helper_position()
			var direction: Vector3 = DIRECTIONS[label]
			tool_stroke(tool, point - direction * 0.34, point + direction * 0.26)
			check(hit_count() == 1 and tumbling(), "%s moving %s starts exactly one helper tumble" % [tool, label])
			check(helper_position().distance_to(point) < 0.0001, "%s %s hit starts at the helper's actual work position without snapping" % [tool, label])
			# Observe launch before a table-edge bounce can reverse its course.
			advance(0.02)
			var moved := helper_position() - point
			check(moved.dot(direction) > 0.01, "%s sends the helper in the %s swing direction" % [tool, label])
			advance(0.22)
			moved = helper_position() - point
			var helper: Node3D = debris.get_node("DebrisCompanion")
			check(supported_pose(helper), "%s %s tumble stays supported by the floor or wall" % [tool, label])
			var wall_pose: bool = state().get("helper_tumble_phase", "") in ["wall_spring", "wall_splat", "wall_fall"] and absf(helper.get_node("LeftArm").rotation.z) > 1.0
			check(absf(helper.rotation.x) + absf(helper.rotation.z) > 0.1 or wall_pose, "%s %s hit visibly rolls or spreads flat against a wall" % [tool, label])
			check(state().get("helper_tumble_phase", "") in ["tumbling", "wall_spring", "wall_splat", "wall_fall", "getting_up"], "%s %s exposes the active recovery phase" % [tool, label])
			observe_roll(direction, tool + " " + label)
			if wait_until(func(): return not tumbling(), 6.0, "Directional tumble recovers"):
				check(absf(helper.rotation.x) + absf(helper.rotation.z) < 0.01, "Recovered helper stands upright after %s %s" % [tool, label])
				advance(0.8)
				check(str(state().helper_task) != "" and str(state().helper_state) not in ["idle", "waiting", "tumbling"], "The helper returns to his job after %s %s" % [tool, label])

func check_contact_gates() -> void:
	prepare()
	var point := helper_position()
	game.select_debris_tool("brush")
	debris.begin_at(point)
	for index in 12: debris.move_to(point + Vector3(0.001 if index % 2 == 0 else -0.001, 0, 0), 0.02)
	advance(0.3)
	check(hit_count() == 0, "A resting brush and tiny contact jitter do not knock the helper")
	debris.end_stroke()
	for tool: String in ["roller", "vacuum", "grab"]:
		prepare()
		point = helper_position()
		tool_stroke(tool, point - Vector3(0.34, 0, 0), point + Vector3(0.26, 0, 0))
		check(hit_count() == 0 and not tumbling(), tool + " contact does not knock the helper")
	prepare()
	tool_stroke("hammer", Vector3(-1.4, 0.072, -1.5), Vector3(-1.2, 0.072, -1.5))
	check(hit_count() == 0, "A hammer miss cannot knock the helper across the room")
	prepare()
	point = helper_position()
	game.select_debris_tool("hammer")
	debris.begin_at(point)
	check(hit_count() == 1 and tumbling(), "A deliberate hammer press bonks the helper once")
	var tap_path := 0.0
	var previous := helper_position()
	for _step in 320:
		var was_tumbling := tumbling()
		debris.move_to(point, 0.02)
		debris.tick(0.02)
		if was_tumbling:
			var current := helper_position()
			tap_path += Vector2(current.x - previous.x, current.z - previous.z).length()
		previous = helper_position()
	check(hit_count() == 1, "Holding the hammer still through recovery cannot bonk again")
	check(tap_path > 0.01 and tap_path < 0.4, "A hammer press without lateral motion gives a gentle nudge")
	debris.end_stroke()
	prepare()
	point = helper_position()
	game._set_practice_helper(false)
	tool_stroke("hammer", point, point)
	check(hit_count() == 0 and not tumbling(), "A disabled helper cannot be hit")

func check_independent_job() -> void:
	prepare()
	if not wait_until(func(): return state().helper_state in ["walking", "brushing"] and state().helper_task == "source", 6.0, "Helper chooses an independent job"): return
	var before := state()
	var target: Vector3 = before.helper_target_position
	game.select_debris_tool("vacuum")
	debris.begin_at(target)
	advance(0.08)
	var after := state()
	check(after.helper_task == before.helper_task and after.helper_target_id == before.helper_target_id and after.helper_target_kind == before.helper_target_kind, "Ordinary player work near his target does not cancel the helper's job")
	check(hit_count() == 0, "Working near the helper's target is not itself a bonk")
	debris.end_stroke()

func check_bin_rebound() -> void:
	prepare()
	var point := helper_position()
	var bin: Vector3 = debris.bin_position
	var direction := Vector3(bin.x - point.x, 0, bin.z - point.z).normalized()
	tool_stroke("hammer", point - direction * 0.34, point + direction * 0.26)
	check(hit_count() == 1 and tumbling(), "A real hammer sweep sends the helper toward the actual bin")
	var previous := helper_position()
	var previous_step := Vector3.ZERO
	var seen_rebound := false
	for _frame in 120:
		debris.tick(0.02)
		var current := helper_position()
		var step := Vector3(current.x - previous.x, 0, current.z - previous.z)
		if int(state().get("helper_tumble_prop_bounces", 0)) > 0:
			seen_rebound = previous_step.dot(direction) > 0.0 and step.dot(direction) < 0.0
			if not seen_rebound:
				debris.tick(0.02)
				var reflected := helper_position() - current
				seen_rebound = reflected.dot(direction) < 0.0
			break
		previous = current
		previous_step = step
	check(int(state().get("helper_tumble_prop_bounces", 0)) > 0 and seen_rebound, "The helper bounces off the physical bin instead of rolling through it")
	wait_until(func(): return not tumbling(), 6.0, "Bin rebound ends in recovery")

func check_wall_reactions() -> void:
	var views: Array[bool] = [true]
	if DisplayServer.get_name() != "headless": views.assign([false, true])
	for pitched: bool in views:
		game.set_camera_angle(pitched)
		for tool: String in ["brush", "hammer"]:
			for fast: bool in [false, true]:
				prepare()
				var helper: Node3D = debris.get_node("DebrisCompanion")
				var space: Dictionary = debris.HelperSpace.describe(game.get_node("UpgradeRoom"), debris, debris.bin_position)
				var bounds: Rect2 = space.bounds.grow(-debris.HelperTumble.COLLISION_RADIUS)
				# A slow nudge needs to begin near the actual wall to reach it.
				# The gesture still uses the real controller contact/hit path.
				var point := Vector3(bounds.position.x + 0.04, debris.SURFACE_Y, 0.0)
				debris._helper_position = point
				helper.position = point
				var direction := Vector3(-0.8, 0.0, 0.6) if fast else Vector3.LEFT
				var label := "%s_%s_%s" % [tool, "spring" if fast else "splat", "pitched" if pitched else "top"]
				tool_stroke(tool, point - direction * 0.34, point + direction * 0.26, 0.1 if fast else 2.0)
				check(hit_count() == 1 and tumbling(), "Near-wall moving tool starts one impact: " + label)
				var expected := "wall_spring" if fast else "wall_splat"
				if not wait_until(func(): return state().helper_tumble_phase == expected, 1.0, "Wall impact enters " + expected): continue
				var normal: Vector3 = state().helper_wall_normal
				var incoming: float = state().helper_wall_speed
				var threshold: float = debris.HelperTumble.WALL_SPRING_THRESHOLD
				check(normal.dot(Vector3.RIGHT) > 0.99, "Left wall reports its inward normal: " + label)
				check((incoming >= threshold) == fast, "The actual impact speed selects the wall reaction: " + label)
				check(helper.scale.x > 1.10 and helper.scale.x < 1.30 and is_equal_approx(helper.scale.x, helper.scale.y), "The slightly larger helper keeps a consistent body scale: " + label)
				check(supported_pose(helper), "Wall contact supports the larger helper: " + label)
				await capture(label + "_contact")
				if fast:
					check(int(state().helper_wall_springs) == 1 and int(state().helper_wall_splats) == 0, "A fast wall impact chooses the spring reaction")
					if wait_until(func(): return state().helper_tumble_phase == "tumbling", 0.4, "Fast impact releases from the wall"):
						var outgoing: Vector3 = debris._helper_tumble.velocity
						check(outgoing.dot(normal) >= incoming * 0.95 and outgoing.dot(normal) >= threshold, "The wall returns a hard impact with trampoline force")
						check(outgoing.cross(normal).length() < 0.02, "A glancing wall hit springs straight inward without sideways ricochet")
						advance(0.04)
						await capture(label + "_release")
				else:
					check(int(state().helper_wall_splats) == 1 and int(state().helper_wall_springs) == 0, "A slow wall impact chooses the flat splat reaction")
					var contact := helper_position()
					check(debris._helper_tumble.velocity.length() < 0.001, "A slow wall impact stops horizontal momentum")
					if wait_until(func(): return state().helper_tumble_phase == "wall_fall", 0.4, "The flat wall pose starts falling"):
						advance(0.14)
						var fall_travel := helper_position() - contact
						check(debris._helper_tumble.velocity.length() < 0.001 and fall_travel.cross(normal).length() < 0.001 and fall_travel.dot(normal) < 0.17, "The slow hit slumps toward the floor without a sideways bounce")
						check(absf(helper.rotation.x) + absf(helper.rotation.z) > 0.1, "The wall fall visibly topples the body toward the floor")
						await capture(label + "_fall")
				var result := finish_hit(label, DisplayServer.get_name() != "headless")
				check(result.duration < 4.5 and absf(helper.rotation.x) + absf(helper.rotation.z) < 0.01, "The wall reaction recovers upright: " + label)

func check_return_around_props() -> void:
	prepare(2)
	# Isolate the recovery-to-work route: actual input, rolling and get-up are
	# covered above. Reserve an existing crystal and place the recovered helper
	# across the bin, where a straight walk would pass through its footprint.
	var source_id := -1
	var nearest := INF
	for source: Dictionary in debris.sources:
		if source.kind != "crystal": continue
		var distance: float = source.position.distance_squared_to(Vector3(0.64, 0.072, -1.18))
		if distance < nearest:
			nearest = distance
			source_id = int(source.id)
	check(source_id >= 0, "Return fixture reserves an existing crystal job")
	if source_id < 0: return
	debris.helper_task = "source"
	debris._helper_target = source_id
	debris._helper_target_kind = "crystal"
	debris._helper_target_position = debris.sources[source_id].position
	debris._helper_position = Vector3(1.64, 0.072, -1.70)
	debris._set_helper_state("walking", "hammer")
	debris._helper_returning = true
	var goal: Vector3 = state().helper_target_position + Vector3(0.0, 0.0, 0.18)
	debris.tick(0.01)
	check(bool(state().helper_returning) and int(state().helper_return_waypoints) > 1, "Recovery chooses a finite detour when the bin blocks the saved job")
	var clear := true
	var same_job := true
	var bounded := true
	var space: Dictionary = debris.HelperSpace.describe(game.get_node("UpgradeRoom"), debris, debris.bin_position)
	var radius: float = debris.HelperSpace.WALK_RADIUS
	var bounds: Rect2 = space.bounds.grow(-radius)
	for _frame in 600:
		if state().helper_state != "walking": break
		var from := helper_position()
		debris.tick(0.02)
		var to := helper_position()
		for circle: Vector3 in space.obstacles:
			var center := Vector2(circle.x, circle.y)
			var closest := Geometry2D.get_closest_point_to_segment(center, Vector2(from.x, from.z), Vector2(to.x, to.z))
			clear = clear and closest.distance_to(center) >= circle.z + radius - 0.002
		bounded = bounded and bounds.grow(0.001).has_point(Vector2(to.x, to.z))
		same_job = same_job and state().helper_task == "source" and int(state().helper_target_id) == source_id
	check(clear and bounded, "Every return-walk segment stays inside the room and outside the bin and pots")
	check(same_job and state().helper_state == "hammering" and helper_position().distance_to(goal) < 0.10, "The detour reaches the same crystal job and resumes its actual hammer work")
	check(not bool(state().helper_returning) and int(state().helper_return_waypoints) == 0, "Arriving at work discards the temporary detour")
	var hp_before: int = debris.sources[source_id].hp
	advance(0.1)
	check(int(debris.sources[source_id].hp) < hp_before, "The reserved crystal receives the helper's next real hit after the detour")
	# Authored work stances can overlap a broad prop circle at any angle.
	# A dedicated radial approach must still reach a deep, off-axis stance.
	var bin: Vector3 = debris.bin_position
	var inside_goal := Vector3(bin.x - 0.073, 0.072, bin.z + 0.041)
	var start := Vector3(1.64, 0.072, -1.70)
	var route: PackedVector3Array = debris.HelperSpace.return_path(start, inside_goal, space)
	check(route.size() > 1 and route[route.size() - 1].distance_to(inside_goal) < 0.001, "An off-axis stance inside the bin footprint has a finite radial approach")
	var respects_stance := true
	var from := Vector2(start.x, start.z)
	for waypoint in route:
		var to := Vector2(waypoint.x, waypoint.z)
		var center := Vector2(bin.x, bin.z)
		var closest := Geometry2D.get_closest_point_to_segment(center, from, to)
		var minimum := minf(debris.HelperSpace.BIN_RADIUS + radius, minf(from.distance_to(center), to.distance_to(center)))
		respects_stance = respects_stance and closest.distance_to(center) >= minimum - 0.002 and bounds.grow(0.001).has_point(to)
		from = to
	check(respects_stance, "The overlapping stance is approached from its own side without crossing deeper into the bin")
	debris._helper_returning = true
	debris._helper_return_path = route
	game._set_practice_helper(false)
	debris.tick(0.02)
	check(not bool(state().helper_returning) and int(state().helper_return_waypoints) == 0, "Disabling the helper clears recovery waypoints")
	prepare()
	check(not bool(state().helper_returning) and int(state().helper_return_waypoints) == 0, "Reset cannot carry old return waypoints into a new exercise")

func carried_sack() -> Dictionary:
	for sack: Dictionary in debris.sacks:
		if sack.state == "helper_carried" and int(sack.count) > 0: return sack
	return {}

func check_carried_conservation() -> void:
	prepare()
	game._set_practice_helper(false)
	game.select_debris_tool("brush")
	# Loosen one bag's worth through real carpet strokes, then let the helper
	# collect it. This does not need to wait for an entire untouched carpet.
	for pass_index in 5:
		for row in 8:
			var from := Vector3(-0.84, 0.072, lerpf(-1.2, 1.2, float(row) / 7.0))
			var to := Vector3(0.84, 0.072, from.z)
			debris.begin_at(from)
			for sample_index in 30: debris.move_to(from.lerp(to, float(sample_index + 1) / 30.0), 0.016)
			debris.end_stroke()
			if int(state().waste_created) >= 24: break
		if int(state().waste_created) >= 24: break
	check(int(state().waste_created) >= 24, "Player brushing makes real collectible material for the carried-sack check")
	advance(0.8)
	game._set_practice_helper(true)
	if not wait_until(func(): return not carried_sack().is_empty(), 30.0, "Helper collects real material into his own sack"): return
	var sack := carried_sack()
	var sack_id: int = sack.id
	var pieces: Array = sack.pieces.duplicate()
	var count_before: int = sack.count
	var waste_before := live_waste()
	var work_before: int = state().source_work_done
	var coins_before: int = state().coins
	tool_stroke("hammer", helper_position(), helper_position())
	check(hit_count() == 1 and tumbling(), "A helper carrying a real filled sack can tumble")
	advance(0.24)
	check(debris.sacks[sack_id].state == "helper_carried" and debris.sacks[sack_id].pieces == pieces and int(debris.sacks[sack_id].count) == count_before, "Tumbling retains the carried sack and every contained item")
	check(live_waste() == waste_before and int(state().source_work_done) == work_before and int(state().coins) == coins_before, "A hit and tumble cannot erase, duplicate, clean or pay for waste")
	if wait_until(func(): return not tumbling(), 6.0, "Loaded helper gets up"):
		check(debris.sacks[sack_id].pieces == pieces, "Recovery preserves the same sack contents")
		var deposited := func() -> bool:
			for id: int in pieces:
				if debris.loose[id].state != "deposited": return false
			return true
		if wait_until(deposited, 90.0, "Recovered helper takes his existing sack to the bin"):
			var paid_once := true
			for id: int in pieces: paid_once = paid_once and bool(debris.loose[id].paid)
			check(paid_once and int(state().deposited_count) >= pieces.size(), "Every original carried piece is eventually deposited and credited")

func check_pause_reset() -> void:
	prepare()
	tool_stroke("hammer", helper_position(), helper_position())
	advance(0.24)
	var helper: Node3D = debris.get_node("DebrisCompanion")
	var pose := helper.transform
	var before := state()
	debris.set_active(false)
	advance(1.0)
	check(helper.transform == pose and helper_position() == before.helper_position and state().helper_tumble_phase == before.helper_tumble_phase, "Focus-style suspension freezes the tumble and recovery")
	debris.set_active(true)
	paused = true
	advance(1.0)
	check(helper.transform == pose and hit_count() == 1, "SceneTree pause cannot advance or repeat a bonk")
	paused = false
	advance(0.12)
	check(helper.transform != pose, "Unpausing resumes the same tumble")
	prepare()
	check(hit_count() == 0 and not tumbling() and state().get("helper_tumble_phase", "") == "idle", "Reset clears old hits and restores an upright fresh helper")
	check(absf(helper.rotation.x) + absf(helper.rotation.z) < 0.01, "Reset removes the previous tumble rotation")

func screen_point(world: Vector3, touch: bool) -> Vector2:
	var point: Vector2 = game.camera.unproject_position(Vector3(world.x, game.CARPET_PLANE_Y, world.z))
	return point - game.TOUCH_CONTACT_OFFSET * 0.55 if touch else point

func pointer_button(point: Vector2, down: bool, touch: bool) -> void:
	if touch:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = point
		event.pressed = down
		root.push_input(event, true)
	else:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event, true)

func pointer_move(from: Vector2, to: Vector2, touch: bool) -> void:
	if touch:
		var event := InputEventScreenDrag.new()
		event.index = 0
		event.position = to
		event.relative = to - from
		root.push_input(event, true)
	else:
		var event := InputEventMouseMotion.new()
		event.position = to
		event.global_position = to
		event.relative = to - from
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(event, true)

func capture(label: String) -> void:
	if capture_folder.is_empty(): return
	game.soil._process(0.0)
	await RenderingServer.frame_post_draw
	var path := capture_folder.path_join(label + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Save rendered helper tumble " + label)
	print("GYM_HELPER_BONK_CAPTURE " + path)

func check_routed_input() -> void:
	if DisplayServer.get_name() == "headless": return
	for oblique: bool in [false, true]:
		game.set_camera_angle(oblique)
		for touch: bool in [false, true]:
			for tool: String in ["brush", "hammer"]:
				prepare()
				game.select_debris_tool(tool)
				await process_frame
				game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
				debris.set_physics_process(false)
				var point := helper_position()
				var from := screen_point(point - Vector3(0.34, 0, 0), touch)
				var to := screen_point(point + Vector3(0.26, 0, 0), touch)
				var label := tool + ("_touch" if touch else "_mouse") + ("_pitched" if oblique else "_top")
				check(not game.hud.blocks_point(from) and not game.hud.blocks_point(to), "Bonk route stays outside HUD: " + label)
				pointer_button(from, true, touch)
				pointer_move(from, to, touch)
				pointer_button(to, false, touch)
				check(hit_count() == 1 and tumbling(), "Actual viewport gesture knocks the helper once: " + label)
				advance(0.24)
				await capture(label + "_tumble")
				observe_roll(Vector3.RIGHT, label, true)
				if wait_until(func(): return state().get("helper_tumble_phase", "") == "getting_up", 5.0, "Routed helper reaches stand-up phase"):
					await capture(label + "_getting_up")
				wait_until(func(): return not tumbling(), 3.0, "Routed helper recovers")
				check(hit_count() == 1, "Recovery never repeats the released input: " + label)

func check_routed_speed() -> void:
	if DisplayServer.get_name() == "headless": return
	for oblique: bool in [false, true]:
		game.set_camera_angle(oblique)
		for touch: bool in [false, true]:
			for tool: String in ["brush", "hammer"]:
				var distances: Array[float] = []
				var speeds: Array[float] = []
				for elapsed_ms in [2000, 200]:
					prepare()
					game.select_debris_tool(tool)
					await process_frame
					game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
					debris.set_physics_process(false)
					var point := helper_position()
					var from := screen_point(point + Vector3(0.34, 0, 0), touch)
					var to := screen_point(point - Vector3(0.26, 0, 0), touch)
					var label := "%s %s %s %dms" % [tool, "touch" if touch else "mouse", "pitched" if oblique else "top", elapsed_ms]
					pointer_button(from, true, touch)
					# Supply an actual elapsed interval to the same routed handler
					# without adding wall-clock sleeps to this integration suite.
					game.stroke_time = Time.get_ticks_msec() - elapsed_ms
					pointer_move(from, to, touch)
					pointer_button(to, false, touch)
					check(hit_count() == 1 and tumbling(), "Timed viewport stroke starts one impact: " + label)
					speeds.append(float(state().get("helper_hit_speed", 0.0)))
					distances.append(float(finish_hit(label, true).path))
				check(distances[0] > 0.02 and distances[0] < 0.6 and distances[1] > 3.0, "%s %s %s routed slow and fast gestures give a nudge and a room-crossing roll" % [tool, "touch" if touch else "mouse", "pitched" if oblique else "top"])
				check(speeds[0] > 0.1 and speeds[1] > speeds[0] * 5.0, "The routed impact uses actual elapsed input time")

func run() -> void:
	root.size = Vector2i(844, 1000)
	root.title = "Gym helper bonk validation"
	if "--bonk-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		capture_folder = ProjectSettings.globalize_path("res://../artifacts/gym_helper_bonk")
		DirAccess.make_dir_recursive_absolute(capture_folder)
	var ledger: Node = root.get_node("ShopState")
	ledger_before = ledger._capture_state().duplicate(true)
	save_before = FileAccess.get_file_as_bytes(ledger._save_path) if FileAccess.file_exists(ledger._save_path) else PackedByteArray()
	game = load(GYM).instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await process_frame
	debris = game.debris_practice
	prepare()
	check(state().has_all(["helper_tumbling", "helper_hit_count", "helper_hit_cooldown", "helper_tumble_phase"]), "Controller exposes actual hit/recovery state for validation")
	check_contact_gates()
	check_swipe_speed()
	check_directional_hits()
	check_bin_rebound()
	await check_wall_reactions()
	check_return_around_props()
	check_independent_job()
	check_carried_conservation()
	check_pause_reset()
	await check_routed_input()
	await check_routed_speed()
	check(ledger._capture_state() == ledger_before, "Helper hits preserve production progress and wallet")
	var save_after := FileAccess.get_file_as_bytes(ledger._save_path) if FileAccess.file_exists(ledger._save_path) else PackedByteArray()
	check(save_after == save_before, "Helper hits preserve the production save bytes")
	game.free()
	current_scene = null
	var audio := root.get_node_or_null("GameAudio")
	if audio != null:
		audio._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		audio.free()
	await create_timer(0.12).timeout
	print("GYM_HELPER_BONK_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
