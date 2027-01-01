class_name OnlineSession
extends RefCounted
## Drives one online room. The host browser runs the real GameController and
## sends every human seat a private snapshot after each change. Client browsers
## only send actions and draw the snapshots they get. The transport is a Relay
## (Supabase Realtime in the game, an in-memory bus in tests).

signal lobby_updated(info: Dictionary)
signal game_ready(info: Dictionary)
signal connection_lost(reason: String)
## A chat line to show above a seat (0 = you, 1.. = the other seats in your view).
signal chat_received(local_seat: int, text: String)

const CODE_LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 5
const PEER_HELLO_INTERVAL := 1.0
const PEER_TIMEOUT := 7.0
const LOBBY_INTERVAL := 1.0
const SNAPSHOT_RESEND_INTERVAL := 1.5
const PROTOCOL_VERSION := 1
const CHAT_MAX_LEN := 40
const CHAT_MIN_INTERVAL := 2.0

var relay: Relay = null
var controller: GameController = null
var is_host: bool = false
var code: String = ""
var peer_id: String = ""
var profile: Dictionary = {}
var map_id: String = "terrace"

var connected: bool = false
var started: bool = false

var _host_id: String = ""
var _seats: Array[Dictionary] = []
var _time: float = 0.0
var _hello_timer: float = 0.0
var _lobby_timer: float = 0.0
var _snap_timer: float = 0.0
var _dirty: bool = false
var _seq: int = 0
var _view_seat: int = 0
var _last_seq: int = -1
var _status: String = ""
var _closed: bool = false
var _host_seen: float = 0.0
var _waiting_host: bool = false
var _client_players: Array = []
var _chat_last: Dictionary = {}
var _last_chat_sent: float = -100.0


# ---------------------------------------------------------------------------
# Setup

func setup_host(relay_in: Relay, host_profile: Dictionary, room_code: String = "", fixed_peer_id: String = "") -> void:
	is_host = true
	relay = relay_in
	profile = host_profile.duplicate(true)
	code = room_code.strip_edges().to_upper() if room_code != "" else _make_code()
	peer_id = fixed_peer_id if fixed_peer_id != "" else _load_peer_id()
	map_id = str(profile.get("map", "terrace"))
	_host_id = peer_id
	_seats = [{
		"peer": peer_id,
		"name": _clean_name(str(profile.get("name", "Player"))),
		"character": _safe_character(str(profile.get("character", ""))),
		"host": true,
		"last_seen": 0.0,
		"human": true,
		"index": 0,
	}]
	_chat_last.clear()
	_last_chat_sent = -100.0
	_status = "Opening room %s..." % code
	_wire_relay()
	relay.connect_room("", code)


func setup_client(relay_in: Relay, room_code: String, client_profile: Dictionary, fixed_peer_id: String = "") -> void:
	is_host = false
	relay = relay_in
	profile = client_profile.duplicate(true)
	code = room_code.strip_edges().to_upper()
	peer_id = fixed_peer_id if fixed_peer_id != "" else _load_peer_id()
	map_id = str(profile.get("map", "terrace"))
	_chat_last.clear()
	_last_chat_sent = -100.0
	_status = "Connecting to room %s..." % code
	_wire_relay()
	relay.connect_room("", code)


func _wire_relay() -> void:
	relay.opened.connect(_on_relay_opened)
	relay.joined.connect(_on_relay_joined)
	relay.message_received.connect(_on_message)
	relay.closed.connect(_on_relay_closed)


func _on_relay_opened() -> void:
	if _closed:
		return
	_set_status("Connected. Joining room %s..." % code)


func _on_relay_joined() -> void:
	if _closed:
		return
	connected = true
	if is_host:
		_status = "Room ready. Share the code."
		_emit_lobby()
		_broadcast_lobby()
	else:
		_hello_timer = 0.0
		_waiting_host = true
		_host_seen = _time
		_send_hello()
		_set_status("In room %s. Waiting for the host..." % code)


# ---------------------------------------------------------------------------
# Per-frame pump

func update(delta: float) -> void:
	if relay == null or _closed:
		return
	_time += delta
	relay.poll(delta)
	if _closed:
		return
	if is_host:
		_update_host(delta)
	else:
		_update_client(delta)


