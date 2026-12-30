extends SceneTree
## Headless validation for first_person_view.gd and audio.gd.
## Run with: godot --headless --path <project> --script res://tests/test_audio_view.gd

const ViewScript: GDScript = preload("res://first_person_view.gd")
const AudioScript: GDScript = preload("res://audio.gd")

const EXPECTED_CUES: Array[String] = [
	"click",
	"deal",
	"slide",
	"shuffle",
	"offer",
	"accept",
	"refuse",
	"fold",
	"double",
	"out",
	"dealer",
	"challenge",
	"reveal",
	"win",
	"lose",
	"tie",
	"eliminate",
	"game_win",
]

var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var view: ViewScript = ViewScript.new()
	view.position = Vector3(0.0, 1.58, 4.35)
	view.name = "TestFirstPersonView"
	get_root().add_child(view)

	var audio: AudioScript = AudioScript.new()
	audio.name = "TestAudio"
	var synthesis_start: int = Time.get_ticks_usec()
	get_root().add_child(audio)
	var synthesis_ms: float = float(Time.get_ticks_usec() - synthesis_start) / 1000.0
	print("audio synthesis in _ready: %.1f ms" % synthesis_ms)

	await process_frame
	await process_frame

	_test_view(view)
	_test_audio(audio)

	# Stop active clips and give the audio server a moment to release their
	# playback objects before shutdown, avoiding leaked objects at exit.
	audio.set_muted(true)
	await create_timer(0.2).timeout
	view.queue_free()
	audio.queue_free()
	await process_frame
	await process_frame

	if _failures == 0:
		print("test_audio_view: PASS (%d checks)" % _checks)
		quit(0)
	else:
		printerr("test_audio_view: FAIL (%d of %d checks failed)" % [_failures, _checks])
		quit(1)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	printerr("[FAIL] %s" % description)


func _approx(actual: float, expected: float, tolerance: float = 0.0001) -> bool:
	return absf(actual - expected) <= tolerance


func _vec_approx(actual: Vector3, expected: Vector3, tolerance: float = 0.0001) -> bool:
	return actual.distance_to(expected) <= tolerance


