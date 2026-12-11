extends SceneTree
## Seeded coverage diagnostics / contact sheet. Use the pinned Mono wrapper.
const MudField = preload("res://scripts/gym_mud_field.gd")
var _frames := 0


func _initialize() -> void:
	_build.call_deferred()


func _validate(field: Dictionary, expected_count: int) -> void:
	assert(field.patches.size() == expected_count)
	assert(absf(field.actual_coverage - field.requested_coverage) < 0.015, "Coverage must match measured mud footprint area")
	assert(field.triangle_count == expected_count * 288)
	var world_polygons: Array[PackedVector2Array] = []
	for patch: Dictionary in field.patches:
		assert(patch.mesh.get_surface_count() == 1)
		assert(patch.mesh.get_aabb().position.y >= -0.0001)
		assert(patch.work_points.size() >= 8)
		assert(not Geometry2D.triangulate_polygon(patch.footprint).is_empty())
		for point: Vector3 in patch.work_points:
			assert(Geometry2D.is_point_in_polygon(Vector2(point.x, point.z), patch.footprint), "Work points must be inside the filled local contour")
		var world_polygon := PackedVector2Array()
		for point: Vector2 in patch.footprint:
			var world := point + Vector2(patch.position.x, patch.position.z)
			assert((field.bounds as Rect2).grow(0.001).has_point(world), "Mud must remain within carpet bounds")
			world_polygon.append(world)
		for other: PackedVector2Array in world_polygons:
			assert(Geometry2D.intersect_polygons(world_polygon, other).is_empty(), "Logical source masks must not overlap")
		world_polygons.append(world_polygon)
	print("Seed %d: %d blobs, requested %.3f measured %.3f, %d triangles" % [field.seed, expected_count, field.requested_coverage, field.actual_coverage, field.triangle_count])


func _build() -> void:
	var started := Time.get_ticks_usec()
	var cases := [[731, 0.18], [731, 0.38], [731, 0.68], [2947, 0.38]]
	var fields: Array[Dictionary] = []
	for value: Array in cases:
		var field := MudField.generate(value[0], value[1], 18)
		_validate(field, 18)
		fields.append(field)
	for count in [8, 18]:
		for coverage in [0.08, 0.82]: _validate(MudField.generate(1093, coverage, count), count)
	var repeated := MudField.generate(731, 0.38, 18)
	for index in 18:
		assert(fields[1].patches[index].position == repeated.patches[index].position)
		assert(fields[1].patches[index].footprint == repeated.patches[index].footprint)
	assert(fields[1].patches[0].position != fields[3].patches[0].position, "Changing seed must change actual layout")
	print("Mud field geometry/coverage/determinism checks passed in %.1f ms" % [float(Time.get_ticks_usec() - started) / 1000.0])
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var world := Node3D.new()
	root.add_child(world)
	var background := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("e2e8e5")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("dbe7ee")
	environment.ambient_light_energy = 0.8
	background.environment = environment
	world.add_child(background)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -25, 0)
	light.light_energy = 1.1
	world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 5.6
	camera.position = Vector3(0, 10, 3.2)
	world.add_child(camera)
	camera.look_at(Vector3(0, 0, 0.1))
	camera.current = true
	for index in fields.size():
		var origin := Vector3((float(index % 2) - 0.5) * 2.40, 0, (float(index / 2) - 0.5) * 3.65)
		var field: Dictionary = fields[index]
		var rug := MeshInstance3D.new()
		var rug_mesh := BoxMesh.new()
		rug_mesh.size = Vector3(2.0, 0.025, 3.0)
		var rug_material := StandardMaterial3D.new()
		rug_material.albedo_color = Color("d4c6aa")
		rug_material.roughness = 1.0
		rug_mesh.material = rug_material
		rug.mesh = rug_mesh
		rug.position = origin + Vector3(0, -0.015, 0)
		world.add_child(rug)
		for patch: Dictionary in field.patches:
			var instance := MeshInstance3D.new()
			instance.mesh = patch.mesh
			instance.position = origin + patch.position
			world.add_child(instance)
		_label(world, "%d%% COVERAGE · SEED %d" % [roundi(field.actual_coverage * 100.0), field.seed], origin + Vector3(0, 0, 1.68), 35)
	_label(world, "SEEDED ORGANIC MUD", Vector3(0, 0, -3.72), 60)
	_label(world, "Coherent noise · Filled blobs · Measured area", Vector3(0, 0, 3.75), 31)


func _label(parent: Node3D, caption: String, position: Vector3, font_size: int) -> void:
	var label := Label3D.new()
	label.text = caption
	label.font_size = font_size
	label.pixel_size = 0.0022
	label.modulate = Color("243b3d")
	label.outline_modulate = Color("e2e8e5")
	label.outline_size = 4
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = position
	parent.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	_frames += 1
	if _frames == 10:
		var output := ProjectSettings.globalize_path("res://../artifacts/gym_mud_field.png")
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		print("Mud field contact sheet saved: %s (error %d)" % [output, root.get_texture().get_image().save_png(output)])
		quit()
	return false