func _update_host(delta: float) -> void:
	if not connected:
		return
	# Drop silent lobby guests, and let a bot take over a silent player in a match.
	var timed_out: Array[Dictionary] = []
	for seat in _seats:
		if bool(seat.get("host", false)):
			continue
		if _time - float(seat.get("last_seen", 0.0)) > PEER_TIMEOUT:
			timed_out.append(seat)
	if not timed_out.is_empty():
		for seat in timed_out:
			if started:
				if bool(seat.get("human", true)):
					seat["human"] = false
					if controller != null:
						controller.set_seat_human(int(seat.get("index", 0)), false)
					_dirty = true
			else:
				_seats.erase(seat)
		if not started:
			_emit_lobby()
			_broadcast_lobby()

	if not started:
		_lobby_timer += delta
		if _lobby_timer >= LOBBY_INTERVAL:
			_lobby_timer = 0.0
			_broadcast_lobby()
		return

	if _dirty:
		_dirty = false
		_snap_timer = 0.0
		_flush_snapshots()
	elif _snap_timer >= SNAPSHOT_RESEND_INTERVAL:
		_snap_timer = 0.0
		_flush_snapshots()
	else:
		_snap_timer += delta


func _update_client(delta: float) -> void:
	if not connected:
		return
	_hello_timer += delta
	if _hello_timer >= PEER_HELLO_INTERVAL:
		_hello_timer = 0.0
		_send_hello()
	if _waiting_host and _time - _host_seen > PEER_TIMEOUT:
		_lost("The host did not answer. The room may be closed.")


func _send_hello() -> void:
	relay.send_message({
		"t": "hello",
		"v": PROTOCOL_VERSION,
		"id": peer_id,
		"name": _clean_name(str(profile.get("name", "Player"))),
		"character": _safe_character(str(profile.get("character", ""))),
	})


# ---------------------------------------------------------------------------
# Host side: start match, apply actions, send snapshots

func host_start() -> bool:
	if not is_host or started or controller == null or not connected:
		return false
	if _seats.is_empty():
		return false
	# The table size chosen in the main menu is the seat count. Human seats are
	# filled from the room, and the rest are bots.
	var total: int = clampi(int(profile.get("seats", 4)), GameController.MIN_SEATS, GameController.MAX_SEATS)
	if _seats.size() > total:
		total = mini(_seats.size(), GameController.MAX_SEATS)
	var configs: Array[Dictionary] = []
	var used: Array[String] = []
	for i in range(mini(_seats.size(), total)):
		var seat: Dictionary = _seats[i]
		seat["index"] = i
		configs.append({
			"name": str(seat.get("name", "Player")),
			"character": str(seat.get("character", "")),
			"human": true,
		})
		used.append(str(seat.get("character", "")))
	var pool: Array[String] = []
	for id in GameController.character_ids():
		if not used.has(id):
			pool.append(id)
	var pool_index: int = 0
	while configs.size() < total and pool_index < pool.size():
		configs.append({"name": "", "character": pool[pool_index], "human": false})
		pool_index += 1
	while configs.size() < total:
		configs.append({"name": "", "character": "", "human": false})

	controller.action_hook = Callable(self, "on_human_action")
	if not controller.state_changed.is_connected(_on_controller_state_changed):
		controller.state_changed.connect(_on_controller_state_changed)
	controller.set_win_target(int(profile.get("win_target", GameController.WIN_TARGET)))
	started = true
	_status = "Match started."
	_seq = 0
	controller.start_online_match(total, _make_seed(), configs)
	_dirty = true
	_emit_lobby()
	return true


func _make_seed() -> int:
	var seed_value: int = int(Time.get_unix_time_from_system()) ^ randi()
	return posmod(seed_value, 2147483000) + 1


func _on_controller_state_changed() -> void:
	_dirty = true


## Called by the GameController for the local human's action. On the host it
## applies at seat 0; on a client it is sent to the host.
func on_human_action(action: String, arg: int = 0) -> bool:
	if _closed or not started:
		return false
	if is_host:
		if controller == null:
			return false
		if action == "next_round":
			var ok: bool = controller.apply_next_round()
			_dirty = true
			return ok
		var applied: bool = controller.apply_seat_action(0, action, arg)
		if applied:
			_dirty = true
		return applied
	relay.send_message({"t": "act", "id": peer_id, "action": action, "arg": arg})
	return true


