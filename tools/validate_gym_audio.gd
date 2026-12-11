extends SceneTree
## Pinned Godot wrapper only. Physical output stays muted unless the user
## explicitly requests -- --shop-test --audition-audio.
const SFX := preload("res://scripts/gym_interaction_audio.gd")
const EVENTS := ["mud_release", "hammer", "crystal_break", "hair_lift", "vacuum_pickup", "vacuum_start", "vacuum_stop", "sack_spawn", "sack_pickup", "sack_fill", "bin_drop", "coin", "complete", "ui_tool", "ui_tab", "ui_reset", "ui_camera", "ui_helper"]
var checks := 0
var failures := 0
var sfx: Node
var preferences: Node
var ledger_before: Dictionary
var identities: Array[int] = []

func _initialize() -> void:
	if "--shop-test" not in OS.get_cmdline_user_args():
		printerr("Gym audio validation requires -- --shop-test.")
		quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GYM AUDIO: " + message)

func advance(seconds: float) -> void:
	for _step in ceili(seconds / 0.01): sfx.tick(0.01)

func voices() -> Array[AudioStreamPlayer]:
	var result: Array[AudioStreamPlayer] = []
	for child: Node in sfx.get_children():
		if child is AudioStreamPlayer: result.append(child as AudioStreamPlayer)
	return result

func all_stopped() -> bool:
	for voice in voices():
		if voice.playing: return false
	return true

func check_pool() -> void:
	var current: Array[int] = []
	for voice in voices(): current.append(voice.get_instance_id())
	check(current == identities and current.size() == 13, "Interactions retain the fixed five-loop/eight-event voice pool")

