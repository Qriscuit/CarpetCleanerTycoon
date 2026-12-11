extends SceneTree
## Model diagnostic / contact sheet. Always run through tools/run_godot.ps1.
## --headless prints geometry budgets. With a display it renders and exits.
const Models = preload("res://scripts/gym_debris_models.gd")
var _frames := 0


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var background := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("e4e9e5")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("dbe7ee")
	environment.ambient_light_energy = 0.72
	background.environment = environment
	world.add_child(background)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-57, -30, 0)
	light.light_energy = 1.15
	world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 3.65
	camera.position = Vector3(0, 4.3, 4.7)
	world.add_child(camera)
	camera.look_at(Vector3(0, 0, 0.55))
	camera.current = true
	var kinds := ["mud", "crystal", "crystal_cracked", "shard", "hair", "hair_loose", "dirt", "pile"]
	for i in kinds.size():
		var kind: String = kinds[i]
		var resource := Models.mesh(kind)
		var arrays := resource.surface_get_arrays(0)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		assert(resource.get_surface_count() == 1)
		assert(Models.mesh(kind) == resource, "Meshes must be cached")
		assert(resource.get_aabb().position.y >= -0.005, "Debris should sit above floor")
		print("%s: %d vertices / %d triangles / bounds %s" % [kind, vertices.size(), indices.size() / 3, resource.get_aabb()])
		var instance := MeshInstance3D.new()
		instance.mesh = resource
		instance.position = Vector3((float(i % 4) - 1.5) * 0.75, 0, (float(i / 4) - 1.0) * 0.72)
		world.add_child(instance)
		_label(world, kind, instance.position + Vector3(0, 0.015, 0.28))
	for i in 5:
		var kind: String = ["brush", "hammer", "roller", "vacuum", "grab"][i]
		var tool := Models.create_tool(kind)
		tool.position = Vector3((float(i) - 2.0) * 0.65, 0, 0.72)
		world.add_child(tool)
		_label(world, kind, tool.position + Vector3(0, 0.015, 0.40))
		var resource: Mesh = tool.get_child(0).mesh
		print("tool_%s: %d triangles" % [kind, resource.surface_get_array_index_len(0) / 3])
	var bin := Models.create_bin()
	bin.position = Vector3(-0.6, 0, 2.10)
	world.add_child(bin)
	_label(world, "open bin", bin.position + Vector3(0, 0.015, 0.29))
	var helper := Models.create_helper()
	helper.position = Vector3(0.6, 0, 2.10)
	helper.rotation.y = PI
	world.add_child(helper)
	assert(helper.has_node("Body") and helper.has_node("LeftFoot") and helper.has_node("RightFoot"))
	for prop: Node3D in [bin, helper]:
		var triangles := 0
		for child: MeshInstance3D in prop.get_children(): triangles += child.mesh.surface_get_array_index_len(0) / 3
		print("%s: %d triangles / %d surfaces" % [prop.name, triangles, prop.get_child_count()])
	_label(world, "cleaning helper", helper.position + Vector3(0, 0.015, 0.29))
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(5, 5)
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("d0d7cf")
	floor_material.roughness = 1.0
	floor_mesh.material = floor_material
	var floor_instance := MeshInstance3D.new()
	floor_instance.mesh = floor_mesh
	floor_instance.position.y = -0.003
	world.add_child(floor_instance)
	if DisplayServer.get_name() == "headless":
		print("Gym model geometry checks passed")
		quit()


func _label(parent: Node3D, caption: String, position: Vector3) -> void:
	var label := Label3D.new()
	label.text = caption
	label.font_size = 40
	label.pixel_size = 0.0016
	label.modulate = Color("25383e")
	label.outline_modulate = Color("e4e9e5")
	label.outline_size = 4
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = position
	parent.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	_frames += 1
	if _frames == 8:
		var output := ProjectSettings.globalize_path("res://../artifacts/gym_models_preview.png")
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		var result := root.get_texture().get_image().save_png(output)
		print("Model contact sheet saved: %s (error %d)" % [output, result])
		quit()
	return false
