extends SceneTree
## Render through the pinned wrapper with -- --shop-test. The default sheet
## retains the original five looks. Add --adventure-outfits for the next five;
## --mythic-outfits selects the legendary collection. --outfit-poses and
## --outfit-rear-views write inspection sheets; --outfit-effects-loop captures
## 90 rendered animation frames for the legendary effect reel.
const Wardrobe = preload("res://scripts/avatar_wardrobe.gd")
const HelperModels = preload("res://scripts/gym_debris_models.gd")
const IDS := ["none", "teacher", "cleaner", "gardener", "casual"]
const ADVENTURE_IDS := ["astronaut", "aviator", "diver", "ranger", "racer"]
const MYTHIC_IDS := ["phoenix", "storm", "void", "verdant", "astral"]
var previews: Array[SubViewport] = []
var _ids: Array[String] = []
var _capture_path := ""
var _frames := 0
var _root_world: Node3D
var _effect_loop := false
var _animated_wardrobes: Array = []


func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Outfit preview requires --shop-test.")
		quit(2)
		return
	_build.call_deferred()


func _orange(avatar: Node3D) -> void:
	for mesh: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("f28c28")
		material.roughness = 0.7
		mesh.material_override = material


func _studio(parent: Node, width: float, target: Vector3) -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("e4e9e5")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_energy = 0.70
	settings.ambient_light_color = Color("e2e9ef")
	environment.environment = settings
	parent.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40,-145,0)
	light.light_energy = 1.1
	parent.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = width
	camera.position = target + Vector3(0,0.40,-8)
	parent.add_child(camera)
	camera.look_at(target)
	camera.current = true


func _avatar(parent: Node, id: String, rig: bool = false, pose: String = "") -> Node3D:
	var avatar: Node3D = load("res://assets/character/avatar_rig.glb" if rig else "res://assets/character/avatar.glb").instantiate()
	parent.add_child(avatar)
	_orange(avatar)
	var wardrobe := Wardrobe.new()
	wardrobe.setup_avatar(avatar)
	wardrobe.set_outfit(id)
	wardrobe.advance_effects(0.72)
	avatar.set_meta("wardrobe", wardrobe)
	if rig:
		var animation: AnimationPlayer = avatar.find_children("*", "AnimationPlayer", true, false)[0]
		animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for key: StringName in animation.get_animation_list():
			if str(key).ends_with(pose):
				animation.play(key)
				animation.advance({"run":0.23,"ride":0.15,"dust_off":0.60,"climb":0.50}.get(pose,0.0))
				break
	print("%s %s: %s" % ["rig" if rig else "static",id,str(wardrobe.debug_stats())])
	return avatar


