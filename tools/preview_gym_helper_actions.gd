extends SceneTree
## Helper geometry/action contract and a standalone rendered contact sheet.
## Run through tools/run_godot.ps1 with -- --shop-test; --headless tests only.
const Models = preload("res://scripts/gym_debris_models.gd")
const SackVisual = preload("res://scripts/gym_sack_visual.gd")
var _frames := 0


func _initialize() -> void:
	_build.call_deferred()


func _validate() -> void:
	var helper := Models.create_helper()
	root.add_child(helper)
	assert(helper.get_child_count() == 10, "Five body parts and five permanently pooled tools")
	assert(helper.has_method("set_work_tool") and helper.has_method("animate_work") and helper.has_method("play_strike"))
	var copy := Models.create_helper()
	var total_triangles := 0
	var body_triangles := 0
	var tool_names := ["Brush", "Hammer", "Roller", "Vacuum", "Grab"]
	for child: MeshInstance3D in helper.get_children():
		assert(child.mesh.get_surface_count() == 1)
		assert(child.mesh == copy.get_node(NodePath(child.name)).mesh, "Helper geometry must be shared")
		var triangles := int(child.mesh.surface_get_array_index_len(0) / 3)
		total_triangles += triangles
		if child.name not in tool_names: body_triangles += triangles
		print("Helper %s: %d triangles" % [child.name, triangles])
	var kinds := ["brush", "hammer", "roller", "vacuum", "grab"]
	var states := ["brushing", "hammering", "rolling", "vacuuming", "gathering"]
	for i in kinds.size():
		helper.set_work_tool(kinds[i])
		helper.animate_work(states[i], 0.05)
		assert(helper.visual_state().visible_tool == kinds[i])
		var tool: MeshInstance3D = helper.get_node(kinds[i].capitalize())
		print("Helper active %s: %d triangles / 6 surfaces" % [kinds[i], body_triangles + tool.mesh.surface_get_array_index_len(0) / 3])
		helper.animate_work("walking", 0.05)
		assert(helper.visual_state().visible_tool == kinds[i])
	for state: String in ["carrying", "depositing"]:
		helper.animate_work(state, 0.05)
		assert(helper.visual_state().visible_tool == "grab")
	for state: String in ["idle", "waiting", "done"]:
		helper.animate_work(state, 0.05)
		assert(helper.visual_state().visible_tool.is_empty())
	for i in 20: helper.animate_work("done", 0.1)
	var settled_pose: Vector3 = helper.get_node("LeftArm").rotation
	for i in 20: helper.animate_work("done", 0.1)
	assert(helper.get_node("LeftArm").rotation.is_equal_approx(settled_pose), "Done pose must stop moving")
	helper.set_work_tool("hammer")
	helper.animate_work("hammering", 0.05)
	helper.play_strike()
	assert(is_zero_approx(helper.get_node("Hammer").rotation.x), "Actual damage event must put head at impact")
	for i in 6: helper.animate_work("hammering", 0.05)
	assert(is_equal_approx(helper.get_node("Hammer").rotation.x, 1.12))
	var ready_pose: Vector3 = helper.get_node("Hammer").rotation
	for i in 30: helper.animate_work("hammering", 0.1)
	assert(helper.get_node("Hammer").rotation.is_equal_approx(ready_pose), "No ghost strikes between actual hits")
	for i in 500:
		helper.set_work_tool(kinds[i % kinds.size()])
		helper.animate_work(states[i % states.size()], 0.016)
	assert(helper.get_child_count() == 10)
	for child: MeshInstance3D in helper.get_children():
		assert(child.mesh == copy.get_node(NodePath(child.name)).mesh)
	print("Helper geometry/action checks passed: %d pooled triangles, %d body triangles, 10 permanent mesh nodes" % [total_triangles, body_triangles])
	helper.free()
	copy.free()


func _build() -> void:
	_validate()
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var world := Node3D.new()
	root.add_child(world)
	var background := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("e4e9e5")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("dbe7ee")
	environment.ambient_light_energy = 0.75
	background.environment = environment
	world.add_child(background)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-57, -30, 0)
	light.light_energy = 1.15
	world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 2.15
	camera.position = Vector3(0, 4.2, 4.8)
	world.add_child(camera)
	camera.look_at(Vector3(0, 0, 0.13))
	camera.current = true
	var actions := [
		["BRUSH", "brush", "brushing", "mud"],
		["HAMMER", "hammer", "hammering", "crystal"],
		["ROLLER", "roller", "rolling", "hair"],
		["VACUUM", "vacuum", "vacuuming", "dirt"],
		["GATHER", "grab", "gathering", "shard"],
		["CARRY", "grab", "carrying", "sack"],
		["WALK TO JOB", "brush", "walking", ""],
		["DEPOSIT", "grab", "depositing", "sack"],
		["DONE", "", "done", ""],
	]
	for i in actions.size():
		var action: Array = actions[i]
		var helper := Models.create_helper()
		helper.position = Vector3((float(i % 3) - 1.0) * 0.67, 0, (float(i / 3) - 1.0) * 0.85)
		helper.rotation.y = PI + 0.25
		world.add_child(helper)
		helper.set_work_tool(action[1])
		for j in 8: helper.animate_work(action[2], 0.05)
		if action[2] == "hammering":
			helper.play_strike()
			for j in 3: helper.animate_work(action[2], 0.05)
		if action[3] == "sack":
			var sack := SackVisual.new()
			helper.add_child(sack)
			sack.scale = Vector3.ONE * 0.40
			sack.position = Vector3(0, 0.17, -0.14)
			sack.set_contents("dirt" if i == 5 else "shard", 24 if i == 5 else 12, 24 if i == 5 else 12)
			for j in 15: sack.animate_carried(0.05, Vector3.ZERO)
		elif not action[3].is_empty():
			var item := MeshInstance3D.new()
			item.mesh = Models.mesh(action[3])
			item.scale = Vector3.ONE * (0.43 if action[3] in ["crystal", "hair", "mud"] else 0.65)
			item.position = Vector3(0, 0.001, -0.18)
			helper.add_child(item)
		_label(world, action[0], helper.position + Vector3(0, 0.015, 0.37))
		var pad := MeshInstance3D.new()
		var pad_mesh := CylinderMesh.new()
		pad_mesh.top_radius = 0.275
		pad_mesh.bottom_radius = 0.275
		pad_mesh.height = 0.012
		pad_mesh.radial_segments = 32
		var pad_material := StandardMaterial3D.new()
		pad_material.albedo_color = Color("d0d9d1")
		pad_material.roughness = 1.0
		pad_mesh.material = pad_material
		pad.mesh = pad_mesh
		pad.position = helper.position + Vector3(0, -0.008, 0.05)
		world.add_child(pad)
	_label(world, "THE LITTLE GUY • EVERY CLEANING JOB", Vector3(0, 0.12, -1.30), 30)
	_label(world, "Reusable tools  •  Action-driven poses  •  No skeletal rig", Vector3(0, 0, 1.47), 24)


func _label(parent: Node3D, caption: String, position: Vector3, size: int = 33) -> void:
	var label := Label3D.new()
	label.text = caption
	label.font_size = size
	label.pixel_size = 0.0009
	label.modulate = Color("25383e")
	label.outline_modulate = Color("e4e9e5")
	label.outline_size = 4
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = position
	parent.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	_frames += 1
	if _frames == 10:
		var output := ProjectSettings.globalize_path("res://../artifacts/gym_helper_actions.png")
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		var result := root.get_texture().get_image().save_png(output)
		print("Helper action contact sheet saved: %s (error %d)" % [output, result])
		quit()
	return false