func _flush_snapshots() -> void:
	if not is_host or controller == null or not connected:
		return
	for seat in _seats:
		if bool(seat.get("host", false)):
			continue
		if not bool(seat.get("human", true)):
			continue
		var peer: String = str(seat.get("peer", ""))
		var index: int = int(seat.get("index", 0))
		if index < 0 or controller.players.size() <= index:
			continue
		_seq += 1
		var snap: Dictionary = controller.get_snapshot(index)
		snap["t"] = "snap"
		snap["to"] = peer
		snap["seq"] = _seq
		relay.send_message(snap)


func _host_message(t: String, msg: Dictionary) -> void:
	match t:
		"hello":
			_on_hello(msg)
		"act":
			_on_client_act(str(msg.get("id", "")), msg)
		"bye":
			_on_client_bye(str(msg.get("id", "")))
		"chat":
			_on_client_chat(str(msg.get("id", "")), msg)


func _on_hello(msg: Dictionary) -> void:
	var from: String = str(msg.get("id", ""))
	if from == "" or from == peer_id:
		return
	var seat: Dictionary = _find_seat(from)
	if not seat.is_empty():
		seat["last_seen"] = _time
		if started:
			if not bool(seat.get("human", true)):
				seat["human"] = true
				if controller != null:
					controller.set_seat_human(int(seat.get("index", 0)), true)
				_dirty = true
			return
		# Still in the lobby: keep name and character up to date.
		var new_name: String = _clean_name(str(msg.get("name", seat.get("name", "Player"))))
		var new_char: String = _safe_character(str(msg.get("character", seat.get("character", ""))))
		if new_name != str(seat.get("name", "")) or new_char != str(seat.get("character", "")):
			seat["name"] = new_name
			seat["character"] = new_char
			_emit_lobby()
			_broadcast_lobby()
		return
	if started:
		relay.send_message({"t": "reject", "to": from, "reason": "The match has already started."})
		return
	var max_seats: int = clampi(int(profile.get("seats", 4)), GameController.MIN_SEATS, GameController.MAX_SEATS)
	if _seats.size() >= max_seats:
		relay.send_message({"t": "reject", "to": from, "reason": "The room is full."})
		return
	_seats.append({
		"peer": from,
		"name": _clean_name(str(msg.get("name", "Player"))),
		"character": _safe_character(str(msg.get("character", ""))),
		"host": false,
		"last_seen": _time,
		"human": true,
		"index": _seats.size(),
	})
	_emit_lobby()
	_broadcast_lobby()


func _on_client_act(from: String, msg: Dictionary) -> void:
	if not started or controller == null:
		return
	var seat: Dictionary = _find_seat(from)
	if seat.is_empty() or bool(seat.get("host", false)):
		return
	seat["last_seen"] = _time
	var index: int = int(seat.get("index", 0))
	var action: String = str(msg.get("action", ""))
	var arg: int = int(msg.get("arg", 0))
	if action == "next_round":
		if controller.apply_next_round():
			_dirty = true
		return
	if controller.apply_seat_action(index, action, arg):
		_dirty = true


## Client chat arrives at the host. The host cleans the text, allows one
## message per seat every CHAT_MIN_INTERVAL seconds, shows it locally and
## re-sends it with the seat number so every player sees the right bubble.
func _on_client_chat(from: String, msg: Dictionary) -> void:
	if not started or controller == null:
		return
	var seat: Dictionary = _find_seat(from)
	if seat.is_empty() or bool(seat.get("host", false)):
		return
	seat["last_seen"] = _time
	var index: int = int(seat.get("index", 0))
	var clean: String = clean_chat(str(msg.get("text", "")))
	if clean == "":
		return
	if _time - float(_chat_last.get(index, -100.0)) < CHAT_MIN_INTERVAL:
		return
	_chat_last[index] = _time
	chat_received.emit(index, clean)
	_broadcast_chat(from, index, clean)


