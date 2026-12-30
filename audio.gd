extends Node
## Procedural sound effects for Dealer's Call.
##
## All clips are synthesized once in _ready() as 16-bit mono 22050 Hz
## AudioStreamWAV resources. No external audio assets are needed.

const MIX_RATE: int = 22050
const POOL_SIZE: int = 4
const MAX_CLIP_SECONDS: float = 0.45
## Looping room bed (clock tick + low hum) and a quiet music loop.
const AMBIENCE_SECONDS: float = 4.0
const MUSIC_SECONDS: float = 8.0
const DEFAULT_ROOM_VOLUME: float = 0.6
const AMBIENCE_GAIN: float = 0.55
const MUSIC_GAIN: float = 0.5
const LOOP_GAIN_DB: float = -8.0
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
var _room_volume: float = DEFAULT_ROOM_VOLUME
var _muted: bool = false
var _ambience_player: AudioStreamPlayer = null
var _music_player: AudioStreamPlayer = null
var _room_bed: AudioStreamWAV = null
var _campus_bed: AudioStreamWAV = null
var _ambience_mode: String = "room"


func _ready() -> void:
	if _wave_tables.is_empty():
		_build_wave_tables()
	if _clips.is_empty():
		_build_clips()
	if _players.is_empty():
		_create_player_pool()
	if _ambience_player == null:
		_create_loop_players()
	_update_loop_players()


func _exit_tree() -> void:
	# Stop active cues and drop stream references so a clean quit does not leave
	# a playing AudioStreamPlayback alive in the audio server.
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	for loop_player in [_ambience_player, _music_player]:
		if loop_player != null and is_instance_valid(loop_player):
			loop_player.stop()
			loop_player.stream = null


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
	_update_loop_players()


func set_muted(muted: bool) -> void:
	_muted = muted
	if _muted:
		for player in _players:
			player.stop()
	_update_loop_players()


## Switches the ambience bed with the map: "room" (clock tick, lamp hum) or
## "campus" (busy college courtyard: chatter, cups, birds, breeze).
func set_ambience_mode(mode: String) -> void:
	var wanted: String = "campus" if mode == "campus" else "room"
	if wanted == _ambience_mode:
		return
	_ambience_mode = wanted
	if _ambience_player == null:
		return
	var was_playing: bool = _ambience_player.playing
	_ambience_player.stop()
	_ambience_player.stream = _campus_bed if _ambience_mode == "campus" else _room_bed
	if was_playing:
		_ambience_player.play()


func get_ambience_mode() -> String:
	return _ambience_mode


## Room bed level (ambience + music), separate from the effect volume.
func set_room_volume(linear: float) -> void:
	_room_volume = clampf(linear, 0.0, 1.0)
	_update_loop_players()


func get_room_volume() -> float:
	return _room_volume


func has_ambience() -> bool:
	return _ambience_player != null and _ambience_player.stream != null


func is_ambience_playing() -> bool:
	return _ambience_player != null and _ambience_player.playing


func is_music_playing() -> bool:
	return _music_player != null and _music_player.playing


func has_cue(cue: String) -> bool:
	return _clips.has(cue)


func _create_player_pool() -> void:
	for index in range(POOL_SIZE):
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % index
		add_child(player)
		_players.append(player)


func _create_loop_players() -> void:
	_room_bed = _build_ambience()
	_campus_bed = _build_campus_ambience()
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbienceLoop"
	_ambience_player.stream = _campus_bed if _ambience_mode == "campus" else _room_bed
	add_child(_ambience_player)
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicLoop"
	_music_player.stream = _build_music()
	add_child(_music_player)


func _update_loop_players() -> void:
	var layers: Array = [
		{"player": _ambience_player, "gain": AMBIENCE_GAIN},
		{"player": _music_player, "gain": MUSIC_GAIN},
	]
	for layer in layers:
		var player: AudioStreamPlayer = layer["player"]
		if player == null or player.stream == null:
			continue
		var linear: float = _volume * _room_volume * float(layer["gain"])
		if _muted or linear <= 0.001:
			player.stop()
			continue
		player.volume_db = linear_to_db(linear) + LOOP_GAIN_DB
		if not player.playing:
			player.play()


## 4-second seamless loop: low room tone, soft lamp hum and a clock's tick-tock.
func _build_ambience() -> AudioStreamWAV:
	var buffer: PackedFloat32Array = _new_loop_buffer(AMBIENCE_SECONDS)
	var count: int = buffer.size()
	# Low room tone: smoothed noise plus a warm 55/110 Hz lamp hum.
	var state: int = 424242
	var filtered: float = 0.0
	for i in range(count):
		state = (state * 1103515245 + 12345) & 0x7fffffff
		var white: float = float(state) * 0.000000000931322575 - 1.0
		filtered += 0.012 * (white - filtered)
		var t: float = float(i) / float(MIX_RATE)
		var hum: float = sin(TAU * 55.0 * t) * 0.012 + sin(TAU * 110.0 * t) * 0.005
		buffer[i] = filtered * 1.6 + hum
	# Clock tick-tock every half second, slightly off the loop seam.
	var tick_count: int = int(AMBIENCE_SECONDS / 0.5)
	for tick in range(tick_count):
		var at: float = 0.23 + float(tick) * 0.5
		var high: bool = tick % 2 == 0
		_add_noise(buffer, at, 0.022, 0.085, 0.0005, 150.0, 0.8, 3100 + tick)
		_add_tone(buffer, at, 0.05, 1250.0 if high else 940.0, 900.0 if high else 700.0, 0.05, Wave.TRIANGLE, 0.0008, 95.0)
	return _finish_loop_buffer(buffer)


