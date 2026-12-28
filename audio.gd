extends Node
## Procedural sound effects for Dealer's Call.
##
## All clips are synthesized once in _ready() as 16-bit mono 22050 Hz
## AudioStreamWAV resources. No external audio assets are needed.

const MIX_RATE: int = 22050
const POOL_SIZE: int = 4
const MAX_CLIP_SECONDS: float = 0.45
const OUTPUT_GAIN_DB: float = -6.0
const TABLE_SIZE: int = 1024
const TABLE_MASK: int = 1023
const TABLE_STEP_PER_HZ: float = float(TABLE_SIZE) / float(MIX_RATE)

enum Wave {
	SINE,
	TRIANGLE,
	BELL,
	BUZZ,
}

var _clips: Dictionary = {}
var _wave_tables: Array[PackedFloat32Array] = []
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _volume: float = 0.8
var _muted: bool = false


func _ready() -> void:
	if _wave_tables.is_empty():
		_build_wave_tables()
	if _clips.is_empty():
		_build_clips()
	if _players.is_empty():
		_create_player_pool()


func _exit_tree() -> void:
	# Stop active cues and drop stream references so a clean quit does not leave
	# a playing AudioStreamPlayback alive in the audio server.
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null


func play(cue: String, gain: float = 1.0) -> void:
	if _muted or _volume <= 0.0:
		return
	if not _clips.has(cue) or _players.is_empty():
		return
	var player: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stream = _clips[cue] as AudioStream
	player.volume_db = linear_to_db(maxf(_volume * clampf(gain, 0.0, 1.0), 0.0001)) + OUTPUT_GAIN_DB
	player.play()


func set_volume(linear: float) -> void:
	_volume = clampf(linear, 0.0, 1.0)


func set_muted(muted: bool) -> void:
	_muted = muted
	if _muted:
		for player in _players:
			player.stop()


func has_cue(cue: String) -> bool:
	return _clips.has(cue)


func _create_player_pool() -> void:
	for index in range(POOL_SIZE):
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % index
		add_child(player)
		_players.append(player)


func _build_wave_tables() -> void:
	# Single-cycle tables keep synthesis fast and allocation-light. Any waveform
	# change (e.g. card tap versus bell chime) only swaps which table is read.
	var sine_table: PackedFloat32Array = PackedFloat32Array()
	var triangle_table: PackedFloat32Array = PackedFloat32Array()
	var bell_table: PackedFloat32Array = PackedFloat32Array()
	var buzz_table: PackedFloat32Array = PackedFloat32Array()
	sine_table.resize(TABLE_SIZE)
	triangle_table.resize(TABLE_SIZE)
	bell_table.resize(TABLE_SIZE)
	buzz_table.resize(TABLE_SIZE)
	var triangle_scale: float = 2.0 / PI
	for index in range(TABLE_SIZE):
		var phase: float = TAU * float(index) / float(TABLE_SIZE)
		var fundamental: float = sin(phase)
		var second: float = sin(phase * 2.0)
		var third: float = sin(phase * 3.0)
		sine_table[index] = fundamental
		triangle_table[index] = triangle_scale * asin(fundamental)
		bell_table[index] = (fundamental + 0.34 * second + 0.15 * third) / 1.3
		buzz_table[index] = (fundamental + 0.5 * second + 0.25 * third) / 1.65
	_wave_tables.append(sine_table)
	_wave_tables.append(triangle_table)
	_wave_tables.append(bell_table)
	_wave_tables.append(buzz_table)


func _build_clips() -> void:
	_clips["click"] = _build_click()
	_clips["deal"] = _build_deal()
	_clips["slide"] = _build_slide()
	_clips["shuffle"] = _build_shuffle()
	_clips["offer"] = _build_offer()
	_clips["accept"] = _build_accept()
	_clips["refuse"] = _build_refuse()
	_clips["fold"] = _build_fold()
	_clips["double"] = _build_double()
	_clips["out"] = _build_out()
	_clips["dealer"] = _build_dealer()
	_clips["challenge"] = _build_challenge()
	_clips["reveal"] = _build_reveal()
	_clips["win"] = _build_win()
	_clips["lose"] = _build_lose()
	_clips["tie"] = _build_tie()
	_clips["eliminate"] = _build_eliminate()
	_clips["game_win"] = _build_game_win()