func _test_view(view: ViewScript) -> void:
	print("-- first_person_view.gd --")
	var base: Vector3 = Vector3(0.0, 1.58, 4.35)
	var camera: Camera3D = view.camera
	_check(camera != null, "SeatCamera is created")
	if camera == null:
		return
	_check(camera.name == &"SeatCamera", "camera is named SeatCamera")
	_check(camera.get_parent() == view, "camera is a child of the view node")
	_check(_approx(camera.fov, 68.0), "camera fov is 68")
	_check(_approx(camera.near, 0.05), "camera near is 0.05")
	_check(_approx(camera.far, 80.0), "camera far is 80")
	_check(camera.current, "SeatCamera is current")
	_check(_vec_approx(view.position, base), "view starts at its base position")

	var events: Array[bool] = []
	view.look_mode_changed.connect(func(looking: bool) -> void: events.append(looking))
	var can_check_mouse_mode: bool = DisplayServer.get_name() != "headless"

	# Look mode toggling and signal deduplication.
	_check(not view.is_looking(), "starts in UI (not looking) mode")
	view.set_looking(true)
	_check(view.is_looking(), "set_looking(true) enters look mode")
	_check(events.size() == 1 and events[0], "look_mode_changed emits true once")
	if can_check_mouse_mode:
		_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mouse is captured while looking")
	view.set_looking(true)
	_check(events.size() == 1, "redundant set_looking(true) does not emit again")

	# Mouse look directions, sensitivity, invert, and clamping.
	view.reset_view()
	var motion_right: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_right.relative = Vector2(100.0, -100.0)
	view._input(motion_right)
	_check(_approx(view.rotation.y, -100.0 * view.look_sensitivity), "mouse right decreases yaw")
	_check(_approx(camera.rotation.x, 100.0 * view.look_sensitivity), "mouse up increases pitch")

	view.reset_view()
	view.look_sensitivity = 0.01
	var motion_small: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_small.relative = Vector2(10.0, -10.0)
	view._input(motion_small)
	_check(_approx(view.rotation.y, -0.1), "look_sensitivity affects yaw")
	_check(_approx(camera.rotation.x, 0.1), "look_sensitivity affects pitch")
	view.look_sensitivity = 0.0025

	view.reset_view()
	view.invert_y = true
	var motion_up: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_up.relative = Vector2(0.0, -100.0)
	view._input(motion_up)
	_check(_approx(camera.rotation.x, -0.25), "invert_y flips vertical look")
	view.invert_y = false

	view.reset_view()
	var motion_spin: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_spin.relative = Vector2(100000.0, 0.0)
	view._input(motion_spin)
	_check(_approx(view.rotation.y, -deg_to_rad(view.yaw_limit_deg)), "yaw clamps at right limit")
	motion_spin.relative = Vector2(-100000.0, 0.0)
	view._input(motion_spin)
	_check(_approx(view.rotation.y, deg_to_rad(view.yaw_limit_deg)), "yaw clamps at left limit")

	view.reset_view()
	var motion_vertical: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_vertical.relative = Vector2(0.0, -100000.0)
	view._input(motion_vertical)
	_check(_approx(camera.rotation.x, deg_to_rad(view.max_pitch_deg)), "pitch clamps at max_pitch_deg")
	motion_vertical.relative = Vector2(0.0, 100000.0)
	view._input(motion_vertical)
	_check(_approx(camera.rotation.x, deg_to_rad(view.min_pitch_deg)), "pitch clamps at min_pitch_deg")

	# Leaving look mode and ignoring motion while not looking.
	view.set_looking(false)
	_check(not view.is_looking(), "set_looking(false) leaves look mode")
	_check(events.size() == 2 and not events[1], "look_mode_changed emits false once")
	if can_check_mouse_mode:
		_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "mouse is visible while not looking")
	var yaw_before: float = view.rotation.y
	var pitch_before: float = camera.rotation.x
	var motion_ignored: InputEventMouseMotion = InputEventMouseMotion.new()
	motion_ignored.relative = Vector2(500.0, 500.0)
	view._input(motion_ignored)
	_check(_approx(view.rotation.y, yaw_before) and _approx(camera.rotation.x, pitch_before), "mouse motion ignored while not looking")

	# reset_view restores all view state.
	view.rotation.y = 0.5
	camera.rotation.x = -0.4
	view.position = base + Vector3(1.0, 2.0, 3.0)
	view.reset_view()
	_check(
		_approx(view.rotation.y, 0.0)
		and _approx(camera.rotation.x, 0.0)
		and _vec_approx(view.position, base),
		"reset_view restores yaw, pitch, and base position"
	)

	# Escape toggles look mode and ignores echo/release.
	var escape_press: InputEventKey = InputEventKey.new()
	escape_press.keycode = KEY_ESCAPE
	escape_press.physical_keycode = KEY_ESCAPE
	escape_press.pressed = true
	view._input(escape_press)
	_check(view.is_looking(), "Escape press enters look mode")
	_check(events.size() == 3 and events[2], "Escape toggles look_mode_changed on")

	var escape_echo: InputEventKey = InputEventKey.new()
	escape_echo.keycode = KEY_ESCAPE
	escape_echo.physical_keycode = KEY_ESCAPE
	escape_echo.pressed = true
	escape_echo.echo = true
	view._input(escape_echo)
	_check(view.is_looking(), "Escape echo does not toggle look mode")

	var escape_release: InputEventKey = InputEventKey.new()
	escape_release.keycode = KEY_ESCAPE
	escape_release.physical_keycode = KEY_ESCAPE
	escape_release.pressed = false
	view._input(escape_release)
	_check(view.is_looking(), "Escape release does not toggle look mode")

	view._input(escape_press)
	_check(not view.is_looking(), "second Escape press exits look mode")
	_check(events.size() == 4 and not events[3], "Escape toggles look_mode_changed off")

	# Lean forward while holding right mouse button, using the yaw-only basis.
	view.reset_view()
	view.set_looking(true)
	var step: float = 1.0 / 60.0
	var right_button: InputEventMouseButton = InputEventMouseButton.new()
	right_button.button_index = MOUSE_BUTTON_RIGHT
	right_button.pressed = true
	view._input(right_button)
	view._process(step)

	var expected_lean: float = 1.0 - exp(-8.0 * step)
	var expected_position: Vector3 = (
		base
		+ Vector3(0.0, 0.0, -1.0) * (0.5 * expected_lean)
		+ Vector3.DOWN * (0.10 * expected_lean)
	)
	_check(_approx(view._lean, expected_lean, 0.00001), "lean uses exponential smoothing toward 1")
	_check(_vec_approx(view.position, expected_position), "lean moves forward and down")

	view.rotation.y = PI * 0.5
	view._process(step)
	var expected_lean_turned: float = expected_lean + (1.0 - expected_lean) * (1.0 - exp(-8.0 * step))
	var turned_forward: Vector3 = Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, PI * 0.5)
	var expected_turned_position: Vector3 = (
		base
		+ turned_forward * (0.5 * expected_lean_turned)
		+ Vector3.DOWN * (0.10 * expected_lean_turned)
	)
	_check(_vec_approx(view.position, expected_turned_position), "lean uses the horizontal yaw basis")
	_check(_approx(view.position.z, base.z, 0.0001), "lean stays horizontal at a 90 degree yaw")
	_check(view.position.y < base.y and view.position.x < base.x, "lean at +90 degrees moves left and down")

	right_button.pressed = false
	view._input(right_button)
	view._process(step)
	var expected_lean_released: float = expected_lean_turned * (1.0 - (1.0 - exp(-8.0 * step)))
	_check(_approx(view._lean, expected_lean_released, 0.00001), "releasing right mouse eases lean toward 0")
	_check(view.position.y < base.y and view._lean > 0.0, "lean eases back rather than snapping")

	# Disabling look mode resets the lean immediately.
	_check(view.position.distance_to(base) > 0.01, "precondition: camera is offset while leaning")
	view.set_looking(false)
	_check(_approx(view._lean, 0.0) and _vec_approx(view.position, base), "disabling look mode resets lean and position")

	# Reduced motion blocks lean entirely.
	view.reset_view()
	view.set_looking(true)
	view.reduced_motion = true
	view.rotation.y = 0.0
	right_button.pressed = true
	view._input(right_button)
	for _step_index in range(5):
		view._process(step)
	_check(_approx(view._lean, 0.0, 0.00001) and _vec_approx(view.position, base), "reduced_motion prevents leaning")
	right_button.pressed = false
	view._input(right_button)
	view.reduced_motion = false

	# Disabling lean blocks it entirely.
	view.reset_view()
	view.lean_enabled = false
	right_button.pressed = true
	view._input(right_button)
	for _step_index in range(5):
		view._process(step)
	_check(_approx(view._lean, 0.0, 0.00001) and _vec_approx(view.position, base), "lean_enabled = false prevents leaning")
	right_button.pressed = false
	view._input(right_button)
	view.lean_enabled = true

	# Right mouse pressed before entering look mode must not carry into look mode.
	view.set_looking(false)
	view.reset_view()
	right_button.pressed = true
	view._input(right_button)
	view.set_looking(true)
	view._process(step)
	_check(_approx(view._lean, 0.0, 0.00001) and _vec_approx(view.position, base), "right mouse held outside look mode does not lean")
	right_button.pressed = false
	view._input(right_button)
	view.set_looking(false)
	view.reset_view()

	# Scripted camera pans (instant duration=0 path + cinematic locking).
	view.set_looking(true)
	view.pan_camera(Vector3(0.0, 4.5, 0.4), 0.0, -83.0, 68.0, 0.0)
	_check(view.is_cinematic(), "pan_camera enters cinematic mode")
	_check(_vec_approx(view.position, Vector3(0.0, 4.5, 0.4)), "pan_camera(0) moves to target position")
	_check(_approx(camera.rotation.x, deg_to_rad(-83.0)), "pan_camera(0) applies target pitch")
	_check(_approx(camera.fov, 68.0), "pan_camera(0) applies target fov")
	var yaw_during_cine: float = view.rotation.y
	view.handle_pointer_event(motion_right)
	_check(_approx(view.rotation.y, yaw_during_cine), "pointer motion ignored during cinematic pan")
	var pan_done := [false]
	view.pan_to_seat(0.0, func() -> void: pan_done[0] = true)
	_check(not view.is_cinematic(), "pan_to_seat(0) releases cinematic mode")
	_check(pan_done[0], "pan_to_seat(0) fires completion callback")
	_check(_vec_approx(view.position, base), "pan_to_seat(0) restores base position")
	view.set_looking(false)
	view.reset_view()