## 6-second busy-campus loop: layered babble (noise bands wobbling like many
## far voices), short chatter bursts, a few cup clinks, soft breeze and birds.
func _build_campus_ambience() -> AudioStreamWAV:
	var buffer: PackedFloat32Array = _new_loop_buffer(6.0)
	var count: int = buffer.size()
	# Three noise bands, each with its own slow wobble, stand in for crowds.
	var states: Array[int] = [1701, 5503, 9907]
	var filters: Array[float] = [0.0, 0.0, 0.0]
	var smooth: Array[float] = [0.030, 0.140, 0.420]
	for i in range(count):
		var t: float = float(i) / float(MIX_RATE)
		var wobble_low: float = 0.55 + 0.45 * sin(TAU * 0.83 * t) * sin(TAU * 0.31 * t + 0.7)
		var wobble_mid: float = 0.50 + 0.50 * sin(TAU * 1.20 * t + 1.3) * sin(TAU * 0.47 * t)
		var wobble_hi: float = 0.40 + 0.60 * sin(TAU * 1.90 * t + 2.1) * sin(TAU * 0.61 * t + 0.4)
		var levels: Array[float] = [0.075 * wobble_low, 0.052 * wobble_mid, 0.020 * wobble_hi]
		var out: float = 0.0
		for b in range(3):
			states[b] = (states[b] * 1103515245 + 12345) & 0x7fffffff
			var white: float = float(states[b]) * 0.000000000931322575 - 1.0
			filters[b] += smooth[b] * (white - filters[b])
			out += filters[b] * levels[b]
		buffer[i] = out
	# Short chatter bursts: vowel-like tone blips at irregular times (far voices).
	var voice_seed: int = 3301
	for v in range(14):
		voice_seed = (voice_seed * 1103515245 + 12345) & 0x7fffffff
		var at: float = 0.25 + float(v) * 0.41 + float((voice_seed >> 12) % 150) / 1000.0
		if at > 5.5:
			continue
		var base_freq: float = 150.0 + float((voice_seed >> 5) % 130)
		var syllables: int = 2 + (voice_seed >> 3) % 3
		var wobble: float = 0.85 + float(v % 4) * 0.09
		for s in range(syllables):
			var s_at: float = at + float(s) * 0.14
			if s_at > 5.7:
				break
			_add_tone(buffer, s_at, 0.11, base_freq * wobble * (1.0 + 0.05 * float(s % 2)), base_freq * wobble * 0.92, 0.020, Wave.TRIANGLE, 0.03, 5.5)
			_add_tone(buffer, s_at, 0.10, base_freq * wobble * 2.02, base_freq * wobble * 1.9, 0.008, Wave.SINE, 0.03, 6.5)
	# Cup clinks and spoon taps from the cafe tables.
	var clink_times: Array[float] = [0.62, 1.94, 2.87, 4.10, 5.03]
	for c in range(clink_times.size()):
		var f: float = 1750.0 + float(c % 3) * 240.0
		_add_tone(buffer, clink_times[c], 0.20, f, f, 0.016, Wave.BELL, 0.002, 16.0)
		_add_tone(buffer, clink_times[c] + 0.012, 0.12, f * 1.52, f * 1.52, 0.008, Wave.SINE, 0.002, 22.0)
	# Birds calling now and then.
	for chirp in [[0.95, 2600.0, 3300.0], [1.06, 2800.0, 3500.0], [3.42, 2400.0, 3050.0], [4.72, 2900.0, 2350.0]]:
		_add_tone(buffer, float(chirp[0]), 0.09, float(chirp[1]), float(chirp[2]), 0.018, Wave.SINE, 0.012, 14.0)
	return _finish_loop_buffer(buffer)


## 8-second gentle music loop: four soft chords and a sparse bell line.
func _build_music() -> AudioStreamWAV:
	var buffer: PackedFloat32Array = _new_loop_buffer(MUSIC_SECONDS)
	# Each chord: [pad notes, bell arpeggio notes].
	var chords: Array = [
		[[110.0, 164.81, 261.63, 329.63], [440.0, 523.25, 659.25]],
		[[87.31, 130.81, 220.0, 261.63], [349.23, 440.0, 523.25]],
		[[130.81, 196.0, 329.63, 392.0], [523.25, 659.25, 783.99]],
		[[98.0, 146.83, 246.94, 293.66], [392.0, 493.88, 587.33]],
	]
	var chord_seconds: float = MUSIC_SECONDS / float(chords.size())
	for chord_index in range(chords.size()):
		var start: float = float(chord_index) * chord_seconds
		var pad: Array = chords[chord_index][0]
		for note in pad:
			var freq: float = float(note)
			_add_tone(buffer, start, chord_seconds - 0.06, freq, freq, 0.026, Wave.SINE, 0.32, 0.55)
			_add_tone(buffer, start, chord_seconds - 0.06, freq * 1.003, freq * 1.003, 0.012, Wave.TRIANGLE, 0.4, 0.55)
		var bells: Array = chords[chord_index][1]
		for bell_index in range(bells.size()):
			var bell_freq: float = float(bells[bell_index])
			_add_tone(buffer, start + 0.22 + float(bell_index) * 0.6, 0.9, bell_freq, bell_freq, 0.02, Wave.BELL, 0.01, 3.4)
	return _finish_loop_buffer(buffer)


func _new_loop_buffer(seconds: float) -> PackedFloat32Array:
	var buffer: PackedFloat32Array = PackedFloat32Array()
	buffer.resize(maxi(1, int(seconds * float(MIX_RATE))))
	return buffer


func _finish_loop_buffer(buffer: PackedFloat32Array) -> AudioStreamWAV:
	var stream: AudioStreamWAV = _finish_buffer(buffer)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = buffer.size()
	return stream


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
