extends SceneTree
## Deterministic tumble/pose checks and a rendered timing contact sheet.
## Run pinned wrapper with -- --shop-test; add --headless for checks only.
const Tumble := preload("res://scripts/gym_helper_tumble.gd")
const Models := preload("res://scripts/gym_debris_models.gd")
var checks := 0
var failures := 0
var frames := 0


func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Helper tumble preview requires -- --shop-test")
		quit(2)
		return
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("HELPER TUMBLE: " + message)


func tree_count(node: Node) -> int:
	var count := 1
	for child in node.get_children(): count += tree_count(child)
	return count


func _run() -> void:
	var reference_landings: Array[Vector3] = []
	for step: float in [1.0 / 30.0, 1.0 / 60.0, 0.1]:
		var previous_distance := -1.0
		for power: float in [0.03, 0.30, 0.65, 1.0]:
			var motion := Tumble.new()
			motion.start(Vector3(0, Tumble.FLOOR_Y, 0), Vector3(0.6, 0, -0.8), power, 0.4)
			var tilt := 0.0
			var bounds_ok := true
			var low_roll := true
			for frame in ceili(4.0 / step):
				motion.tick(step)
				bounds_ok = bounds_ok and motion.position.is_finite() and motion.rotation.is_finite()
				bounds_ok = bounds_ok and motion.space_bounds.grow(0.00001).has_point(Vector2(motion.position.x, motion.position.z)) and motion.position.y >= Tumble.FLOOR_Y - 0.00001
				var torso := motion.position + Basis.from_euler(motion.rotation) * Tumble.BODY_CENTER
				low_roll = low_roll and torso.y <= Tumble.FLOOR_Y + Tumble.BODY_RADIUS + Tumble.BODY_HALF_SPAN + 0.019 and torso.y >= Tumble.FLOOR_Y + Tumble.BODY_RADIUS - 0.001 and motion.ground_lift <= 0.01801 and is_zero_approx(motion.velocity.y)
				tilt = maxf(tilt, Vector2(motion.rotation.x, motion.rotation.z).length())
				if not motion.active: break
			check(not motion.active and motion.elapsed <= 3.80, "Every strength/frame rate recovers within the bounded wall-reaction lifetime")
			check(motion.path_distance > previous_distance + 0.10, "Each stronger contact travels farther than the previous contact")
			previous_distance = motion.path_distance
			if power < 0.1:
				check(motion.path_distance > 0.04 and motion.path_distance < 0.25 and motion.elapsed < 1.0 and motion.bounce_count == 0, "Gentle contact gives a short nudge and quick recovery")
				check(tilt < 0.5, "A gentle nudge leans the helper without a full somersault")
			elif power >= 0.99:
				check(motion.wall_bounce_count >= 1 and motion.bounce_count == motion.wall_bounce_count, "A fast swipe reaches and rebounds from an actual room wall")
				check(motion.path_distance > 3.0 and motion.max_displacement > 1.8 and tilt > 1.0, "A fast swipe sends the helper rolling across the room")
			else:
				check(motion.path_distance > 0.5 and motion.path_distance < 7.0, "Intermediate contact produces intermediate floor travel")
			check(low_roll, "The torso rolls close to the floor without a vertical launch or high arc")
			check(bounds_ok, "Every contact strength stays finite and inside the room")
			check(motion.position.is_equal_approx(motion.floor_position) and motion.rotation.is_equal_approx(Vector3(0, 0.4, 0)), "Recovery puts feet on the carpet and restores facing")
			if is_equal_approx(step, 1.0 / 30.0):
				reference_landings.append(motion.floor_position)
			else:
				# Explicit order avoids comparing distinct strengths at an edge.
				var sample: int = [0.03, 0.30, 0.65, 1.0].find(power)
				check(motion.floor_position.distance_to(reference_landings[sample]) < 0.025, "30 Hz, 60 Hz and coarse clocks agree at every contact strength")
	_check_wall_reactions()
	var edge := Tumble.new()
	edge.start(Vector3(1.60, Tumble.FLOOR_Y, -2.02), Vector3(1, 0, -1), 1.5, -0.2)
	for frame in 180: edge.tick(1.0 / 60.0)
	check(not edge.active and edge.travel_bounds.grow(0.00001).has_point(Vector2(edge.floor_position.x, edge.floor_position.z)) and edge.wall_bounce_count > 0, "A hit beside the room edge rebounds and recovers inside bounds")
	var fringe := Vector3(1.28, Tumble.FLOOR_Y, 1.84)
	edge.start(fringe, Vector3(0, 0, 1), 1.0, 0.3)
	check(edge.position.is_equal_approx(fringe), "A hit on the outer fringe preserves the exact initial contact position")
	for frame in 180: edge.tick(1.0 / 60.0)
	check(not edge.active and edge.floor_position.z < fringe.z and edge.wall_bounce_count > 0, "A launch from the carpet fringe reaches the room wall and rebounds")
	edge.start(Vector3.ZERO, Vector3.RIGHT, 1.0, 0.0)
	edge.tick(0.1)
	check(edge.floor_position.x > 0.60 and absf(edge.floor_position.z) < 0.001 and edge.ground_lift <= 0.01801, "Initial launch moves far in the exact stroke direction and stays low")
	var frozen := edge.position
	edge.tick(0.0)
	check(edge.position == frozen, "A clock that does not advance cannot move the tumble")
	edge.reset()
	check(not edge.active and edge.phase == "idle" and edge.velocity == Vector3.ZERO, "Reset cancels launch and recovery state")
	edge.start(Vector3.ZERO, Vector3.RIGHT, 9.0, 0.0)
	check(is_equal_approx(edge.velocity.length(), Tumble.MAX_LAUNCH_SPEED), "Extreme contact strengths are capped at the fast-swipe launch speed")
	var prop := Tumble.new()
	prop.configure_space(Tumble.DEFAULT_BOUNDS, PackedVector3Array([Vector3(0.75, 0.0, 0.20)]))
	prop.start(Vector3(0, Tumble.FLOOR_Y, 0), Vector3.RIGHT, 1.0, 0.0)
	for frame in 12: prop.tick(1.0 / 60.0)
	check(prop.obstacle_bounce_count == 1 and prop.velocity.x < 0.0, "A solid bin/plant circle reflects the slide on contact")
	check(prop.floor_position.distance_to(Vector3(0.75, Tumble.FLOOR_Y, 0)) > 0.20 + Tumble.COLLISION_RADIUS, "Prop rebound leaves the helper outside the expanded physical footprint")
	var overlapping := Vector3(0.50, Tumble.FLOOR_Y, 0)
	prop.start(overlapping, Vector3.LEFT, 1.0, 0.0)
	check(prop.position.is_equal_approx(overlapping), "A helper already beside the bin is not popped out at impact")
	prop.tick(0.1)
	check(prop.floor_position.x < overlapping.x and prop.obstacle_bounce_count == 0, "An initially overlapping prop lets the helper exit naturally")
	var corner_pot := Vector3(1.746, 2.178, 0.167)
	var corner := Tumble.new()
	corner.configure_space(Tumble.DEFAULT_BOUNDS, PackedVector3Array([corner_pot]))
	var corner_clear := true
	var corner_hit := false
	for row in 6:
		corner.start(Vector3(0.9, Tumble.FLOOR_Y, 2.32 + float(row) * 0.01), Vector3.RIGHT, 1.5, 0.0)
		for frame in 240:
			corner.tick(1.0 / 60.0)
			var separation := Vector2(corner.floor_position.x - corner_pot.x, corner.floor_position.z - corner_pot.y).length()
			corner_clear = corner_clear and separation >= corner_pot.z + Tumble.COLLISION_RADIUS - 0.0001
			corner_clear = corner_clear and corner.travel_bounds.grow(0.00001).has_point(Vector2(corner.floor_position.x, corner.floor_position.z))
			corner_hit = corner_hit or corner.obstacle_bounce_count > 0
	check(corner_hit and corner_clear, "A pot against the front/right rails cannot trap or overlap the rolling helper, including at recovery")
	var helper := Models.create_helper()
	root.add_child(helper)
	helper.scale = Vector3.ONE * Tumble.VISUAL_SCALE
	helper.set_outfit("phoenix")
	helper.set_work_tool("hammer")
	helper.animate_work("hammering", 0.1)
	var nodes := tree_count(helper)
	var wardrobe: Dictionary = helper.visual_state().wardrobe
	helper.animate_tumble("tumbling", 0.15, 0.0, 0.1)
	check(helper.visual_state().tumbling and helper.visual_state().visible_tool.is_empty(), "A tumbling helper hides its working tool")
	check(helper.get_node("LeftArm").rotation.length() > 0.5 and helper.get_node("RightFoot").rotation.length() > 0.5, "Existing limbs visibly flail")
	for frame in 30: helper.animate_tumble("getting_up", 0.8, float(frame) / 30.0, 1.0 / 60.0)
	helper.end_tumble()
	check(not helper.visual_state().tumbling and helper.visual_state().visible_tool == "hammer", "Recovery restores the reserved working tool")
	helper.animate_tumble("tumbling", 0.15, 0.0, 0.1, 0.03)
	var gentle_pose: float = helper.get_node("LeftArm").rotation.length() + helper.get_node("RightFoot").rotation.length()
	helper.end_tumble()
	helper.animate_tumble("tumbling", 0.15, 0.0, 0.1, 1.0)
	var hard_pose: float = helper.get_node("LeftArm").rotation.length() + helper.get_node("RightFoot").rotation.length()
	check(gentle_pose < hard_pose * 0.40, "A weak nudge uses restrained limbs while a hard swipe flails")
	helper.end_tumble()
	check(tree_count(helper) == nodes and helper.visual_state().wardrobe.pooled_meshes == wardrobe.pooled_meshes and helper.visual_state().outfit_id == "phoenix", "Tumbling preserves pooled outfits and effects without new nodes")
	helper.free()
	print("GYM_HELPER_TUMBLE_CHECKS %d checks, %d failures" % [checks, failures])
	if failures > 0 or DisplayServer.get_name() == "headless":
		quit(1 if failures > 0 else 0)
		return
	_build_preview()