func _build_click() -> AudioStreamWAV:
	# Tiny bright UI click: filtered noise transient plus a fast sine blip.
	var buffer: PackedFloat32Array = _new_buffer(0.06)
	_add_noise(buffer, 0.0, 0.012, 0.34, 0.0004, 120.0, 0.9, 1101)
	_add_tone(buffer, 0.0, 0.04, 1650.0, 900.0, 0.45, Wave.SINE, 0.0008, 55.0)
	_add_tone(buffer, 0.0, 0.024, 3200.0, 1800.0, 0.18, Wave.TRIANGLE, 0.0005, 85.0)
	return _finish_buffer(buffer)


func _build_deal() -> AudioStreamWAV:
	# Card swish with a crisp paper snap and low tap body.
	var buffer: PackedFloat32Array = _new_buffer(0.12)
	_add_noise(buffer, 0.0, 0.075, 0.30, 0.004, 28.0, 0.25, 1201, 0.8)
	_add_noise(buffer, 0.055, 0.035, 0.36, 0.0006, 95.0, 0.95, 1202)
	_add_tone(buffer, 0.055, 0.065, 520.0, 210.0, 0.38, Wave.TRIANGLE, 0.001, 42.0)
	_add_tone(buffer, 0.055, 0.03, 1040.0, 700.0, 0.12, Wave.SINE, 0.001, 70.0)
	return _finish_buffer(buffer)


func _build_slide() -> AudioStreamWAV:
	# Longer felt slide: low swoosh, brightening hiss, and a small settle tap.
	var buffer: PackedFloat32Array = _new_buffer(0.21)
	_add_noise(buffer, 0.0, 0.20, 0.40, 0.04, 5.0, 0.16, 1301, 0.55)
	_add_noise(buffer, 0.01, 0.16, 0.24, 0.03, 6.5, 0.65, 1302, 0.95)
	_add_noise(buffer, 0.17, 0.03, 0.20, 0.001, 85.0, 0.8, 1303)
	_add_tone(buffer, 0.17, 0.035, 320.0, 180.0, 0.12, Wave.TRIANGLE, 0.002, 60.0)
	return _finish_buffer(buffer)


func _build_shuffle() -> AudioStreamWAV:
	# Seven quick riffle ticks over a quiet felt bed.
	var buffer: PackedFloat32Array = _new_buffer(0.20)
	_add_noise(buffer, 0.0, 0.19, 0.16, 0.03, 4.5, 0.2, 1400)
	for index in range(7):
		var offset: float = 0.01 + float(index) * 0.026
		var amplitude: float = 0.34 - 0.03 * absf(float(index) - 3.0)
		_add_noise(buffer, offset, 0.02, amplitude, 0.0006, 85.0, 0.85, 1410 + index * 7, 0.55)
	return _finish_buffer(buffer)


func _build_offer() -> AudioStreamWAV:
	# Chip thunk followed by a short rising two-note wager chime.
	var buffer: PackedFloat32Array = _new_buffer(0.19)
	_add_noise(buffer, 0.0, 0.025, 0.22, 0.0008, 70.0, 0.55, 1501)
	_add_tone(buffer, 0.0, 0.09, 190.0, 130.0, 0.30, Wave.TRIANGLE, 0.002, 24.0)
	_add_tone(buffer, 0.03, 0.10, 520.0, 760.0, 0.32, Wave.SINE, 0.004, 10.0)
	_add_tone(buffer, 0.08, 0.10, 780.0, 1140.0, 0.22, Wave.BELL, 0.004, 12.0)
	return _finish_buffer(buffer)


func _build_accept() -> AudioStreamWAV:
	# Rising major arpeggio C-E-G with a quiet octave sparkle.
	var buffer: PackedFloat32Array = _new_buffer(0.30)
	_add_tone(buffer, 0.0, 0.12, 523.25, 523.25, 0.34, Wave.BELL, 0.003, 9.0)
	_add_tone(buffer, 0.075, 0.13, 659.25, 659.25, 0.32, Wave.BELL, 0.003, 10.0)
	_add_tone(buffer, 0.15, 0.14, 783.99, 783.99, 0.34, Wave.BELL, 0.003, 10.0)
	_add_tone(buffer, 0.15, 0.08, 1046.5, 1046.5, 0.10, Wave.SINE, 0.003, 14.0)
	return _finish_buffer(buffer)


