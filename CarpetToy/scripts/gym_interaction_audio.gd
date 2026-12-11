extends Node
## Original, offline-rendered Gym SFX. No voices or meshes are created per event.
## Refresh set_loop() during contact; unrefreshed loops release automatically.
const ROOT_PATH := "res://assets/audio/gym/"
const ONE_SHOT_COUNT := 8
const CONTACT_HOLD := 0.14
const MIX_GAIN_BUDGET := 1.30
const PITCH_VARIANTS := [-0.012, 0.009, 0.0, 0.016, -0.008]
const LOOP_FILES := {"brush": "brush_loop", "roller": "roller_loop", "vacuum": "vacuum_loop", "hose": "hose_loop", "squeegee": "squeegee_loop"}
const LOOP_GAINS := {"brush": 0.34, "roller": 0.30, "vacuum": 0.32, "hose": 0.30, "squeegee": 0.32}
const EVENTS := {
	"mud_release": {"gain": 0.43, "gap": 0.085, "priority": 2},
	"hammer": {"gain": 0.52, "gap": 0.085, "priority": 2},
	"crystal_break": {"gain": 0.48, "gap": 0.10, "priority": 3},
	"hair_lift": {"gain": 0.43, "gap": 0.10, "priority": 2},
	"vacuum_pickup": {"gain": 0.34, "gap": 0.12, "priority": 1},
	"vacuum_start": {"gain": 0.34, "gap": 0.24, "priority": 1},
	"vacuum_stop": {"gain": 0.30, "gap": 0.24, "priority": 1},
	"sack_spawn": {"gain": 0.43, "gap": 0.15, "priority": 2},
	"sack_pickup": {"gain": 0.42, "gap": 0.10, "priority": 2},
	"sack_fill": {"gain": 0.35, "gap": 0.16, "priority": 1},
	"bin_drop": {"gain": 0.49, "gap": 0.13, "priority": 3},
	"coin": {"gain": 0.30, "gap": 0.115, "priority": 0},
	"complete": {"gain": 0.53, "gap": 1.0, "priority": 4},
	"ui_tool": {"gain": 0.40, "gap": 0.075, "priority": 1},
	"ui_tab": {"gain": 0.40, "gap": 0.075, "priority": 1},
	"ui_reset": {"gain": 0.42, "gap": 0.10, "priority": 1},
	"ui_camera": {"gain": 0.40, "gap": 0.075, "priority": 1},
	"ui_helper": {"gain": 0.40, "gap": 0.075, "priority": 1},
}
const ALIASES := {
	"brush_loop": "brush", "dry_brush": "brush", "brush_friction": "brush",
	"roll": "roller", "hair_roll": "roller", "roller_rustle": "roller",
	"vacuum_loop": "vacuum", "vacuum_suction": "vacuum", "water": "hose", "hose_water": "hose", "swash": "squeegee",
	"mud": "mud_release", "mudrelease": "mud_release", "mud_crumble": "mud_release",
	"hammer_hit": "hammer", "crystal_hit": "hammer", "crystal_crack": "hammer", "clink": "hammer",
	"fracture": "crystal_break", "crystalbreak": "crystal_break", "crystal_fracture": "crystal_break",
	"hairlift": "hair_lift", "hair_detangle": "hair_lift", "hair_loosen": "hair_lift",
	"pickup_fine": "vacuum_pickup", "sackspawn": "sack_spawn", "bag_spawn": "sack_spawn",
	"pickup": "sack_pickup", "grab": "sack_pickup", "bag_pickup": "sack_pickup", "sackpickup": "sack_pickup",
	"bag_fill": "sack_fill", "sackfill": "sack_fill", "bindrop": "bin_drop", "drop": "bin_drop", "deposit": "bin_drop",
	"completion": "complete", "completed": "complete", "bonus": "complete",
	"tool": "ui_tool", "tool_switch": "ui_tool", "tab": "ui_tab", "mode": "ui_tab", "exercise": "ui_tab",
	"reset": "ui_reset", "camera": "ui_camera", "helper": "ui_helper",
}

