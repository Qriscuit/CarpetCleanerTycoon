extends SceneTree
## Actual 3D outfit pooling and untouched dressed helper jobs. Run the pinned
## Mono wrapper with -- --shop-test; --outfit-capture saves rendered PNGs.
const GYM := "res://scenes/test/rug_cleaning_gym.tscn"
const Models = preload("res://scripts/gym_debris_models.gd")
const Wardrobe = preload("res://scripts/avatar_wardrobe.gd")
const OutfitModels = preload("res://scripts/avatar_outfit_models.gd")
const Catalog = preload("res://scripts/avatar_catalog.gd")
const NEW_OUTFITS := ["phoenix", "storm", "void", "verdant", "astral"]
const AVATAR_TRIANGLE_BUDGET := 5500
const HELPER_TRIANGLE_BUDGET := 2000
const ACTIONS := {"brush":"brushing", "hammer":"hammering", "roller":"rolling", "vacuum":"vacuuming", "grab":"gathering"}
var checks := 0
var failures := 0
var game: Node
var debris: Node
var helper: Node3D
var ledger: Node
var save_path := ""
var production_before: Dictionary
var saved_before: Dictionary
var bytes_before: PackedByteArray
var folder := ""
var captures: Dictionary = {}
var timings: Dictionary = {}
var helper_meshes_before: Dictionary = {}
var triangle_counts: Dictionary = {}

func outfit_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: Dictionary in Catalog.OUTFITS: ids.append(str(entry.id))
	return ids

func capture_action(id: String) -> String:
	return str(ACTIONS.values()[maxi(0, OutfitModels.IDS.find(id)) % ACTIONS.size()])

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Helper outfit validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("HELPER OUTFITS: " + label)

func production_only() -> Dictionary:
	var data: Dictionary = ledger._capture_state().duplicate(true)
	data.erase("appearance")
	return data

func resources(actor: Node) -> Dictionary:
	var result: Dictionary = {}
	for node: Node in actor.find_children("*", "Node", true, false):
		var row: Array = [node.get_instance_id()]
		if node is MeshInstance3D:
			var mesh := node as MeshInstance3D
			row.append(mesh.mesh.get_instance_id() if mesh.mesh != null else 0)
			for surface in mesh.mesh.get_surface_count() if mesh.mesh != null else 0:
				var material := mesh.get_active_material(surface)
				row.append(material.get_instance_id() if material != null else 0)
		elif node is MultiMeshInstance3D:
			# Preset mesh/material references may switch among cached effects.
			# The batch nodes and their fixed instance pools never change.
			var batch := node as MultiMeshInstance3D
			row.append(batch.multimesh.get_instance_id())
			row.append(batch.multimesh.instance_count)
		result[str(actor.get_path_to(node))] = row
	return result

func shared_meshes(a: Node, b: Node) -> bool:
	for mesh: MeshInstance3D in a.find_children("*", "MeshInstance3D", true, false):
		var other := b.get_node_or_null(a.get_path_to(mesh)) as MeshInstance3D
		if other == null or mesh.mesh != other.mesh: return false
	return true

func mesh_ids(actor: Node) -> Dictionary:
	var result: Dictionary = {}
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		result[str(actor.get_path_to(mesh))] = mesh.mesh.get_instance_id()
	return result