func _check_wall_reactions() -> void:
	for speed: float in [Tumble.WALL_SPRING_THRESHOLD - 0.10, Tumble.WALL_SPRING_THRESHOLD + 0.10, 7.0]:
		var motion := Tumble.new()
		var direction := Vector3(-1.0, 0.0, 0.38).normalized()
		var origin := Vector3(motion.travel_bounds.position.x + 0.006, Tumble.FLOOR_Y, 0.0)
		var power := (speed - Tumble.MIN_LAUNCH_SPEED) / (Tumble.MAX_LAUNCH_SPEED - Tumble.MIN_LAUNCH_SPEED)
		motion.start(origin, direction, power, 0.4)
		for frame in 120:
			motion.tick(1.0 / 240.0)
			if motion.phase != "tumbling": break
		var high := speed > Tumble.WALL_SPRING_THRESHOLD
		check(motion.phase == ("wall_spring" if high else "wall_splat"), "The actual wall contact speed chooses spring or flat splat around the threshold")
		check(motion.velocity == Vector3.ZERO and motion.wall_normal == Vector3.RIGHT, "Wall contact stops sideways drift and holds a clear inward normal")
		check(absf(motion.last_wall_speed - speed) < 0.10, "Wall threshold uses measured remaining speed instead of original swipe strength")
		if high:
			var contact_speed := motion.last_wall_speed
			for frame in 120:
				motion.tick(1.0 / 240.0)
				if motion.phase == "tumbling": break
			check(motion.spring_count == 1 and motion.splat_count == 0 and motion.velocity.x >= Tumble.MIN_SPRING_SPEED - 0.001, "Above-threshold impact springs strongly back into the room")
			check(absf(motion.velocity.z) < 0.00001 and is_zero_approx(motion.velocity.y), "A glancing trampoline hit launches square to the wall without sideways or airborne motion")
			check(motion.velocity.length() > contact_speed or is_equal_approx(motion.velocity.length(), Tumble.MAX_LAUNCH_SPEED), "The trampoline adds a readable kick, capped at the maximum speed")
		else:
			var saw_fall := false
			var saw_prone := false
			var no_rebound := true
			for frame in 240:
				motion.tick(1.0 / 240.0)
				saw_fall = saw_fall or motion.phase == "wall_fall"
				saw_prone = saw_prone or (motion.phase == "wall_fall" and absf(Basis.from_euler(motion.rotation).y.y) < 0.10)
				no_rebound = no_rebound and motion.velocity.length() < 0.00001
				if motion.phase == "getting_up": break
			check(saw_fall and saw_prone and motion.phase == "getting_up", "Below-threshold impact goes flat on the wall, falls onto the floor, then gets up")
			check(no_rebound and motion.spring_count == 0 and motion.splat_count == 1 and motion.wall_bounce_count == 0, "A soft wall hit has no ricochet or trampoline energy")
		for frame in 1000:
			motion.tick(1.0 / 240.0)
			if not motion.active: break
		check(not motion.active and motion.elapsed < 3.8, "Wall reactions finish and restore an upright helper within a bounded time")