func _build_refuse() -> AudioStreamWAV:
	# Two falling, slightly sour triangle notes over a low buzz.
	var buffer: PackedFloat32Array = _new_buffer(0.22)
	_add_noise(buffer, 0.0, 0.016, 0.18, 0.0008, 80.0, 0.45, 1701)
	_add_tone(buffer, 0.0, 0.08, 311.13, 293.66, 0.34, Wave.TRIANGLE, 0.004, 11.0)
	_add_tone(buffer, 0.085, 0.115, 233.08, 196.0, 0.36, Wave.TRIANGLE, 0.004, 11.0)
	_add_tone(buffer, 0.085, 0.10, 116.54, 98.0, 0.24, Wave.BUZZ, 0.004, 18.0)
	return _finish_buffer(buffer)


func _build_fold() -> AudioStreamWAV:
	# Downward card toss whoosh, a falling triangle sigh, and a soft landing.
	var buffer: PackedFloat32Array = _new_buffer(0.19)
	_add_noise(buffer, 0.0, 0.14, 0.36, 0.02, 9.0, 0.75, 1801, 0.18)
	_add_tone(buffer, 0.03, 0.13, 330.0, 130.0, 0.30, Wave.TRIANGLE, 0.012, 18.0)
	_add_noise(buffer, 0.135, 0.035, 0.22, 0.0008, 70.0, 0.75, 1802)
	_add_tone(buffer, 0.135, 0.045, 240.0, 110.0, 0.15, Wave.SINE, 0.002, 50.0)
	return _finish_buffer(buffer)


func _build_double() -> AudioStreamWAV:
	# Two coin-like bell hits climbing a fifth, each with a tiny attack tick.
	var buffer: PackedFloat32Array = _new_buffer(0.23)
	_add_noise(buffer, 0.0, 0.014, 0.22, 0.0005, 90.0, 0.85, 1901)
	_add_tone(buffer, 0.0, 0.10, 659.25, 659.25, 0.32, Wave.BELL, 0.002, 13.0)
	_add_noise(buffer, 0.07, 0.014, 0.24, 0.0005, 90.0, 0.85, 1902)
	_add_tone(buffer, 0.07, 0.14, 987.77, 987.77, 0.35, Wave.BELL, 0.002, 11.0)
	_add_tone(buffer, 0.07, 0.09, 1318.51, 1318.51, 0.12, Wave.SINE, 0.002, 15.0)
	_add_tone(buffer, 0.07, 0.08, 329.63, 329.63, 0.12, Wave.TRIANGLE, 0.004, 10.0)
	return _finish_buffer(buffer)


func _build_out() -> AudioStreamWAV:
	# Player is out: descending whoosh and falling tones ending in a low drop.
	var buffer: PackedFloat32Array = _new_buffer(0.28)
	_add_noise(buffer, 0.0, 0.18, 0.30, 0.02, 10.0, 0.65, 2001, 0.18)
	_add_tone(buffer, 0.0, 0.22, 440.0, 196.0, 0.32, Wave.TRIANGLE, 0.006, 6.5)
	_add_tone(buffer, 0.04, 0.17, 220.0, 110.0, 0.26, Wave.SINE, 0.008, 7.0)
	_add_tone(buffer, 0.17, 0.10, 98.0, 55.0, 0.32, Wave.SINE, 0.004, 18.0)
	return _finish_buffer(buffer)


func _build_dealer() -> AudioStreamWAV:
	# Wooden knock and a two-note triangle chime for the dealer button.
	var buffer: PackedFloat32Array = _new_buffer(0.26)
	_add_noise(buffer, 0.0, 0.03, 0.25, 0.0008, 65.0, 0.45, 2101)
	_add_tone(buffer, 0.0, 0.11, 392.0, 392.0, 0.30, Wave.TRIANGLE, 0.003, 10.0)
	_add_tone(buffer, 0.075, 0.18, 587.33, 587.33, 0.32, Wave.TRIANGLE, 0.003, 9.0)
	_add_tone(buffer, 0.075, 0.13, 1174.66, 1174.66, 0.10, Wave.SINE, 0.003, 15.0)
	return _finish_buffer(buffer)