func geometry_signature(actor: Node) -> int:
	var positions: Array = []
	for mesh: MeshInstance3D in actor.find_children("Outfit_*", "MeshInstance3D", true, false):
		if mesh.visible:
			positions.append(mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	return hash(positions)

func visible_clothes(actor: Node) -> int:
	var count := 0
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		if mesh.get_parent() != actor and mesh.is_visible_in_tree(): count += 1
	return count

func effect_resources(effects: Node3D) -> Dictionary:
	var result: Dictionary = {}
	for batch: MultiMeshInstance3D in effects.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := batch.multimesh
		var row: Array = [batch.get_instance_id(), mm.get_instance_id(), mm.mesh.get_instance_id(), mm.instance_count]
		row.append(batch.material_override.get_instance_id() if batch.material_override != null else 0)
		for surface in mm.mesh.get_surface_count():
			var material := mm.mesh.surface_get_material(surface)
			row.append(material.get_instance_id() if material != null else 0)
		result[str(effects.get_path_to(batch))] = row
	return result

func effect_signature(effects: Node3D) -> int:
	var poses: Array = []
	for batch: MultiMeshInstance3D in effects.find_children("*", "MultiMeshInstance3D", true, false):
		for index in batch.multimesh.instance_count:
			poses.append(effects.debug_pose(str(batch.name),index) if DisplayServer.get_name() == "headless" else batch.multimesh.get_instance_transform(index))
			if batch.multimesh.use_colors: poses.append(effects.debug_color(str(batch.name),index) if DisplayServer.get_name() == "headless" else batch.multimesh.get_instance_color(index))
	return hash(poses)

func effect_visible_instances(effects: Node3D) -> int:
	var count := 0
	for batch: MultiMeshInstance3D in effects.find_children("*", "MultiMeshInstance3D", true, false):
		if not batch.is_visible_in_tree(): continue
		count += batch.multimesh.instance_count if batch.multimesh.visible_instance_count == -1 else batch.multimesh.visible_instance_count
	return count

func set_effect_outfit(actor: Node3D, wardrobe: RefCounted, id: String) -> void:
	if actor.has_method("set_outfit"): actor.set_outfit(id)
	elif actor.has_method("set_appearance"): actor.set_appearance({"color_id":"orange","hat_id":"none","outfit_id":id})
	else: wardrobe.set_outfit(id)

func effects_model_contract(actor: Node3D, wardrobe: RefCounted, label: String, is_helper := false) -> void:
	var effects: Node3D = wardrobe.effects
	check(effects != null and effects.is_inside_tree(), label + " owns its actual pooled effects node")
	if effects == null: return
	var batches := effects.find_children("*", "MultiMeshInstance3D", true, false)
	var instances := 0
	for batch: MultiMeshInstance3D in batches: instances += batch.multimesh.instance_count
	check(batches.size() == 3 and instances == 32, label + " keeps exactly three fixed batches and32 instances separate from clothing")
	var original := resources(actor)
	var cached: Dictionary = {}
	for id: String in NEW_OUTFITS:
		set_effect_outfit(actor, wardrobe, id)
		wardrobe.set_effects_motion(true)
		var view: Dictionary = effects.debug_stats()
		check(view.outfit_id == id and bool(view.active) and effect_visible_instances(effects) > 0, label + " enables only the selected " + id + " effect")
		cached[id] = effect_resources(effects)
		var before := effect_signature(effects)
		for _tick in 4:
			if is_helper: actor.animate_work("walking",0.1)
			else: wardrobe.advance_effects(0.1)
		check(effect_signature(effects) != before, label + " moves actual pooled " + id + " instance transforms")
		check(effect_resources(effects) == cached[id], label + " advances " + id + " without replacing any effect resource")
		wardrobe.set_effects_motion(false)
		before = effect_signature(effects)
		var phase: float = effects.debug_stats().phase
		for _tick in 4:
			if is_helper: actor.animate_work("walking",0.1)
			else: wardrobe.advance_effects(0.1)
		check(effect_signature(effects) == before and is_equal_approx(float(effects.debug_stats().phase),phase), label + " reduced-motion mode freezes " + id)
		wardrobe.set_effects_motion(true)
	for id: String in ["none","teacher","astronaut"]:
		set_effect_outfit(actor,wardrobe,id)
		check(not bool(effects.debug_stats().active) and effect_visible_instances(effects) == 0, label + " hides all mythic effects for " + id)
	for id: String in NEW_OUTFITS:
		set_effect_outfit(actor,wardrobe,id)
		check(effect_resources(effects) == cached[id], label + " reuses cached effect presets when returning to " + id)
	check(resources(actor) == original, label + " keeps fixed garment/effect nodes and instance pools across every switch")
	if is_helper:
		var body: Node3D = actor.get_node("Body")
		check(body.is_ancestor_of(effects), "Helper effects are attached beneath the animated Body without changing its ten direct children")
		var before := effects.global_transform
		var rotation := body.rotation
		body.rotation.y += 0.25
		check(not effects.global_transform.is_equal_approx(before), "Helper effects follow the actual body transform")
		body.rotation = rotation

func rig_effect_anchor_contract(actor: Node3D, wardrobe: RefCounted, label: String) -> void:
	var effects: Node3D = wardrobe.effects
	var current: Node = effects.get_parent()
	while current != null and current != actor and not current is BoneAttachment3D: current = current.get_parent()
	var socket := current as BoneAttachment3D
	check(socket != null and str(socket.bone_name) == "spine", label + " attaches effects to the actual spine bone")
	if socket == null: return
	var skeleton := socket.get_parent() as Skeleton3D
	var bone := skeleton.find_bone(str(socket.bone_name))
	var rotation := skeleton.get_bone_pose_rotation(bone)
	var original := effects.global_transform
	skeleton.set_bone_pose_rotation(bone,rotation * Quaternion(Vector3.UP,0.25))
	skeleton.force_update_all_bone_transforms()
	await process_frame
	check(not effects.global_transform.is_equal_approx(original), label + " effects follow a real animated spine pose")
	skeleton.set_bone_pose_rotation(bone,rotation)
	skeleton.force_update_all_bone_transforms()
	await process_frame

func model_contract() -> void:
	var actor: Node3D = Models.create_helper()
	var copy: Node3D = Models.create_helper()
	root.add_child(actor)
	root.add_child(copy)
	check(actor.has_method("set_outfit") and actor.get("outfit_id") != null, "The helper exposes its actual outfit setter and current identity")
	if not actor.has_method("set_outfit"):
		actor.free()
		copy.free()
		return
	var original := resources(actor)
	helper_meshes_before = mesh_ids(actor)
	check(actor.get_child_count() == 10, "Wardrobe attachments preserve the five-body/five-tool direct-child contract")
	check(shared_meshes(actor, copy), "Two helpers share cached body, tool and garment mesh resources")
	check(int(actor.visual_state().wardrobe.pooled_meshes) == OutfitModels.IDS.size() * 5, "Every helper garment is pooled once for each of its five body parts")
	var geometry: Dictionary = {}
	triangle_counts["helper"] = {}
	for id: String in outfit_ids():
		actor.set_outfit(id)
		check(actor.outfit_id == id and actor.visual_state().outfit_id == id, "The 3D helper reports equipped outfit " + id)
		check((visible_clothes(actor) == 0) == (id == "none"), "Only an equipped outfit shows fitted garment geometry: " + id)
		var wardrobe: Dictionary = actor.visual_state().wardrobe
		triangle_counts.helper[id] = int(wardrobe.visible_triangles)
		check(int(wardrobe.visible_meshes) == (0 if id == "none" else 5) and int(wardrobe.visible_triangles) <= HELPER_TRIANGLE_BUDGET, "The %s helper garment fits the five-surface/%d-triangle budget" % [id,HELPER_TRIANGLE_BUDGET])
		if id != "none":
			var signature := geometry_signature(actor)
			if id in NEW_OUTFITS: check(not geometry.has(signature), "The %s helper has distinct native geometry beyond palette changes" % id)
			geometry[signature] = id
		for tool: String in ACTIONS:
			actor.set_work_tool(tool)
			for _frame in 30: actor.animate_work(ACTIONS[tool], 1.0 / 60.0)
			check(actor.visual_state().visible_tool == tool and actor.outfit_id == id, "The %s outfit survives real %s animation" % [id,tool])
		for state: String in ["walking", "carrying", "depositing", "waiting", "done", "idle"]:
			for _frame in 10: actor.animate_work(state, 1.0 / 60.0)
			check(actor.outfit_id == id, "The %s outfit survives %s" % [id,state])
		check(resources(actor) == original, "Changing and animating %s reuses garment nodes, meshes and materials" % id)
	for frame in 300:
		actor.set_outfit(outfit_ids()[frame % outfit_ids().size()])
		actor.animate_work("walking", 1.0 / 60.0)
	check(resources(actor) == original and shared_meshes(actor, copy), "Repeated dressing and animation allocate no replacement outfit resources")
	effects_model_contract(actor,actor._wardrobe,"Helper",true)
	actor.free()
	copy.free()

func avatar_contract() -> void:
	for path: String in ["res://assets/character/avatar.glb", "res://assets/character/avatar_rig.glb"]:
		var actor: Node3D = load(path).instantiate()
		root.add_child(actor)
		var source_count := actor.find_children("*", "MeshInstance3D", true, false).size()
		var wardrobe := Wardrobe.new()
		wardrobe.setup_avatar(actor)
		var original := resources(actor)
		check(int(wardrobe.debug_stats().pooled_meshes) == source_count * OutfitModels.IDS.size(), "The original %s builds each fitted outfit exactly once" % path.get_file())
		var valid_skin := true
		var skinned_garments := 0
		var finite_geometry := true
		for mesh: MeshInstance3D in actor.find_children("Outfit_*", "MeshInstance3D", true, false):
			var arrays: Array = mesh.mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for point: Vector3 in vertices: finite_geometry = finite_geometry and point.is_finite()
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			for color: Color in colors: finite_geometry = finite_geometry and is_equal_approx(color.a,1.0)
			if path.ends_with("avatar_rig.glb"):
				var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
				var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
				var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
				valid_skin = valid_skin and mesh.skin != null and skeleton != null and vertices.size() > 0 and bones.size() == weights.size() and bones.size() % vertices.size() == 0
				if skeleton == null or vertices.is_empty(): continue
				var stride := bones.size() / vertices.size()
				valid_skin = valid_skin and stride in [4,8]
				for vertex in vertices.size():
					var total := 0.0
					for influence in stride:
						var index: int = vertex * stride + influence
						valid_skin = valid_skin and bones[index] >= 0 and bones[index] < skeleton.get_bone_count() and is_finite(weights[index]) and weights[index] >= 0.0
						total += weights[index]
					valid_skin = valid_skin and absf(total - 1.0) < 0.002
				skinned_garments += 1
		check(finite_geometry, "All original %s outfit geometry is finite and opaque" % path.get_file())
		if path.ends_with("avatar_rig.glb"):
			check(valid_skin and skinned_garments == source_count * OutfitModels.IDS.size(), "Every fitted rig garment binds the original skeleton with valid normalized bone influences")
		var geometry: Dictionary = {}
		triangle_counts[path.get_file()] = {}
		for id: String in outfit_ids():
			wardrobe.set_outfit(id)
			var view: Dictionary = wardrobe.debug_stats()
			triangle_counts[path.get_file()][id] = int(view.visible_triangles)
			check(view.outfit_id == id and int(view.visible_meshes) == (0 if id == "none" else source_count), "Original %s equips only its selected 3D %s garment" % [path.get_file(),id])
			check(int(view.visible_triangles) <= AVATAR_TRIANGLE_BUDGET, "The original %s/%s garment fits its %d-triangle budget" % [path.get_file(),id,AVATAR_TRIANGLE_BUDGET])
			if id != "none":
				var signature := geometry_signature(actor)
				if id in NEW_OUTFITS: check(not geometry.has(signature), "The %s %s has distinct native 3D geometry beyond palette changes" % [path.get_file(),id])
				geometry[signature] = id
		check(resources(actor) == original, "Original %s switches clothing by visibility without replacing its resources" % path.get_file())
		effects_model_contract(actor,wardrobe,path.get_file())
		if path.ends_with("avatar_rig.glb"): await rig_effect_anchor_contract(actor,wardrobe,"Original rig")
		actor.free()

func scaled_rig_contract() -> void:
	# Gym intentionally skips the production companion. Warm its genuine baked
	# .32-scale rig explicitly so the capacity test covers all eight profiles.
	var actor: Node3D = load("res://scripts/level_companion.gd").new()
	root.add_child(actor)
	actor.set_physics_process(false)
	var original := resources(actor)
	check(actor.rig_ready and int(actor.wardrobe.debug_stats().pooled_meshes) == OutfitModels.IDS.size(), "The genuine scaled production rig pools every fitted garment")
	for id: String in outfit_ids():
		actor.set_appearance({"color_id":"orange","hat_id":"none","outfit_id":id})
		var view: Dictionary = actor.wardrobe.debug_stats()
		check(view.outfit_id == id and int(view.visible_meshes) == (0 if id == "none" else 1) and int(view.visible_triangles) <= AVATAR_TRIANGLE_BUDGET, "The baked production rig fits its selected " + id + " garment")
	check(resources(actor) == original, "Changing clothes on the scaled production rig preserves all resources")
	effects_model_contract(actor,actor.wardrobe,"Scaled production rig")
	await rig_effect_anchor_contract(actor,actor.wardrobe,"Scaled production rig")
	actor.free()

func cache_contract() -> void:
	var actor: Node3D = Models.create_helper()
	root.add_child(actor)
	check(mesh_ids(actor) == helper_meshes_before, "All eight warm profiles preserve and reuse the original helper garment meshes")
	var cache: Dictionary = OutfitModels.cache_stats()
	check(int(cache.meshes) == OutfitModels.IDS.size() * 8 and int(cache.limit) >= int(cache.meshes), "The bounded geometry cache holds all eight warm profiles without eviction: " + JSON.stringify(cache))
	actor.free()

func click(button: Button) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)

