extends SceneTree
## Pooled impact checks plus a small rendered impact timing reference.
## tools/run_godot.ps1 --path CarpetToy --script ../tools/preview_gym_crystal_sparks.gd -- --shop-test
const Sparks := preload("res://scripts/gym_crystal_hit_vfx.gd")
const Models := preload("res://scripts/gym_debris_models.gd")
var failures := 0
var frames := 0


func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Crystal spark preview requires -- --shop-test")
		quit(2)
		return
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var effect := Sparks.new()
	root.add_child(effect)
	_check(effect.stats().active == 0, "No impact is visible before a hit")
	effect.burst(Vector3.ZERO)
	_check(effect.stats().active == 1, "A strike creates one impact")
	effect.tick(0.10)
	_check(effect.stats().active == 1, "Rays remain after the initial flash")
	effect.tick(Sparks.LIFETIME)
	_check(effect.stats().active == 0, "Every impact expires")
	for i in 60: effect.burst(Vector3(float(i % 3) * 0.1, 0.2, 0))
	_check(effect.stats().active == Sparks.BURST_CAPACITY, "Rapid simultaneous impacts stay bounded")
	_check(effect.get_child_count() == 1 and effect.stats().pooled_instances == 42, "Impacts reuse one 42-instance batch")
	effect.reset()
	_check(effect.stats().active == 0 and effect.stats().bursts_emitted == 0, "Reset clears all previous impacts")
	effect.burst(Vector3(INF, 0, 0))
	_check(effect.stats().active == 0, "Invalid hit coordinates are ignored")
	effect.free()
	print("CRYSTAL SPARK CHECKS: %d failures" % failures)
	if failures > 0 or DisplayServer.get_name() == "headless":
		quit(1 if failures > 0 else 0)
		return
	_build_preview()


func _build_preview() -> void:
	root.size = Vector2i(1050, 450)
	root.title = "Crystal hit sparks · timing preview (test save)"
	var world := Node3D.new()
	root.add_child(world)
	var background := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("303d3c")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.8
	background.environment = environment
	world.add_child(background)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 2.65
	camera.position = Vector3(0, 3, 3)
	world.add_child(camera)
	camera.look_at(Vector3.ZERO)
	camera.current = true
	var times := [0.0, 0.055, 0.12, 0.20]
	for i in times.size():
		var origin := Vector3((float(i) - 1.5) * 0.62, 0, 0)
		var crystal := MeshInstance3D.new()
		crystal.mesh = Models.mesh("crystal")
		crystal.scale = Vector3.ONE * 0.65
		crystal.position = origin
		world.add_child(crystal)
		var sparks := Sparks.new()
		world.add_child(sparks)
		sparks.burst(origin + Vector3(0, 0.22, 0.0))
		sparks.tick(times[i])
		var label := Label3D.new()
		label.text = "%d ms" % roundi(times[i] * 1000)
		label.position = origin + Vector3(0, 0.0, 0.35)
		label.pixel_size = 0.0018
		label.font_size = 28
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		world.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	frames += 1
	if frames == 10:
		var output := ProjectSettings.globalize_path("res://../artifacts/gym_crystal_sparks.png")
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		var error := root.get_texture().get_image().save_png(output)
		print("CRYSTAL SPARK PREVIEW: %s (error %d)" % [output, error])
		quit(0 if error == OK else 1)
	return false