func check_sources() -> void:
	var stream_count := 0
	for voice in voices():
		identities.append(voice.get_instance_id())
		if not str(voice.name).begins_with("Loop"): continue
		var stream := voice.stream as AudioStreamWAV
		check(stream != null and stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.mix_rate == 44100 and not stream.stereo, "Loop uses complete mono PCM16: " + str(voice.name))
		if stream == null: continue
		var frames := stream.data.size() / 2
		check(frames == 176400 and stream.loop_begin == 0 and stream.loop_end == frames - 1 and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Loop boundaries stay within the actual four-second PCM data: " + str(voice.name))
		stream_count += 1
	check(stream_count == 5 and int(sfx.debug_stats().stream_count) == 18, "Every contact loop and discrete interaction has an audio asset")
	for kind: String in EVENTS:
		check(sfx.play(kind), "Interaction starts its own cue: " + kind)
		if "--audition-audio" in OS.get_cmdline_user_args():
			await create_timer(0.50 if kind != "complete" else 1.0).timeout
		else:
			advance(0.20)
	check_pool()

func check_envelopes_and_bursts() -> void:
	sfx.stop_all()
	sfx.set_loop("brush", 1.0)
	sfx.tick(0.015)
	var state: Dictionary = sfx.debug_stats().loops.brush
	check(state.playing and float(state.gain) > 0.0 and float(state.gain) < float(state.target), "Brush contact enters through a smooth attack")
	advance(1.0)
	check(not sfx.debug_stats().loops.brush.playing, "Unrefreshed brush contact releases without stale input")
	sfx.set_loop("vacuum", 1.0)
	var start_count: int = sfx.debug_stats().accepted.get("vacuum_start", 0)
	for _frame in 30:
		sfx.set_loop("vacuum", 0.8)
		sfx.tick(0.01)
	check(int(sfx.debug_stats().accepted.vacuum_start) == start_count and sfx.debug_stats().loops.vacuum.playing, "Held vacuum sustains one loop without repeated motor startup")
	sfx.set_loop("vacuum", 0.0)
	var stop_count: int = sfx.debug_stats().accepted.get("vacuum_stop", 0)
	advance(1.0)
	check(int(sfx.debug_stats().accepted.vacuum_stop) == stop_count and not sfx.debug_stats().loops.vacuum.playing, "Vacuum release gives one tail and stops its loop")
	sfx.stop_all()
	advance(1.1)
	var coins_before: int = sfx.debug_stats().accepted.get("coin", 0)
	for _coin in 432: sfx.play("coin")
	check(int(sfx.debug_stats().accepted.coin) - coins_before == 1 and int(sfx.debug_stats().suppressed) >= 431, "A 432-coin reward burst becomes one restrained tick")
	check(sfx.play("complete"), "Completion remains available during a reward burst")
	for kind: String in ["hammer", "mud_release", "sack_fill", "sack_pickup", "ui_tool", "ui_reset", "ui_tab", "crystal_break"]:
		sfx.play(kind)
	check("complete" in sfx.debug_stats().playing_events, "Low-priority sounds cannot steal the completion cue")
	var total_gain := 0.0
	for voice in voices(): total_gain += voice.volume_linear
	check(total_gain <= 1.3001, "Concurrent voices preserve a bounded mix gain budget")
	check_pool()
	if preferences.silent_test:
		var silent := true
		for voice in voices(): silent = silent and voice.volume_linear == 0.0
		check(silent, "Normal shop validation exercises streams with physical output muted")

func start_contacts() -> void:
	sfx.stop_all()
	advance(1.1)
	sfx.set_loop("hose", 1.0)
	sfx.set_loop("squeegee", 0.8)
	sfx.play("hammer")
	sfx.tick(0.02)

func check_pause_preferences_and_context() -> void:
	start_contacts()
	preferences.effects_enabled = false
	sfx.tick(0.01)
	check(all_stopped() and not sfx.play("hammer"), "Global effects mute stops and blocks every Gym effect")
	preferences.effects_enabled = true
	sfx.tick(0.01)
	check(all_stopped(), "Unmuting never replays an old contact or event")
	start_contacts()
	preferences.focused = false
	sfx.tick(0.01)
	check(all_stopped() and not sfx.play("hammer"), "Global background state blocks Gym audio")
	preferences.focused = true
	start_contacts()
	sfx._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(all_stopped() and not sfx.play("coin"), "Application focus loss stops Gym streams immediately")
	sfx._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	sfx.tick(0.01)
	check(all_stopped(), "Focus return cannot resurrect stale sounds")
	start_contacts()
	paused = true
	sfx.tick(0.01)
	check(all_stopped() and not sfx.play("hammer"), "A paused SceneTree cannot emit Gym effects")
	paused = false
	start_contacts()
	sfx.set_active(false)
	check(all_stopped() and not sfx.play("ui_tool"), "An inactive Gym effect node stops and rejects cues")
	sfx.set_active(true)
	sfx.tick(0.01)
	check(all_stopped(), "Reactivation waits for a fresh interaction")
	start_contacts()
	preferences.context = "off"
	sfx.tick(0.01)
	check(all_stopped() and not sfx.play("coin"), "Off audio context immediately stops Gym effects")
	preferences.context = "home"
	advance(1.1)
	check(not sfx.play("hammer") and sfx.play("ui_tool"), "Non-cleaning context allows UI feedback while blocking tool work")
	sfx.set_loop("brush", 1.0)
	advance(1.0)
	check(not sfx.debug_stats().loops.brush.playing, "The home context cannot activate cleaning loops")
	preferences.context = "cleaning"
	check_pool()

func run() -> void:
	preferences = root.get_node("GameAudio")
	preferences.effects_enabled = true
	preferences.focused = true
	preferences.context = "cleaning"
	ledger_before = root.get_node("ShopState")._capture_state().duplicate(true)
	sfx = SFX.new()
	root.add_child(sfx)
	sfx.set_process(false)
	await check_sources()
	check_envelopes_and_bursts()
	check_pause_preferences_and_context()
	check(root.get_node("ShopState")._capture_state() == ledger_before, "Audio never changes the player's production ledger")
	sfx.stop_all()
	sfx.free()
	preferences._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	preferences.free()
	await create_timer(0.15).timeout
	await process_frame
	print("GYM_AUDIO_VALIDATION %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