func _build_challenge() -> AudioStreamWAV:
	# Tense rising buzz stack with a percussive hit and a warning triangle rise.
	var buffer: PackedFloat32Array = _new_buffer(0.31)
	_add_noise(buffer, 0.0, 0.04, 0.28, 0.001, 45.0, 0.6, 2201)
	_add_tone(buffer, 0.0, 0.10, 130.0, 80.0, 0.26, Wave.SINE, 0.003, 17.0)
	_add_tone(buffer, 0.0, 0.28, 196.0, 277.18, 0.26, Wave.BUZZ, 0.01, 3.0)
	_add_tone(buffer, 0.05, 0.23, 246.94, 369.99, 0.20, Wave.BUZZ, 0.012, 3.2)
	_add_tone(buffer, 0.15, 0.14, 587.33, 783.99, 0.16, Wave.TRIANGLE, 0.02, 6.0)
	return _finish_buffer(buffer)


func _build_reveal() -> AudioStreamWAV:
	# Swelling inhale noise, two bell tones, and a rising sparkle.
	var buffer: PackedFloat32Array = _new_buffer(0.36)
	_add_noise(buffer, 0.0, 0.11, 0.22, 0.07, 7.0, 0.2, 2301, 0.75)
	_add_tone(buffer, 0.03, 0.30, 880.0, 880.0, 0.26, Wave.BELL, 0.02, 7.5)
	_add_tone(buffer, 0.075, 0.25, 1318.51, 1318.51, 0.21, Wave.BELL, 0.018, 8.5)
	_add_tone(buffer, 0.09, 0.13, 659.25, 1318.51, 0.11, Wave.SINE, 0.03, 9.0)
	return _finish_buffer(buffer)


func _build_win() -> AudioStreamWAV:
	# Bright major arpeggio C-E-G-C with a warm pad and sparkle.
	var buffer: PackedFloat32Array = _new_buffer(0.39)
	_add_tone(buffer, 0.0, 0.22, 261.63, 261.63, 0.11, Wave.SINE, 0.02, 5.5)
	_add_tone(buffer, 0.0, 0.12, 523.25, 523.25, 0.30, Wave.BELL, 0.002, 9.0)
	_add_tone(buffer, 0.065, 0.13, 659.25, 659.25, 0.29, Wave.BELL, 0.002, 9.0)
	_add_tone(buffer, 0.13, 0.13, 783.99, 783.99, 0.29, Wave.BELL, 0.002, 9.0)
	_add_tone(buffer, 0.19, 0.18, 1046.5, 1046.5, 0.33, Wave.BELL, 0.002, 8.0)
	_add_tone(buffer, 0.19, 0.09, 1318.51, 1318.51, 0.11, Wave.SINE, 0.004, 12.0)
	_add_noise(buffer, 0.19, 0.10, 0.10, 0.005, 18.0, 0.95, 2401)
	return _finish_buffer(buffer)


func _build_lose() -> AudioStreamWAV:
	# Descending G-E-C line with sagging tones, a low octave, and a quiet sigh.
	var buffer: PackedFloat32Array = _new_buffer(0.38)
	_add_noise(buffer, 0.02, 0.18, 0.11, 0.05, 5.5, 0.3, 2501)
	_add_tone(buffer, 0.0, 0.12, 392.0, 392.0, 0.30, Wave.TRIANGLE, 0.004, 9.0)
	_add_tone(buffer, 0.085, 0.12, 329.63, 329.63, 0.29, Wave.TRIANGLE, 0.004, 9.0)
	_add_tone(buffer, 0.17, 0.18, 261.63, 246.94, 0.33, Wave.TRIANGLE, 0.006, 7.0)
	_add_tone(buffer, 0.17, 0.17, 130.81, 123.47, 0.18, Wave.SINE, 0.006, 8.0)
	_add_tone(buffer, 0.17, 0.11, 196.0, 185.0, 0.09, Wave.BUZZ, 0.01, 9.0)
	return _finish_buffer(buffer)


func _build_tie() -> AudioStreamWAV:
	# Neutral repeated A with a low octave and a touch of unresolved tension.
	var buffer: PackedFloat32Array = _new_buffer(0.27)
	_add_tone(buffer, 0.0, 0.11, 440.0, 440.0, 0.30, Wave.BELL, 0.003, 11.0)
	_add_tone(buffer, 0.095, 0.16, 440.0, 440.0, 0.31, Wave.BELL, 0.003, 10.0)
	_add_tone(buffer, 0.095, 0.15, 220.0, 220.0, 0.14, Wave.SINE, 0.005, 9.0)
	_add_tone(buffer, 0.16, 0.08, 466.16, 466.16, 0.10, Wave.TRIANGLE, 0.005, 11.0)
	return _finish_buffer(buffer)


