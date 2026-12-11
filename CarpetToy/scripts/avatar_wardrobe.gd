extends RefCounted
## Per-actor fixed clothing nodes; cached mesh resources are shared by profile.
const Models = preload("res://scripts/avatar_outfit_models.gd")
const Effects = preload("res://scripts/avatar_outfit_effects.gd")
var outfit_id := "none"
var _outfits: Dictionary = {}
var effects: Node3D
var _actor: Node3D


func setup_avatar(avatar: Node3D, units: float = 1.0) -> void:
	_actor = avatar
	var bodies := avatar.find_children("*", "MeshInstance3D", true, false)
	for source: MeshInstance3D in bodies:
		if source.mesh == null: continue
		var arrays := source.mesh.surface_get_arrays(0)
		var skinned: bool = arrays[Mesh.ARRAY_BONES] != null and not arrays[Mesh.ARRAY_BONES].is_empty()
		for id: String in Models.IDS:
			var visual := MeshInstance3D.new()
			visual.name = "Outfit_" + id
			visual.mesh = Models.mesh_for(source.mesh, id, "rig" if skinned else "static", units)
			visual.skin = source.skin
			visual.skeleton = source.skeleton
			visual.transform = source.transform
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			visual.visible = false
			source.get_parent().add_child(visual)
			_register(id, visual)
	if not bodies.is_empty(): _attach_avatar_effects(avatar, bodies[0], units)
	set_outfit(outfit_id)


func setup_helper(helper: Node3D) -> void:
	_actor = helper
	for part: String in ["Body", "LeftFoot", "RightFoot", "LeftArm", "RightArm"]:
		var source: MeshInstance3D = helper.get_node(part)
		for id: String in Models.IDS:
			var visual := MeshInstance3D.new()
			visual.name = "Outfit_" + id
			visual.mesh = Models.mesh_for(source.mesh, id, "helper", Models.HELPER_SCALE, part, source.position)
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			visual.visible = false
			source.add_child(visual)
			_register(id, visual)
	var body: Node3D = helper.get_node("Body")
	var mount := Node3D.new()
	mount.name = "OutfitEffectsMount"
	body.add_child(mount)
	# Effects use whole-character author coordinates; cancel the Body's rest
	# position while keeping its animated rotation and the ten direct parts.
	mount.position = -body.position
	_attach_effects(mount, Models.HELPER_SCALE, true)
	set_outfit(outfit_id)


func _attach_avatar_effects(avatar: Node3D, source: MeshInstance3D, units: float) -> void:
	var mount := Node3D.new()
	mount.name = "OutfitEffectsMount"
	var skeleton := source.get_node_or_null(source.skeleton) as Skeleton3D
	var spine := skeleton.find_bone("spine") if skeleton != null else -1
	if source.skin != null and spine >= 0:
		var socket := BoneAttachment3D.new()
		socket.name = "OutfitEffectsAnchor"
		socket.bone_name = "spine"
		skeleton.add_child(socket)
		socket.add_child(mount)
		var source_to_skeleton := _relative_transform(skeleton, avatar).affine_inverse() * _relative_transform(source, avatar)
		mount.transform = skeleton.get_bone_global_rest(spine).affine_inverse() * source_to_skeleton
	else:
		source.get_parent().add_child(mount)
		mount.transform = source.transform
	_attach_effects(mount, units, false)


func _attach_effects(parent: Node3D, units: float, helper: bool) -> void:
	effects = Effects.new()
	effects.name = "LegendaryEffects"
	parent.add_child(effects)
	effects.configure(units, helper)


static func _relative_transform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current := node
	while current != ancestor and current != null:
		result = current.transform * result
		current = current.get_parent() as Node3D
	return result


func advance_effects(delta: float) -> void:
	if is_instance_valid(effects): effects.advance(delta)


func set_effects_motion(enabled: bool) -> void:
	if is_instance_valid(effects): effects.set_motion_enabled(enabled)


func effects_bounds() -> AABB:
	if not is_instance_valid(effects) or not is_instance_valid(_actor): return AABB()
	return _relative_transform(effects, _actor) * effects.envelope_aabb()


func _register(id: String, visual: MeshInstance3D) -> void:
	if not _outfits.has(id): _outfits[id] = []
	(_outfits[id] as Array).append(visual)


func set_outfit(id: String) -> void:
	outfit_id = id if Models.IDS.has(id) else "none"
	for key: String in _outfits:
		for visual: MeshInstance3D in _outfits[key]: visual.visible = key == outfit_id
	if is_instance_valid(effects): effects.set_outfit(outfit_id)


func debug_stats() -> Dictionary:
	var pooled := 0
	var visible_count := 0
	var triangles := 0
	for key: String in _outfits:
		for visual: MeshInstance3D in _outfits[key]:
			pooled += 1
			if visual.visible:
				visible_count += 1
				triangles += int(visual.mesh.surface_get_array_len(0) / 3)
	return {"outfit_id": outfit_id, "pooled_meshes": pooled, "visible_meshes": visible_count,
		"visible_triangles": triangles, "cache": Models.cache_stats(),
		"effects": effects.debug_stats() if is_instance_valid(effects) else {}}