func step(seconds: float) -> void:
	for _tick in ceili(seconds / 0.1):
		debris.tick(0.1)
		game._sync_practice_audio()
		game.practice_audio.tick(0.1)

func restore_focus() -> void:
	if not game.application_focused:
		game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		game._physics_process(0.0)
		debris.set_physics_process(false)
		game.practice_audio.set_process(false)

func capture(label: String) -> void:
	if folder.is_empty() or captures.has(label): return
	captures[label] = true
	await process_frame
	await RenderingServer.frame_post_draw
	var path := folder.path_join(label + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Capture actual dressed helper " + label)
	print("HELPER_OUTFIT_CAPTURE " + path)
	restore_focus()

func assert_saved(label: String) -> void:
	check(ledger._capture_state() == saved_before and FileAccess.get_file_as_bytes(save_path) == bytes_before, label)

func gym_contract() -> void:
	check(game.helper_outfit_id == "teacher" and helper.outfit_id == "teacher", "Gym initializes its small helper from the saved outfit")
	for id: String in outfit_ids():
		check(game.set_helper_outfit(id) and game.helper_outfit_id == id and helper.outfit_id == id, "The local Gym picker applies actual 3D outfit " + id)
		for mode in [0, 2, 3, 1, 4]:
			game.select_rug(mode)
			debris.set_physics_process(false)
			check(game.helper_outfit_id == id and helper.outfit_id == id, "The %s choice survives exercise switch %d" % [id,mode])
		game.reset_rug()
		debris.set_physics_process(false)
		game._set_practice_helper(false)
		step(0.1)
		game._set_practice_helper(true)
		step(0.1)
		check(game.helper_outfit_id == id and helper.outfit_id == id, "Reset and helper hide/show preserve outfit " + id)
		assert_saved("Local Gym clothing never writes appearance, cash or the paid job: " + id)
	var before: String = game.helper_outfit_id
	var cycled: Dictionary = {}
	var ids := outfit_ids()
	for _choice in ids.size():
		var next_id: String = ids[(ids.find(game.helper_outfit_id) + 1) % ids.size()]
		click(game.hud.control("GymOutfit"))
		check(game.helper_outfit_id == next_id and helper.outfit_id == next_id, "The routed Gym cycle reaches actual 3D outfit " + next_id)
		cycled[next_id] = true
	check(cycled.size() == ids.size() and game.helper_outfit_id == before, "The routed Gym picker visits every outfit and wraps to its starting selection")
	before = game.helper_outfit_id
	check(not game.set_helper_outfit("missing") and game.helper_outfit_id == before and helper.outfit_id == before, "An unavailable local outfit cannot replace the current choice")
	assert_saved("Routed or invalid local outfit choices leave the durable save unchanged")
	check(ledger.set_appearance("mint", "beanie", "gardener") and game.helper_outfit_id == "gardener" and helper.outfit_id == "gardener", "A committed saved wardrobe change refreshes the current Gym helper")
	check(production_only() == production_before, "A saved outfit change preserves the unfinished rug and all earned money")
	saved_before = ledger._capture_state().duplicate(true)
	bytes_before = FileAccess.get_file_as_bytes(save_path)

func gym_effects_gates() -> void:
	game.set_helper_outfit("phoenix")
	game.select_rug(4)
	game._set_practice_helper(true)
	debris.set_physics_process(false)
	var effects: Node3D = helper._wardrobe.effects
	var original := resources(helper)
	var before := effect_signature(effects)
	step(0.5)
	check(effect_signature(effects) != before, "The real Gym controller advances selected helper effects")
	before = effect_signature(effects)
	var phase: float = effects.debug_stats().phase
	paused = true
	step(0.5)
	paused = false
	check(effect_signature(effects) == before and is_equal_approx(float(effects.debug_stats().phase),phase), "SceneTree pause freezes actual Gym helper effects")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	before = effect_signature(effects)
	step(0.5)
	check(effect_signature(effects) == before, "Focus loss freezes actual Gym helper effects")
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._physics_process(0.0)
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	game._set_practice_helper(false)
	step(0.1)
	before = effect_signature(effects)
	step(0.5)
	check(effect_signature(effects) == before and effect_visible_instances(effects) == 0, "A disabled Gym helper hides and freezes all its effect instances")
	game._set_practice_helper(true)
	step(0.5)
	check(effect_signature(effects) != before and effect_visible_instances(effects) > 0, "The same helper effect pools resume after focus and helper return")
	check(resources(helper) == original, "Gym pause/focus/helper toggles preserve every clothing and effect pool resource")
	assert_saved("Actual Gym effect animation never changes durable appearance, coins or job progress")

func dressed_mixed(id: String) -> void:
	game.set_helper_outfit(id)
	game.select_rug(4)
	game._set_practice_helper(true)
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	var original := resources(helper)
	var tools: Dictionary = {}
	var stable := true
	var completed_at := 0.0
	check(int(debris.stats().source_work_done) == 0 and int(debris.stats().waste_created) == 0, "The dressed %s job begins with untouched material" % id)
	for tick in 9000:
		step(0.1)
		stable = stable and helper.outfit_id == id and helper.visual_state().outfit_id == id
		if not str(debris.helper_tool).is_empty(): tools[debris.helper_tool] = true
		if debris.helper_state == capture_action(id): await capture(id + "_" + debris.helper_state)
		if debris.helper_state == "carrying": await capture(id + "_carrying")
		if debris.completion_awarded:
			completed_at = float(tick + 1) / 10.0
			break
		if tick % 1000 == 999:
			await process_frame
			restore_focus()
	timings[id] = completed_at
	check(completed_at > 0.0 and debris.completion_awarded and is_equal_approx(debris.progress(),1.0), "The %s helper completes untouched Mixed within 900 simulated seconds" % id)
	check(int(debris.stats().waste_created) == 217 and int(debris.stats().deposited_count) == 217 and debris.coins == 607, "The %s helper bins all 217 pieces for exactly 607 coins" % id)
	for tool: String in ACTIONS: check(tools.has(tool), "The %s helper actually uses its %s" % [id,tool])
	check(stable and resources(helper) == original, "The %s helper preserves outfit geometry and pooled resources throughout the job" % id)
	step(0.5)
	await capture(id + "_complete")
	var paid: int = debris.coins
	step(10.0)
	check(debris.coins == paid and helper.outfit_id == id, "A completed dressed helper cannot repeat the payout or lose its outfit")
	assert_saved("Autonomous dressed " + id + " practice leaves the durable appearance and production job unchanged")

func finish() -> void:
	if is_instance_valid(game): game.practice_audio.set_active(false)
	var audio := root.get_node_or_null("GameAudio")
	if audio != null:
		audio.set_process(false)
		audio._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await create_timer(0.15).timeout
	if is_instance_valid(game): game.free()
	current_scene = null
	if audio != null: audio.free()
	await create_timer(0.15).timeout
	for suffix: String in ["", ".tmp"]:
		if not save_path.is_empty() and FileAccess.file_exists(save_path + suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + suffix))
	print("HELPER_OUTFIT_TIMINGS ",JSON.stringify(timings))
	print("HELPER_OUTFIT_TRIANGLES ",JSON.stringify(triangle_counts))
	print("HELPER_OUTFIT_VALIDATION %d checks, %d failures" % [checks,failures])
	quit(0 if failures == 0 else 1)

