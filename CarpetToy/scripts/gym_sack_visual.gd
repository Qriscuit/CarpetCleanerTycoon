extends Node3D
## Six painted sprites share a camera-facing knot pivot. Contents stay in the
## controller ledger; this node only displays filling, sway, and cloth bounce.
const ART_ROOT := "res://assets/ui/gym_sacks/"
static var _textures: Dictionary = {}
var contents_kind := "dirt"
var contents_count := 0
var fill_fraction := 0.0
var _pivot: Node3D
var _sprite: Sprite3D
var _art_key := ""
var _size := 0.68
var _target_size := 0.68
var _bounce := 0.0
var _clock := 0.0
var _sway := 0.0

func _ready() -> void:
	_ensure_visual()
	set_contents(contents_kind, contents_count, 24)

func _ensure_visual() -> void:
	if is_instance_valid(_sprite): return
	_pivot = Node3D.new()
	_pivot.name = "KnotPivot"
	add_child(_pivot)
	_sprite = Sprite3D.new()
	_sprite.name = "PaintedSack"
	_sprite.centered = true
	_sprite.shaded = false
	_sprite.double_sided = true
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sprite.position.y = -0.10
	_pivot.add_child(_sprite)

func set_contents(kind: String, count: int, capacity: int) -> void:
	_ensure_visual()
	var resolved := "crystals" if kind in ["crystal", "crystals", "shard"] else "hair" if kind in ["hair", "hair_loose"] else "dirt"
	if count > contents_count: _bounce = 1.0
	contents_kind = resolved
	contents_count = maxi(count, 0)
	fill_fraction = clampf(float(count) / float(maxi(capacity, 1)), 0.0, 1.0)
	_target_size = lerpf(0.68, 1.20, sqrt(fill_fraction))
	var key := resolved + ("_full" if fill_fraction >= 0.55 else "_small")
	if key != _art_key:
		_art_key = key
		if not _textures.has(key): _textures[key] = load(ART_ROOT + key + ".png")
		_sprite.texture = _textures[key] as Texture2D
		if _sprite.texture != null:
			_sprite.pixel_size = 0.56 / float(maxi(_sprite.texture.get_width(), _sprite.texture.get_height()))
	visible = contents_count > 0
	_face_camera()

func animate_carried(delta: float, velocity: Vector3) -> void:
	_ensure_visual()
	var dt := clampf(delta, 0.0, 0.1)
	_clock += dt
	_bounce = maxf(0.0, _bounce - dt * 3.6)
	_size = lerpf(_size, _target_size, 1.0 - exp(-dt * 12.0))
	var screen_velocity := velocity.x
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null: screen_velocity = velocity.dot(camera.global_basis.x)
	_sway = lerpf(_sway, clampf(-screen_velocity * 0.045, -0.19, 0.19), 1.0 - exp(-dt * 9.0))
	_face_camera()
	_pivot.rotate_object_local(Vector3.FORWARD, _sway)
	var spring := sin((1.0 - _bounce) * TAU * 1.4) * _bounce * 0.13
	var fluff := sin(_clock * 4.2) * 0.012 if contents_kind == "hair" else 0.0
	_sprite.scale = Vector3(_size * (1.0 + spring), _size * (1.0 - spring * 0.65 + fluff), 1.0)

func _face_camera() -> void:
	if not is_inside_tree(): return
	var camera := get_viewport().get_camera_3d()
	if camera != null: _pivot.global_basis = camera.global_basis.orthonormalized().scaled(global_basis.get_scale())

func visual_state() -> Dictionary:
	return {"kind": contents_kind, "count": contents_count, "fill": fill_fraction,
		"art": _art_key, "scale": _size, "target_scale": _target_size}