## Sends a chat line for the local player (host or client). Empty text and
## messages sent too fast are ignored. The bubble for your own seat appears
## right away; other players get it through the host.
func send_chat(text: String) -> bool:
	if _closed or not started:
		return false
	var clean: String = clean_chat(text)
	if clean == "":
		return false
	if _time - _last_chat_sent < CHAT_MIN_INTERVAL:
		return false
	_last_chat_sent = _time
	chat_received.emit(0, clean)
	if is_host:
		_broadcast_chat(peer_id, 0, clean)
	else:
		relay.send_message({"t": "chat", "id": peer_id, "text": clean})
	return true


func _broadcast_chat(from_peer: String, seat_index: int, text: String) -> void:
	relay.send_message({"t": "chat", "v": PROTOCOL_VERSION, "from": from_peer, "seat": seat_index, "text": text})


## Cleans a chat line: trim, keep it on one line, remove control characters
## and cut it to CHAT_MAX_LEN characters. Returns "" when nothing is left.
static func clean_chat(text: String) -> String:
	var out: String = ""
	for i in range(text.length()):
		var code: int = text.unicode_at(i)
		if code < 32 or code == 127:
			out += " "
		else:
			out += text.substr(i, 1)
	out = out.strip_edges()
	if out.length() > CHAT_MAX_LEN:
		out = out.substr(0, CHAT_MAX_LEN).strip_edges()
	return out


func _on_client_bye(from: String) -> void:
	var seat: Dictionary = _find_seat(from)
	if seat.is_empty():
		return
	if started:
		if bool(seat.get("human", true)):
			seat["human"] = false
			if controller != null:
				controller.set_seat_human(int(seat.get("index", 0)), false)
			_dirty = true
	else:
		_seats.erase(seat)
		_emit_lobby()
		_broadcast_lobby()


# ---------------------------------------------------------------------------
# Client side

func _client_message(t: String, msg: Dictionary) -> void:
	match t:
		"lobby":
			if started:
				return
			_host_seen = _time
			_waiting_host = true
			_host_id = str(msg.get("host", _host_id))
			map_id = str(msg.get("map", map_id))
			var players: Array = []
			var i: int = 0
			for p_variant in msg.get("players", []):
				var p: Dictionary = p_variant
				players.append({
					"name": str(p.get("name", "Player")),
					"host": bool(p.get("host", false)),
					"connected": true,
				})
				if str(p.get("peer", "")) == peer_id:
					_view_seat = i
				i += 1
			_client_players = players
			_status = "In room %s. Waiting for the host to start..." % code
			lobby_updated.emit(_client_lobby_info(players))
		"snap":
			if str(msg.get("to", "")) != peer_id:
				return
			_host_seen = _time
			_waiting_host = true
			var seq: int = int(msg.get("seq", 0))
			if seq <= _last_seq:
				return
			_last_seq = seq
			var first: bool = not started
			if first:
				started = true
				_view_seat = int(msg.get("view_seat", _view_seat))
				if controller != null:
					controller.action_hook = Callable(self, "on_human_action")
					controller.third_person = true
					controller.simulate_bots = false
				game_ready.emit({"map": map_id, "code": code, "role": "client", "view_seat": _view_seat})
			if controller != null:
				controller.apply_snapshot(msg)
		"chat":
			# Only the host's copy carries a seat number; raw client copies are skipped.
			if not started or not msg.has("seat") or controller == null:
				return
			var chat_text: String = clean_chat(str(msg.get("text", "")))
			var seat_total: int = controller.players.size()
			if chat_text == "" or seat_total <= 0:
				return
			var host_seat: int = clampi(int(msg.get("seat", -1)), 0, seat_total - 1)
			var local_seat: int = posmod(host_seat - _view_seat, seat_total)
			if local_seat == 0:
				return
			chat_received.emit(local_seat, chat_text)
		"reject":
			if str(msg.get("to", "")) != peer_id:
				return
			_lost(str(msg.get("reason", "Could not join the room.")))


func _client_lobby_info(players: Array) -> Dictionary:
	return {
		"role": "client",
		"code": code,
		"players": players,
		"can_start": false,
		"started": started,
		"status": _status,
		"max_seats": players.size(),
		"map": map_id,
		"view_seat": _view_seat,
	}