func _build_eliminate() -> AudioStreamWAV:
	# Heavy elimination impact: noise hit, falling sub/buzz, and low rumble.
	var buffer: PackedFloat32Array = _new_buffer(0.35)
	_add_noise(buffer, 0.0, 0.06, 0.42, 0.0008, 40.0, 0.5, 2601, 0.25)
	_add_tone(buffer, 0.0, 0.30, 150.0, 44.0, 0.42, Wave.SINE, 0.002, 7.0)
	_add_tone(buffer, 0.02, 0.25, 196.0, 65.0, 0.20, Wave.BUZZ, 0.008, 4.5)
	_add_noise(buffer, 0.02, 0.18, 0.20, 0.006, 11.0, 0.32, 2602, 0.12)
	_add_tone(buffer, 0.14, 0.13, 65.0, 34.0, 0.25, Wave.TRIANGLE, 0.01, 6.0)
	return _finish_buffer(buffer)


func _build_game_win() -> AudioStreamWAV:
	# Grander fanfare: G-C-E-G run into a C6 fanfare chord with sparkle.
	var buffer: PackedFloat32Array = _new_buffer(0.42)
	_add_tone(buffer, 0.0, 0.20, 261.63, 261.63, 0.11, Wave.SINE, 0.015, 5.0)
	_add_tone(buffer, 0.0, 0.10, 392.0, 392.0, 0.25, Wave.BELL, 0.002, 11.0)
	_add_tone(buffer, 0.055, 0.11, 523.25, 523.25, 0.27, Wave.BELL, 0.002, 10.0)
	_add_tone(buffer, 0.11, 0.11, 659.25, 659.25, 0.28, Wave.BELL, 0.002, 10.0)
	_add_tone(buffer, 0.165, 0.11, 783.99, 783.99, 0.29, Wave.BELL, 0.002, 10.0)
	_add_tone(buffer, 0.22, 0.16, 1046.5, 1046.5, 0.33, Wave.BELL, 0.002, 9.0)
	_add_tone(buffer, 0.25, 0.14, 783.99, 783.99, 0.15, Wave.TRIANGLE, 0.003, 9.0)
	_add_tone(buffer, 0.25, 0.14, 523.25, 523.25, 0.15, Wave.TRIANGLE, 0.003, 9.0)
	_add_noise(buffer, 0.22, 0.11, 0.10, 0.004, 16.0, 0.95, 2701)
	return _finish_buffer(buffer)


func _new_buffer(duration: float) -> PackedFloat32Array:
	var max_samples: int = int(MAX_CLIP_SECONDS * float(MIX_RATE))
	var sample_count: int = clampi(int(duration * float(MIX_RATE)), 1, max_samples)
	var buffer: PackedFloat32Array = PackedFloat32Array()
	buffer.resize(sample_count)
	return buffer


func _finish_buffer(buffer: PackedFloat32Array) -> AudioStreamWAV:
	var sample_count: int = buffer.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(sample_count * 2)
	var offset: int = 0
	# Cue gains are mixed with headroom (peaks stay below full scale), so the
	# float-to-PCM pass needs no clamping or normalization.
	for value: float in buffer:
		data.encode_s16(offset, int(value * 32767.0))
		offset += 2
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = data
	return stream


