extends Node3D
## Brief, crisp crystal impact sparks. The debris controller owns this clock.
## Positions are in the parent controller's space, like its source records.
## One permanently pooled batch; no particles, lights, or per-hit allocations.

const BURST_CAPACITY := 6
const RAYS_PER_BURST := 6
const INSTANCES_PER_BURST := RAYS_PER_BURST + 1
const LIFETIME := 0.24
const FLASH_LIFETIME := 0.075
const HIDDEN := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)

var _batch: MultiMesh
var _ages := PackedFloat64Array()
var _origins := PackedVector3Array()
var _phases := PackedFloat32Array()
var _next_slot := 0
var _bursts_emitted := 0


func _ready() -> void:
	_ensure_geometry()
	set_process(false)
	set_physics_process(false)


func reset() -> void:
	_ensure_geometry()
	_next_slot = 0
	_bursts_emitted = 0
	for slot in BURST_CAPACITY:
		_ages[slot] = LIFETIME
		_hide_slot(slot)


func burst(world: Vector3) -> void:
	if not world.is_finite(): return
	_ensure_geometry()
	var slot := _next_slot
	_next_slot = (_next_slot + 1) % BURST_CAPACITY
	_ages[slot] = 0.0
	_origins[slot] = world
	# A deterministic alternating twist keeps repeated taps lively without RNG.
	_phases[slot] = float(_bursts_emitted % 3) * 0.19
	_bursts_emitted += 1
	_draw_slot(slot)


func tick(delta: float) -> void:
	if _batch == null or delta <= 0.0 or not is_finite(delta): return
	for slot in BURST_CAPACITY:
		if _ages[slot] >= LIFETIME: continue
		_ages[slot] = minf(LIFETIME, _ages[slot] + delta)
		if _ages[slot] >= LIFETIME:
			_hide_slot(slot)
		else:
			_draw_slot(slot)


func stats() -> Dictionary:
	var active := 0
	for age in _ages:
		if age < LIFETIME: active += 1
	return {"active": active, "capacity": BURST_CAPACITY,
		"bursts_emitted": _bursts_emitted, "pooled_instances": BURST_CAPACITY * INSTANCES_PER_BURST}


func _ensure_geometry() -> void:
	if _batch != null: return
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	material.disable_fog = true
	var spark_mesh := _diamond_mesh()
	spark_mesh.surface_set_material(0, material)
	_batch = MultiMesh.new()
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.use_colors = true
	_batch.mesh = spark_mesh
	_batch.instance_count = BURST_CAPACITY * INSTANCES_PER_BURST
	var visual := MultiMeshInstance3D.new()
	visual.name = "CrystalImpactSparks"
	visual.multimesh = _batch
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.custom_aabb = AABB(Vector3(-2.0, -0.2, -2.0), Vector3(4.0, 2.0, 4.0))
	add_child(visual)
	_ages.resize(BURST_CAPACITY)
	_origins.resize(BURST_CAPACITY)
	_phases.resize(BURST_CAPACITY)
	for slot in BURST_CAPACITY:
		_ages[slot] = LIFETIME
		_hide_slot(slot)
		for ray in INSTANCES_PER_BURST:
			_batch.set_instance_color(slot * INSTANCES_PER_BURST + ray,
				Color("fffbea") if ray == RAYS_PER_BURST else Color("ffe5a2") if ray % 2 == 0 else Color("ffbd59"))


func _draw_slot(slot: int) -> void:
	var age := _ages[slot]
	var progress := age / LIFETIME
	var fade := 1.0 - progress
	var origin := _origins[slot]
	for ray in RAYS_PER_BURST:
		var angle := TAU * float(ray) / float(RAYS_PER_BURST) + _phases[slot]
		var direction := Vector3(cos(angle), 0.38 + 0.16 * float(ray % 2), sin(angle)).normalized()
		var distance := 0.055 + 0.18 * progress
		var length := (0.13 if ray % 2 == 0 else 0.10) * fade
		var width := 0.024 * sqrt(fade)
		var up := Vector3.UP if absf(direction.y) < 0.95 else Vector3.RIGHT
		var x_axis := up.cross(direction).normalized()
		var z_axis := x_axis.cross(direction).normalized()
		var shape := Basis(x_axis * width, direction * length, z_axis * width)
		_batch.set_instance_transform(slot * INSTANCES_PER_BURST + ray,
			Transform3D(shape, origin + direction * distance))
	var flash_index := slot * INSTANCES_PER_BURST + RAYS_PER_BURST
	if age < FLASH_LIFETIME:
		var radius := 0.055 * (1.0 - age / FLASH_LIFETIME)
		_batch.set_instance_transform(flash_index, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * radius * 2.0), origin))
	else:
		_batch.set_instance_transform(flash_index, HIDDEN)


func _hide_slot(slot: int) -> void:
	for ray in INSTANCES_PER_BURST:
		_batch.set_instance_transform(slot * INSTANCES_PER_BURST + ray, HIDDEN)


func _diamond_mesh() -> ArrayMesh:
	# Six-point diamond, stretched along local Y for each outgoing spark.
	var vertices := PackedVector3Array([
		Vector3(0, 0.5, 0), Vector3(0, -0.5, 0),
		Vector3(0.5, 0, 0), Vector3(0, 0, 0.5),
		Vector3(-0.5, 0, 0), Vector3(0, 0, -0.5)])
	var indices := PackedInt32Array([0, 3, 2, 0, 4, 3, 0, 5, 4, 0, 2, 5,
		1, 2, 3, 1, 3, 4, 1, 4, 5, 1, 5, 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