# ---------------------------------------------------------------------------
# Lobby info and messages

func _lobby_info() -> Dictionary:
	var players: Array = []
	for seat in _seats:
		players.append({
			"name": str(seat.get("name", "Player")),
			"host": bool(seat.get("host", false)),
			"connected": bool(seat.get("human", true)),
		})
	return {
		"role": "host" if is_host else "client",
		"code": code,
		"players": players,
		"can_start": is_host and not started and _seats.size() >= 1,
		"started": started,
		"status": _status,
		"max_seats": clampi(int(profile.get("seats", 4)), GameController.MIN_SEATS, GameController.MAX_SEATS),
		"map": map_id,
	}


func _emit_lobby() -> void:
	lobby_updated.emit(_lobby_info())


func _broadcast_lobby() -> void:
	if not connected:
		return
	var players: Array = []
	for seat in _seats:
		players.append({
			"peer": str(seat.get("peer", "")),
			"name": str(seat.get("name", "Player")),
			"host": bool(seat.get("host", false)),
		})
	relay.send_message({
		"t": "lobby",
		"v": PROTOCOL_VERSION,
		"code": code,
		"host": peer_id,
		"players": players,
		"started": started,
		"map": map_id,
	})


func _on_message(msg: Dictionary) -> void:
	if _closed:
		return
	var t: String = str(msg.get("t", ""))
	if is_host:
		if t == "snapack" or t == "reject":
			return
		_host_message(t, msg)
	else:
		if t == "lobby" or t == "snap" or t == "reject" or t == "chat":
			_client_message(t, msg)


func _set_status(text: String) -> void:
	_status = text
	if not started:
		if is_host:
			_emit_lobby()
		else:
			lobby_updated.emit(_client_lobby_info(_client_players))


func _lost(reason: String) -> void:
	if _closed:
		return
	_closed = true
	if relay != null:
		relay.leave()
	connection_lost.emit(reason)


func leave() -> void:
	if _closed:
		return
	_closed = true
	if relay != null:
		if connected:
			relay.send_message({"t": "bye", "id": peer_id})
		relay.leave()
	_release_controller()


func _release_controller() -> void:
	if controller == null:
		return
	if controller.action_hook.is_valid() and controller.action_hook.get_object() == self:
		controller.action_hook = Callable()
	if controller.state_changed.is_connected(_on_controller_state_changed):
		controller.state_changed.disconnect(_on_controller_state_changed)


func _on_relay_closed(reason: String) -> void:
	if _closed:
		return
	_closed = true
	_release_controller()
	connection_lost.emit(reason if reason != "" else "Connection closed.")


# ---------------------------------------------------------------------------
# Helpers

func _find_seat(peer: String) -> Dictionary:
	for seat in _seats:
		if str(seat.get("peer", "")) == peer:
			return seat
	return {}


static func _make_code() -> String:
	var out: String = ""
	for i in range(CODE_LENGTH):
		out += CODE_LETTERS[randi() % CODE_LETTERS.length()]
	return out


static func _clean_name(text: String) -> String:
	var cleaned: String = text.strip_edges()
	if cleaned == "":
		return "Player"
	if cleaned.length() > 14:
		cleaned = cleaned.substr(0, 14)
	return cleaned


static func _safe_character(id: String) -> String:
	if GameController.character_info(id).is_empty():
		return GameController.DEFAULT_HUMAN_CHARACTER
	return id


static func _random_id() -> String:
	var out: String = ""
	for i in range(12):
		out += CODE_LETTERS[randi() % CODE_LETTERS.length()].to_lower()
	return out


## Stable per-tab id on the web (sessionStorage survives a refresh, and two
## tabs stay different players), random per process on desktop.
static func _load_peer_id() -> String:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var jb: Object = Engine.get_singleton("JavaScriptBridge")
		var existing: Variant = jb.call("eval", "window.sessionStorage ? (sessionStorage.getItem('dealers_call_peer') || '') : ''", true)
		if existing is String and str(existing) != "":
			return str(existing)
		var nid: String = _random_id()
		jb.call("eval", "try { sessionStorage.setItem('dealers_call_peer', '%s'); } catch (e) {}" % nid, true)
		return nid
	return _random_id()