func run() -> void:
	var ids := outfit_ids()
	check(ids.size() == 15 and ids.slice(1) == OutfitModels.IDS and ids.slice(10) == NEW_OUTFITS, "Catalog and model IDs include precisely the five appended mythic outfits")
	model_contract()
	await avatar_contract()
	await scaled_rig_contract()
	cache_contract()
	if "--outfit-models-only" in OS.get_cmdline_user_args():
		await finish()
		return
	ledger = root.get_node("ShopState")
	ledger.set_process(false)
	save_path = "res://.godot/helper_outfits_%d.json" % OS.get_process_id()
	ledger._save_path = save_path
	check(ledger.reset_progress(), "Outfit validation uses disposable isolated progress")
	ledger.cash = 223.0
	check(not ledger.start_job().is_empty() and ledger.save_job_snapshot({"unique_clearance":0.2,"surface_clearance":0.3,"marker":"dressed-helper"}), "Outfit validation reserves an unfinished paid rug")
	production_before = production_only()
	check(ledger.set_appearance("ivory", "beanie", "teacher"), "The saved avatar can select Teacher before entering Gym")
	saved_before = ledger._capture_state().duplicate(true)
	bytes_before = FileAccess.get_file_as_bytes(save_path)
	root.size = Vector2i(844,1000)
	if "--outfit-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		folder = ProjectSettings.globalize_path("res://../build/helper-outfit-validation/screenshots_%d" % OS.get_process_id())
		DirAccess.make_dir_recursive_absolute(folder)
	game = load(GYM).instantiate()
	game.animate_rug_changes = false
	root.add_child(game)
	current_scene = game
	await process_frame
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game.set_physics_process(false)
	debris = game.debris_practice
	debris.set_physics_process(false)
	game.practice_audio.set_process(false)
	helper = debris.get_node("DebrisCompanion")
	check(mesh_ids(helper) == helper_meshes_before, "Warming static, rig and scaled-rig profiles preserves the original helper garment meshes")
	gym_contract()
	gym_effects_gates()
	if helper.has_method("set_outfit"):
		for id: String in OutfitModels.IDS: await dressed_mixed(id)
	await finish()