var active := true
var _focused := true
var _clock := 0.0
var _streams: Dictionary = {}
var _loops: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
var _remaining := PackedFloat32Array()
var _gains := PackedFloat32Array()
var _priorities := PackedInt32Array()
var _voice_kinds: Array[String] = []
var _last_played: Dictionary = {}
var _accepted: Dictionary = {}
var _suppressed := 0
var _variation := 0
var _vacuum_engaged := false
var _preference_audio: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_preference_audio = get_node_or_null("/root/GameAudio")
	_remaining.resize(ONE_SHOT_COUNT)
	_gains.resize(ONE_SHOT_COUNT)
	_priorities.resize(ONE_SHOT_COUNT)
	_voice_kinds.resize(ONE_SHOT_COUNT)
	for kind: String in LOOP_FILES:
		var stream := _load_stream(LOOP_FILES[kind], true)
		var voice := _make_voice("Loop" + kind.capitalize())
		voice.stream = stream
		_loops[kind] = {"voice": voice, "gain": 0.0, "target": 0.0, "hold": 0.0}
	for kind: String in EVENTS:
		_streams[kind] = _load_stream(kind, false)
	for index in ONE_SHOT_COUNT:
		_voices.append(_make_voice("Event%02d" % index))


func _make_voice(label: String) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = label
	voice.volume_db = -80.0
	voice.max_polyphony = 1
	add_child(voice)
	return voice


func _load_stream(stem: String, looping: bool) -> AudioStreamWAV:
	var source := load(ROOT_PATH + stem + ".wav") as AudioStreamWAV
	if source == null or source.mix_rate <= 0 or source.data.is_empty():
		push_error("Gym audio source is missing or invalid: " + stem)
		return null
	var stream := source.duplicate() as AudioStreamWAV
	var frames := roundi(stream.get_length() * float(stream.mix_rate))
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if looping else AudioStreamWAV.LOOP_DISABLED
	stream.loop_begin = 0
	# The pinned mixer interprets its end index inclusively.
	stream.loop_end = maxi(0, frames - 1)
	return stream


func _kind(value: String) -> String:
	var key := value.to_lower().replace("-", "_").replace(" ", "_")
	return str(ALIASES.get(key, key))


func _allowed(kind: String) -> bool:
	if not active or not _focused or not is_inside_tree() or get_tree().paused:
		return false
	if not is_instance_valid(_preference_audio):
		_preference_audio = get_node_or_null("/root/GameAudio")
	if not is_instance_valid(_preference_audio): return false
	if not bool(_preference_audio.effects_enabled) or not bool(_preference_audio.focused): return false
	var context: String = _preference_audio.context
	return context != "off" and (context == "cleaning" or kind.begins_with("ui_"))


func _silent() -> bool:
	if is_instance_valid(_preference_audio): return bool(_preference_audio.silent_test)
	return "--shop-test" in OS.get_cmdline_user_args() and "--audition-audio" not in OS.get_cmdline_user_args()


func play(kind: String, strength: float = 1.0) -> bool:
	var key := _kind(kind)
	if LOOP_FILES.has(key):
		set_loop(key, strength)
		return _allowed(key) and strength > 0.0
	if not EVENTS.has(key) or not _allowed(key) or not is_finite(strength) or strength <= 0.0:
		return false
	if _clock - float(_last_played.get(key, -1000.0)) < float(EVENTS[key].gap):
		_suppressed += 1
		return false
	var selected := -1
	var lowest_priority := 100
	for index in _voices.size():
		if _remaining[index] <= 0.0:
			selected = index
			break
		if _priorities[index] < lowest_priority:
			lowest_priority = _priorities[index]
			selected = index
	if selected < 0 or (_remaining[selected] > 0.0 and int(EVENTS[key].priority) < lowest_priority):
		_suppressed += 1
		return false
	var source: AudioStreamWAV = _streams.get(key)
	if source == null: return false
	_variation += 1
	var pitch: float = 1.0 + float(PITCH_VARIANTS[_variation % PITCH_VARIANTS.size()])
	if key == "complete": pitch = 1.0
	var voice := _voices[selected]
	voice.stop()
	voice.stream = source
	voice.pitch_scale = pitch
	_gains[selected] = float(EVENTS[key].gain) * clampf(strength, 0.1, 1.0)
	_priorities[selected] = int(EVENTS[key].priority)
	_voice_kinds[selected] = key
	_remaining[selected] = source.get_length() / pitch
	_last_played[key] = _clock
	_accepted[key] = int(_accepted.get(key, 0)) + 1
	_apply_levels()
	voice.play()
	return true