func _build_preview() -> void:
	root.size = Vector2i(1080, 720)
	root.content_scale_size = Vector2i(1080, 720)
	root.title = "Helper tumble · motion preview (test save)"
	var world := Node3D.new()
	root.add_child(world)
	var background := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("dfe9e3")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.80
	background.environment = environment
	world.add_child(background)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 3.75
	camera.position = Vector3(0, 4.0, 1.865)
	world.add_child(camera)
	camera.look_at(Vector3(0, 0.2, 0))
	camera.current = true
	var times := [0.08, 0.30, 0.78, 1.50, 2.10, 2.40]
	for i in times.size():
		var motion := Tumble.new()
		motion.start(Vector3(0, Tumble.FLOOR_Y, 0), Vector3(0.7, 0, -0.7), 1.0, 0.0)
		var helper := Models.create_helper()
		world.add_child(helper)
		helper.scale = Vector3.ONE * Tumble.VISUAL_SCALE
		helper.set_work_tool("brush")
		for step in roundi(times[i] * 120.0):
			motion.tick(1.0 / 120.0)
			if motion.active: helper.animate_tumble(motion.phase, motion.progress, motion.recovery_progress, 1.0 / 120.0, motion.impact_strength, motion.wall_normal, motion.wall_reaction_progress)
			else: helper.end_tumble()
		var origin := Vector3((float(i % 3) - 1.0) * 0.90, 0, (float(i / 3) - 0.5) * 1.35)
		helper.position = origin + Vector3(0.0, motion.position.y, 0.0)
		helper.rotation = motion.rotation
		var pad := MeshInstance3D.new()
		var shape := CylinderMesh.new()
		shape.top_radius = 0.32
		shape.bottom_radius = 0.32
		shape.height = 0.015
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("b7cfc2")
		shape.material = material
		pad.mesh = shape
		pad.position = origin
		world.add_child(pad)
		var label := Label3D.new()
		label.text = "%d ms · %s" % [roundi(times[i] * 1000), motion.phase.replace("_", " ")]
		label.position = origin + Vector3(0, 0.0, 0.48)
		label.modulate = Color("263e38")
		label.pixel_size = 0.0010
		label.font_size = 28
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		world.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	frames += 1
	if frames == 10:
		var output := ProjectSettings.globalize_path("res://../artifacts/gym_helper_tumble.png")
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		var error := root.get_texture().get_image().save_png(output)
		print("GYM_HELPER_TUMBLE_PREVIEW %s (error%d)" % [output, error])
		quit(0 if error == OK else 1)
	return false
