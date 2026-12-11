@tool
extends Resource
## Local feature offsets; scale/rotation act around each feature's authored mount.
## The carpet and worker are separate and never change with this decorative layout.

@export_group("Foundation")
@export var foundation_position := Vector3.ZERO:
	set(value):
		foundation_position = value
		emit_changed()
@export var foundation_rotation_degrees := Vector3.ZERO:
	set(value):
		foundation_rotation_degrees = value
		emit_changed()
@export var foundation_scale := Vector3.ONE:
	set(value):
		foundation_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

@export_group("Floor")
@export var floor_position := Vector3.ZERO:
	set(value):
		floor_position = value
		emit_changed()
@export var floor_rotation_degrees := Vector3.ZERO:
	set(value):
		floor_rotation_degrees = value
		emit_changed()
@export var floor_scale := Vector3.ONE:
	set(value):
		floor_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

@export_group("Plants")
@export var plants_position := Vector3.ZERO:
	set(value):
		plants_position = value
		emit_changed()
@export var plants_rotation_degrees := Vector3.ZERO:
	set(value):
		plants_rotation_degrees = value
		emit_changed()
@export var plants_scale := Vector3.ONE:
	set(value):
		plants_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

@export_group("Window")
@export var window_position := Vector3.ZERO:
	set(value):
		window_position = value
		emit_changed()
@export var window_rotation_degrees := Vector3.ZERO:
	set(value):
		window_rotation_degrees = value
		emit_changed()
@export var window_scale := Vector3.ONE:
	set(value):
		window_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

@export_group("Railings")
@export var railings_position := Vector3.ZERO:
	set(value):
		railings_position = value
		emit_changed()
@export var railings_rotation_degrees := Vector3.ZERO:
	set(value):
		railings_rotation_degrees = value
		emit_changed()
@export var railings_scale := Vector3.ONE:
	set(value):
		railings_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

@export_group("Walls")
@export var walls_position := Vector3.ZERO:
	set(value):
		walls_position = value
		emit_changed()
@export var walls_rotation_degrees := Vector3.ZERO:
	set(value):
		walls_rotation_degrees = value
		emit_changed()
@export var walls_scale := Vector3.ONE:
	set(value):
		walls_scale = value.max(Vector3.ONE * 0.05)
		emit_changed()

func feature_transform(category: String) -> Transform3D:
	var pivot := Vector3.ZERO
	if category == "window": pivot.z = -2.64
	elif category == "walls": pivot.z = -2.86
	var offset: Vector3 = get(category + "_position")
	var degrees: Vector3 = get(category + "_rotation_degrees")
	var size: Vector3 = get(category + "_scale")
	var basis := Basis.from_euler(degrees * PI / 180.0) * Basis.from_scale(size)
	return Transform3D(basis, pivot + offset - basis * pivot)