func set_loop(kind: String, intensity: float) -> void:
	var key := _kind(kind)
	if not _loops.has(key): return
	var state: Dictionary = _loops[key]
	if not _allowed(key) or not is_finite(intensity) or intensity <= 0.005:
		state.target = 0.0
		state.hold = 0.0
		if key == "vacuum" and _vacuum_engaged:
			_vacuum_engaged = false
			play("vacuum_stop", 0.65)
		return
	state.target = float(LOOP_GAINS[key]) * sqrt(clampf(intensity, 0.0, 1.0))
	state.hold = CONTACT_HOLD
	if key == "vacuum" and not _vacuum_engaged:
		_vacuum_engaged = true
		play("vacuum_start", 0.65)


func set_active(value: bool) -> void:
	active = value
	if not active: stop_all()


func stop_all() -> void:
	_vacuum_engaged = false
	for state: Dictionary in _loops.values():
		state.gain = 0.0
		state.target = 0.0
		state.hold = 0.0
		(state.voice as AudioStreamPlayer).stop()
		(state.voice as AudioStreamPlayer).volume_linear = 0.0
	for index in _voices.size():
		_remaining[index] = 0.0
		_gains[index] = 0.0
		_voice_kinds[index] = ""
		_voices[index].stop()
		_voices[index].volume_linear = 0.0


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.2)
	_clock += dt
	if not _allowed("ui_tool"):
		stop_all()
		return
	for index in _voices.size():
		_remaining[index] = maxf(0.0, _remaining[index] - dt)
		if not _voice_kinds[index].is_empty() and not _allowed(_voice_kinds[index]):
			_remaining[index] = 0.0
		if _remaining[index] == 0.0:
			_voices[index].stop()
			_voice_kinds[index] = ""
	for kind: String in _loops:
		var state: Dictionary = _loops[kind]
		state.hold = maxf(0.0, float(state.hold) - dt)
		if float(state.hold) == 0.0 or not _allowed(kind):
			state.target = 0.0
			if kind == "vacuum" and _vacuum_engaged:
				_vacuum_engaged = false
				play("vacuum_stop", 0.65)
		var rate := 0.030 if float(state.target) > float(state.gain) else 0.070
		state.gain = lerpf(float(state.gain), float(state.target), 1.0 - exp(-dt / rate))
		var voice: AudioStreamPlayer = state.voice
		if float(state.gain) < 0.0005:
			state.gain = 0.0
			voice.stop()
		elif voice.stream != null and not voice.playing:
			voice.play()
	_apply_levels()


func _apply_levels() -> void:
	var total := 0.0
	for index in _voices.size():
		if _remaining[index] > 0.0: total += _gains[index]
	for state: Dictionary in _loops.values(): total += float(state.gain)
	# Every asset peaks below 0.5. This budget leaves headroom for the music.
	var scale := minf(1.0, MIX_GAIN_BUDGET / maxf(total, 0.001))
	if _silent(): scale = 0.0
	for index in _voices.size(): _voices[index].volume_linear = _gains[index] * scale
	for state: Dictionary in _loops.values(): (state.voice as AudioStreamPlayer).volume_linear = float(state.gain) * scale


func debug_stats() -> Dictionary:
	var loops: Dictionary = {}
	for kind: String in _loops:
		var state: Dictionary = _loops[kind]
		loops[kind] = {"playing": (state.voice as AudioStreamPlayer).playing, "gain": state.gain, "target": state.target, "hold": state.hold}
	var playing := 0
	var playing_events: Array[String] = []
	for index in _voices.size():
		if _voices[index].playing:
			playing += 1
			playing_events.append(_voice_kinds[index])
	return {"active": active, "silent_test": _silent(), "loop_voices": _loops.size(),
		"event_voices": _voices.size(), "event_playing": playing, "loops": loops,
		"accepted": _accepted.duplicate(), "suppressed": _suppressed,
		"stream_count": _streams.size(), "child_count": get_child_count(), "playing_events": playing_events}


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_focused = false
		stop_all()
	elif what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_focused = true


func _exit_tree() -> void:
	stop_all()