func _test_audio(audio: AudioScript) -> void:
	print("-- audio.gd --")
	var sfx_children: int = 0
	for child in audio.get_children():
		if child is AudioStreamPlayer and str(child.name).begins_with("SfxPlayer"):
			sfx_children += 1
	_check(sfx_children == 4, "audio creates a pool of 4 player children")
	_check(audio._ambience_player != null and audio._music_player != null, "audio creates ambience and music loop players")
	var players: Array[AudioStreamPlayer] = audio._players
	_check(players.size() == 4, "audio tracks 4 pool players")
	for index in range(players.size()):
		var player: AudioStreamPlayer = players[index]
		_check(player != null and player.get_parent() == audio, "pool player %d is attached to audio node" % index)
		_check(player != null and player.stream == null, "pool player %d starts idle" % index)

	var clips: Dictionary = audio._clips
	_check(clips.size() == EXPECTED_CUES.size(), "synthesizes exactly the expected cue count")
	_check(not audio.has_cue("does_not_exist"), "unknown cue is not reported")
	_check(not audio.has_cue(""), "empty cue is not reported")

	var seen_hashes: Dictionary = {}
	for cue: String in EXPECTED_CUES:
		_check(audio.has_cue(cue), "has_cue('%s') is true" % cue)
		_check(clips.has(cue), "clip dictionary contains '%s'" % cue)
		if not clips.has(cue):
			continue
		var stream: AudioStreamWAV = clips[cue] as AudioStreamWAV
		_check(stream != null, "cue '%s' is an AudioStreamWAV" % cue)
		if stream == null:
			continue
		_check(stream.format == AudioStreamWAV.FORMAT_16_BITS, "cue '%s' is 16-bit PCM" % cue)
		_check(stream.mix_rate == 22050, "cue '%s' uses 22050 Hz" % cue)
		_check(not stream.stereo, "cue '%s' is mono" % cue)
		var bytes: PackedByteArray = stream.data
		_check(bytes.size() > 0 and (bytes.size() % 2) == 0, "cue '%s' has aligned 16-bit data" % cue)
		if bytes.size() < 2:
			continue
		var sample_count: int = bytes.size() >> 1
		var seconds: float = float(sample_count) / float(stream.mix_rate)
		_check(seconds > 0.02 and seconds <= 0.45 + 0.000001, "cue '%s' duration is within 0.45 s" % cue)
		_check(absf(stream.get_length() - seconds) < 0.001, "cue '%s' reports the expected length" % cue)

		var peak: int = 0
		for sample_index in range(sample_count):
			var magnitude: int = absi(bytes.decode_s16(sample_index * 2))
			if magnitude > peak:
				peak = magnitude
		_check(peak > 1000, "cue '%s' is audible (peak %d)" % [cue, peak])
		_check(peak <= 32767, "cue '%s' does not clip" % cue)

		var first_sample: int = bytes.decode_s16(0)
		var last_sample: int = bytes.decode_s16((sample_count - 1) * 2)
		# Transient cues such as 'click' may start with a short attack step, but
		# none should open with a large jump or end on a click.
		_check(absi(first_sample) < 2000 and absi(last_sample) < 500, "cue '%s' has a controlled start and near-silent end" % cue)

		var waveform_hash: int = hash(bytes)
		_check(not seen_hashes.has(waveform_hash), "cue '%s' has a distinct waveform" % cue)
		seen_hashes[waveform_hash] = cue

	# Unknown cues and silent states do not consume pool slots.
	audio.play("does_not_exist")
	_check(audio._next_player == 0, "unknown cue does not advance the round robin")
	_check(players[0].stream == null, "unknown cue does not touch a player")

	audio.set_volume(0.0)
	audio.play("click")
	_check(audio._next_player == 0 and players[0].stream == null, "zero volume ignores play")

	audio.set_volume(0.8)
	audio.set_muted(true)
	audio.play("click")
	_check(audio._next_player == 0 and players[0].stream == null, "muted state ignores play")
	audio.set_muted(false)

	# Volume limits and dB mapping.
	audio.set_volume(-1.0)
	_check(_approx(audio._volume, 0.0), "set_volume clamps below 0")
	audio.set_volume(2.0)
	_check(_approx(audio._volume, 1.0), "set_volume clamps above 1")
	audio.set_volume(1.0)
	var click_clip: AudioStreamWAV = clips["click"] as AudioStreamWAV
	var expected_full_db: float = linear_to_db(1.0) - 6.0
	for index in range(8):
		audio.play("click")
		var player: AudioStreamPlayer = players[index % players.size()]
		_check(player.stream == click_clip, "play('click') #%d uses pool player %d" % [index, index % 4])
		_check(_approx(player.volume_db, expected_full_db, 0.001), "volume_db matches linear volume at 1.0")
		if index == 3:
			_check(audio._next_player == 0, "round robin wraps after four cues")

	audio.set_volume(0.5)
	audio.play("deal")
	_check(audio._next_player == 1, "round robin continues from player 0 after wrap")
	_check(_approx(players[0].volume_db, linear_to_db(0.5) - 6.0, 0.001), "volume_db matches linear volume at 0.5")

	# Every cue can be played and is routed to the next pool player.
	audio.set_volume(0.75)
	var start_index: int = audio._next_player
	for offset in range(EXPECTED_CUES.size()):
		var cue: String = EXPECTED_CUES[offset]
		var target_player: AudioStreamPlayer = players[(start_index + offset) % players.size()]
		var target_clip: AudioStreamWAV = clips[cue] as AudioStreamWAV
		audio.play(cue)
		_check(target_player.stream == target_clip, "play('%s') routes to the next pool player" % cue)
	_check(audio._next_player == (start_index + EXPECTED_CUES.size()) % players.size(), "round robin advances once per played cue")
