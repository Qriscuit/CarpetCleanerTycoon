extends SceneTree
## Bounded manual-clock VFX checks; use pinned Mono with -- --shop-test.
const Effects = preload("res://scripts/avatar_outfit_effects.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		quit(2)
		return
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("OUTFIT EFFECTS: " + message)


func snapshot(actor: Node3D) -> Array:
	var poses: Array = []
	for batch: MultiMeshInstance3D in actor.get_children():
		poses.append(batch.multimesh.visible_instance_count)
		for index in batch.multimesh.visible_instance_count:
			poses.append(actor.debug_pose(batch.name, index))
			poses.append(actor.debug_color(batch.name, index))
	return poses


func inside_envelope(actor: Node3D) -> bool:
	var envelope: AABB = actor.envelope_aabb().grow(0.0001)
	for batch: MultiMeshInstance3D in actor.get_children():
		var bounds := batch.multimesh.mesh.get_aabb()
		for index in batch.multimesh.visible_instance_count:
			var pose: Transform3D = actor.debug_pose(batch.name, index)
			if not pose.origin.is_finite() or not pose.basis.is_finite(): return false
			for corner in 8:
				if not envelope.has_point(pose * bounds.get_endpoint(corner)): return false
	return true


func rendering_pool_matches(actor: Node3D) -> bool:
	for batch: MultiMeshInstance3D in actor.get_children():
		for index in batch.multimesh.visible_instance_count:
			var expected: Transform3D = actor.debug_pose(batch.name, index)
			if not expected.is_equal_approx(batch.multimesh.get_instance_transform(index)): return false
			var color: Color = actor.debug_color(batch.name, index)
			var actual := batch.multimesh.get_instance_color(index)
			# Compatibility stores instance colors at finite channel precision.
			if absf(color.r-actual.r) > 0.01 or absf(color.g-actual.g) > 0.01 or absf(color.b-actual.b) > 0.01 or actual.a < 0.99: return false
	return true


func run() -> void:
	var actor := Effects.new()
	root.add_child(actor)
	actor.configure()
	var original: Array = actor.debug_stats().resource_ids
	check(actor.get_child_count() == 3 and int(actor.debug_stats().pool_instances) == 32, "Each actor uses three permanent pools with at most 32 instances")
	check(not actor.is_processing() and not actor.is_physics_processing(), "Effects never advance from an internal process callback")
	check(not actor.visible and int(actor.debug_stats().visible_instances) == 0, "A new actor has no mundane outfit effects")
	var copy := Effects.new()
	root.add_child(copy)
	copy.configure(0.144, true)
	check(copy.scale.is_equal_approx(Vector3.ONE * 0.144) and copy.envelope_aabb() == actor.envelope_aabb(), "Helper scale is applied once while author-space envelope stays unchanged")
	var shared := true
	for index in 3:
		shared = shared and actor.get_child(index).multimesh.mesh == copy.get_child(index).multimesh.mesh
		shared = shared and actor.get_child(index).material_override == copy.get_child(index).material_override
	check(shared, "Actors share native meshes and materials while retaining independent instance pools")
	var distinct: Array[Vector3] = []
	for id: String in Effects.IDS:
		actor.set_outfit(id)
		var start := snapshot(actor)
		actor.advance(0.37)
		var moved := snapshot(actor)
		var stats: Dictionary = actor.debug_stats()
		check(actor.visible and stats.preset == id and int(stats.visible_instances) > 0 and int(stats.draw_batches) <= 3, "The " + id + " outfit selects a visible bounded preset")
		check(start != moved and float(stats.phase) > 0.0, "The " + id + " preset visibly changes native transforms under its manual clock")
		distinct.append(stats.transform_signature)
		actor.set_motion_enabled(false)
		var frozen_phase: float = stats.phase
		for frame in 10: actor.advance(0.1)
		check(float(actor.debug_stats().phase) == frozen_phase and snapshot(actor) == moved, "The " + id + " preset freezes both phase and rendered state when motion is disabled")
		actor.set_motion_enabled(true)
		actor.advance(0.1)
		check(float(actor.debug_stats().phase) > frozen_phase and snapshot(actor) != moved, "The " + id + " preset resumes from the frozen phase")
		var bounded := true
		for frame in 160:
			actor.advance(0.41)
			bounded = bounded and inside_envelope(actor)
		check(bounded, "The full " + id + " geometry stays inside the static envelope across moving phases")
		copy.set_outfit(id)
		var helper_bounded := true
		for frame in 160:
			copy.advance(0.41)
			helper_bounded = helper_bounded and inside_envelope(copy)
		check(helper_bounded, "The helper " + id + " width boost stays inside the same author-space envelope")
		if DisplayServer.get_name() != "headless":
			await process_frame
			check(rendering_pool_matches(actor) and rendering_pool_matches(copy), "The Compatibility backend receives the actual " + id + " transforms and opaque colors")
		check(actor.debug_stats().resource_ids == original and actor.get_child_count() == 3, "The " + id + " animation and preset switch allocate no replacement node, pool, mesh or material")
	var signatures_unique := true
	for left in distinct.size():
		for right in left:
			signatures_unique = signatures_unique and not distinct[left].is_equal_approx(distinct[right])
	check(signatures_unique, "All five presets use distinct animated layouts")
	for id: String in ["none", "teacher", "astronaut", "missing"]:
		actor.set_outfit(id)
		var phase: float = actor.debug_stats().phase
		actor.advance(1.0)
		check(not actor.visible and int(actor.debug_stats().visible_instances) == 0 and float(actor.debug_stats().phase) == phase, "Mundane or unavailable outfit " + id + " hides every pool and stops the clock")
	actor.configure()
	check(actor.debug_stats().resource_ids == original and actor.get_child_count() == 3, "Repeated configuration never duplicates existing pooled resources")
	actor.set_outfit("astral")
	var before: Array = snapshot(actor)
	var phase: float = actor.debug_stats().phase
	actor.advance(0.0)
	actor.advance(-1.0)
	actor.advance(NAN)
	actor.advance(INF)
	check(snapshot(actor) == before and float(actor.debug_stats().phase) == phase, "Zero, negative and nonfinite deltas cannot corrupt the fixed effect pool")
	actor.free()
	copy.free()
	print("AVATAR_OUTFIT_EFFECTS_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
