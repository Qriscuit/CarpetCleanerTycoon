extends SceneTree
const RoomScene = preload("res://scenes/room/upgrade_room.tscn")
const RoomRules = preload("res://scripts/room_upgrades.gd")
var failures := 0
var checks := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		quit(2)
		return
	run.call_deferred()

func visible_stats(node: Node) -> Vector2i:
	var result := Vector2i.ZERO
	if node is Node3D and not node.is_visible_in_tree(): return result
	if node is MeshInstance3D and node.mesh != null:
		result.x = node.mesh.get_surface_count()
		for surface: int in result.x:
			var arrays: Array = node.mesh.surface_get_arrays(surface)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			result.y += (indices.size() if not indices.is_empty() else vertices.size()) / 3
	for child: Node in node.get_children(): result += visible_stats(child)
	return result

func run() -> void:
	var room := RoomScene.instantiate()
	var other := RoomScene.instantiate()
	root.add_child(room)
	root.add_child(other)
	other.position.x = 30
	check(room.layout != other.layout, "Room instances own independent layout resources")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 7
	camera.current = true
	var base: Dictionary = {}
	var badges: Dictionary = {}
	for category: String in room.CATEGORIES:
		base[category] = room.anchor_world(category)
		badges[category] = room.badge_anchor_world(category)
	var signals: Array[int] = [0]
	room.layout_changed.connect(func(): signals[0] += 1)
	var boxes := {
		"floor": Vector3(-1.82, 0.025, 0.48),
		"plants": Vector3(-1.94, 0.35, 2.42),
		"window": Vector3(0, 0.62, -2.64),
		"railings": Vector3(-2.17, 0.2, 0.4),
		"walls": Vector3(2.37, 0.85, -2.05),
	}
	for category: String in room.CATEGORIES:
		# Move the feature clear of the others so each transformed pick has
		# an unambiguous visible target, including a non-uniform rotated scale.
		room.layout.set(category + "_position", Vector3(-4, 0.15, 0.35))
		room.layout.set(category + "_rotation_degrees", Vector3(0, 13, 0))
		room.layout.set(category + "_scale", Vector3(1.12, 1.18, 0.94))
		var transform: Transform3D = room.layout.feature_transform(category)
		check(room.anchor_world(category).is_equal_approx(transform * base[category]), category + " anchor follows its feature")
		check(room.badge_anchor_world(category).is_equal_approx(transform * badges[category]), category + " badge follows its feature")
		for unchanged: String in room.CATEGORIES:
			if unchanged != category:
				check(room.anchor_world(unchanged).is_equal_approx(base[unchanged]), "An edited feature does not move " + unchanged)
		var target: Vector3 = transform * boxes[category]
		camera.position = target + Vector3(0, 6, 4)
		camera.look_at(target)
		var picked: String = room.pick_upgrade(camera, camera.unproject_position(target))
		check(picked == category, "Transformed pick selects " + category + ", received " + picked)
		var bounds: AABB = room.geometry_fit_bounds_local()
		check(bounds.has_point(target), "Camera bounds contain adjusted " + category)
		check(other.layout.get(category + "_position") == Vector3.ZERO, "Layout edit does not leak to another room")
		room.layout.set(category + "_position", Vector3.ZERO)
		room.layout.set(category + "_rotation_degrees", Vector3.ZERO)
		room.layout.set(category + "_scale", Vector3.ONE)
	check(signals[0] == 30, "Every property edit emits exactly one layout refresh")
	camera.position = Vector3(0, 7, 3)
	camera.look_at(Vector3.ZERO)
	for point: Vector3 in [Vector3.ZERO, Vector3(0.95, 0.067, 1.55), Vector3(-0.98, 0.067, -1.58)]:
		check(room.pick_upgrade(camera, camera.unproject_position(point)) == "", "Rug body/fringe remains protected")
	room.layout.window_rotation_degrees.y = 12
	room.layout.window_position = Vector3(0.2, 0.08, -0.2)
	var aperture: Dictionary = room.window_clear_aperture_world()
	var window: Node3D = room.get_node("Window")
	check(aperture.center.is_equal_approx(window.to_global(Vector3(0, 0.68, -2.64))), "Aperture center uses the feature transform")
	check(aperture.normal.is_equal_approx(-window.global_basis.z.normalized()), "Aperture exit direction follows yaw")
	var open_bounds: AABB = room.geometry_fit_bounds_local(true)
	room.set_window_open_amount(1)
	for tier: int in range(4):
		for side: String in ["LeftHinge", "RightHinge"]:
			var model: MeshInstance3D = room.get_node("Window/Tier%d/%s/BakedModel" % [tier, side])
			var box := model.mesh.get_aabb()
			for corner: int in range(8):
				check(open_bounds.has_point(room.to_local(model.to_global(box.get_endpoint(corner)))), "Departure fit contains open casement geometry")
	room.set_window_open_amount(0)
	for tier: int in range(4):
		var levels: Dictionary = {}
		for category: String in room.CATEGORIES:
			levels[category] = 0 if tier == 0 else RoomRules.visual_milestones(category)[tier - 1]
		room.set_levels(levels)
		var stats := visible_stats(room)
		check(stats.x <= 58, "Room tier %d stays under the 58-surface budget" % tier)
		print("DIORAMA_TIER ", tier, " surfaces=", stats.x, " triangles=", stats.y)
	room.free()
	other.free()
	camera.free()
	print("DIORAMA_LAYOUT_VALIDATION ", checks, " checks, ", failures, " failures")
	quit(0 if failures == 0 else 1)