func _add_tone(
	buffer: PackedFloat32Array,
	start_time: float,
	duration: float,
	freq_start: float,
	freq_end: float,
	amplitude: float,
	waveform: int,
	attack: float = 0.004,
	decay: float = 8.0
) -> void:
	var total_samples: int = buffer.size()
	var start_index: int = int(maxf(start_time, 0.0) * float(MIX_RATE))
	if start_index >= total_samples:
		return
	var requested: int = int(duration * float(MIX_RATE))
	var count: int = mini(requested, total_samples - start_index)
	if count <= 0:
		return

	var table: PackedFloat32Array = _wave_tables[waveform]
	var decay_step: float = exp(-decay / float(MIX_RATE))
	var phase: float = 0.0
	var phase_step: float = freq_start * TABLE_STEP_PER_HZ
	var phase_step_delta: float = 0.0
	if count > 1:
		phase_step_delta = (freq_end - freq_start) * TABLE_STEP_PER_HZ / float(count - 1)
	var attack_samples: int = mini(int(attack * float(MIX_RATE)), count)
	var attack_step: float = 0.0
	if attack_samples > 0:
		attack_step = 1.0 / float(attack_samples)
	var fade_samples: int = mini(int(minf(0.006, duration * 0.3) * float(MIX_RATE)), count)
	var fade_start: int = count - fade_samples
	var fade_delta: float = 0.0
	if fade_samples > 0:
		fade_delta = 1.0 / float(fade_samples)
	var env: float = amplitude
	var out_index: int = start_index

	if attack_samples <= fade_start:
		# Attack ramp.
		for attack_index in range(attack_samples):
			phase += phase_step
			phase_step += phase_step_delta
			var level: float = float(attack_index + 1) * attack_step
			buffer[out_index] += table[int(phase) & TABLE_MASK] * env * level
			out_index += 1
			env *= decay_step
		# Main decaying body.
		for _body_step in range(attack_samples, fade_start):
			phase += phase_step
			phase_step += phase_step_delta
			buffer[out_index] += table[int(phase) & TABLE_MASK] * env
			out_index += 1
			env *= decay_step
		# Short release fade to avoid end clicks.
		var fade_level: float = 1.0
		for _fade_index in range(fade_samples):
			phase += phase_step
			phase_step += phase_step_delta
			buffer[out_index] += table[int(phase) & TABLE_MASK] * env * fade_level
			out_index += 1
			env *= decay_step
			fade_level -= fade_delta
	else:
		# Very short tones can overlap attack and release; handle both per sample.
		for step in range(count):
			phase += phase_step
			phase_step += phase_step_delta
			var value: float = table[int(phase) & TABLE_MASK] * env
			if step < attack_samples:
				value *= float(step + 1) * attack_step
			if step >= fade_start:
				value *= 1.0 - float(step - fade_start) * fade_delta
			buffer[out_index] += value
			out_index += 1
			env *= decay_step


func _add_noise(
	buffer: PackedFloat32Array,
	start_time: float,
	duration: float,
	amplitude: float,
	attack: float,
	decay: float,
	smooth_start: float,
	seed_value: int,
	smooth_end: float = -1.0
) -> void:
	var total_samples: int = buffer.size()
	var start_index: int = int(maxf(start_time, 0.0) * float(MIX_RATE))
	if start_index >= total_samples:
		return
	var requested: int = int(duration * float(MIX_RATE))
	var count: int = mini(requested, total_samples - start_index)
	if count <= 0:
		return

	var decay_step: float = exp(-decay / float(MIX_RATE))
	var target_smooth: float = smooth_end if smooth_end >= 0.0 else smooth_start
	var smooth_step: float = 0.0
	if count > 1:
		smooth_step = (target_smooth - smooth_start) / float(count - 1)
	var smooth_value: float = smooth_start
	var attack_samples: int = mini(int(attack * float(MIX_RATE)), count)
	var attack_step: float = 0.0
	if attack_samples > 0:
		attack_step = 1.0 / float(attack_samples)
	var fade_samples: int = mini(int(minf(0.008, duration * 0.3) * float(MIX_RATE)), count)
	var fade_start: int = count - fade_samples
	var fade_step: float = 0.0
	if fade_samples > 0:
		fade_step = 1.0 / float(fade_samples)
	var fade_level: float = 1.0
	var state: int = seed_value & 0x7fffffff
	if state == 0:
		state = 1
	var filtered: float = 0.0
	var env: float = amplitude
	var out_index: int = start_index
	for step in range(count):
		state = (state * 1103515245 + 12345) & 0x7fffffff
		var white: float = float(state) * 0.000000000931322575 - 1.0
		filtered += smooth_value * (white - filtered)
		smooth_value += smooth_step
		var value: float = filtered * env
		if step < attack_samples:
			value *= float(step + 1) * attack_step
		if step >= fade_start:
			value *= fade_level
			fade_level -= fade_step
		buffer[out_index] += value
		out_index += 1
		env *= decay_step