func _build() -> void:
	var args := OS.get_cmdline_user_args()
	var adventure := "--adventure-outfits" in args
	var mythic := "--mythic-outfits" in args
	_effect_loop = "--outfit-effects-loop" in args
	if _effect_loop: mythic = true
	var pose_mode := "--outfit-poses" in args
	var rear_mode := "--outfit-rear-views" in args
	_ids.assign(MYTHIC_IDS if mythic else (ADVENTURE_IDS if adventure else IDS))
	var basename := "avatar_mythic_outfits" if mythic else ("avatar_adventure_outfits" if adventure else "avatar_outfits")
	if pose_mode:
		basename = basename + "_poses" if mythic or adventure else "avatar_outfit_poses"
	elif rear_mode:
		basename += "_rear"
	_capture_path = ProjectSettings.globalize_path("res://../artifacts/" + basename + ".png")
	root.size = Vector2i(1600,1300)
	root.content_scale_size = Vector2i(1600,1300)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	_root_world = Node3D.new()
	root.add_child(_root_world)
	if _effect_loop:
		root.size = Vector2i(1600,600)
		root.content_scale_size = Vector2i(1600,600)
		_studio(_root_world, 12.0, Vector3(0,1.15,0))
		for index in _ids.size():
			var actor := _avatar(_root_world,_ids[index])
			actor.position.x = (2.0-float(index))*2.35
			actor.rotation.y = -0.22
			_animated_wardrobes.append(actor.get_meta("wardrobe"))
			_label(_ids[index].to_upper(),Vector3(actor.position.x,-0.25,0))
		_label("THE LEGENDARY COLLECTION",Vector3(0,2.9,0))
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://../build/mythic-effect-frames"))
		if DisplayServer.get_name() == "headless": quit()
		return
	var pitch := 2.35 if mythic else 1.48
	var top := 2.0 if mythic else 1.60
	_studio(_root_world, 12.7 if mythic else (9.9 if pose_mode else 8.7), Vector3(0,0.6 if mythic else (0.55 if pose_mode else 0.75),0))
	if pose_mode:
		for row in 3:
			var pose: String = ["ride","dust_off","climb"][row]
			for index in _ids.size():
				var avatar := _avatar(_root_world,_ids[index],true,pose)
				avatar.position = Vector3((2.0-float(index))*pitch,top-float(row)*(2.65 if mythic else 2.40),0)
				avatar.rotation.y = -0.60
				if row == 0: _label(_ids[index].to_upper(), Vector3(avatar.position.x,4.50 if mythic else 3.95,0))
		_label("SKINNED OUTFITS • SEATED / DUSTING / CLIMBING",Vector3(0,5.0 if mythic else 4.45,0))
		if DisplayServer.get_name() == "headless": quit()
		return
	for index in _ids.size():
		var id: String = _ids[index]
		var avatar := _avatar(_root_world,id)
		avatar.position = Vector3((2.0-float(index))*pitch,top,0)
		avatar.rotation.y = PI - 0.22 if rear_mode else -0.22
		_label(id.to_upper(),Vector3(avatar.position.x,top-0.17,0))
		var rig := _avatar(_root_world,id,true,"run")
		rig.position = Vector3(avatar.position.x,-0.65 if mythic else -0.72,0)
		rig.rotation.y = PI - 0.70 if rear_mode else -0.22
		var helper := HelperModels.create_helper()
		_root_world.add_child(helper)
		helper.position = Vector3(avatar.position.x,-3.10 if mythic else -2.35,0)
		helper.scale = Vector3.ONE*4.2
		helper.rotation.y = PI - 0.44 if rear_mode else -0.22
		helper.set_outfit(id)
		helper.set_work_tool("brush" if index%2 == 0 else "")
		for frame in 5: helper.animate_work("brushing" if index%2 == 0 else "walking",0.05)
		print("helper %s: %s" % [id,str(helper.visual_state().wardrobe)])
		if rear_mode: continue
		var viewport := SubViewport.new()
		viewport.size = Vector2i(512,512)
		viewport.own_world_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(viewport)
		previews.append(viewport)
		var studio := Node3D.new()
		viewport.add_child(studio)
		_studio(studio,3.05 if mythic else 2.55,Vector3(0,1.15 if mythic else 1.10,0))
		var thumb := _avatar(studio,id)
		thumb.rotation.y = -0.22
	_label("REAR • RUNNING THREE-QUARTER • HELPER REAR" if rear_mode else "HOME • RUNNING RIG • WORKING HELPER",Vector3(0,4.6 if mythic else 4.0,0))
	if DisplayServer.get_name() == "headless":
		print("Outfit construction checks completed")
		quit()


func _label(text: String, position: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 54
	label.pixel_size = 0.0022
	label.modulate = Color("25383e")
	label.outline_modulate = Color("e4e9e5")
	label.outline_size = 4
	label.position = position
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_root_world.add_child(label)


func _process(_delta: float) -> bool:
	if DisplayServer.get_name() == "headless": return false
	_frames += 1
	if _effect_loop:
		for wardrobe in _animated_wardrobes: wardrobe.advance_effects(1.0/30.0)
		if _frames > 12:
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../build/mythic-effect-frames/frame_%03d.png" % (_frames-13)))
		if _frames == 102:
			print("Legendary effect reel: 90 rendered frames saved")
			quit()
		return false
	if _frames == 12:
		DirAccess.make_dir_recursive_absolute(_capture_path.get_base_dir())
		root.get_texture().get_image().save_png(_capture_path)
		for index in previews.size():
			var thumb_path := ProjectSettings.globalize_path("res://assets/character/thumbnails/outfit_"+_ids[index]+".png")
			previews[index].get_texture().get_image().save_png(thumb_path)
		print("Outfit contact sheet saved: "+_capture_path)
		quit()
	return false
