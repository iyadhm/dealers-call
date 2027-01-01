class_name SupabaseRelay
extends Relay
## Supabase Realtime relay (Phoenix channels over one WebSocket). Free tier, no
## server of our own: the room code is the channel topic
## "realtime:dealers_call_<CODE>" and every message is broadcast to the other
## peers in that channel. Works in the desktop build and in the web export.

## Public project URL and publishable key (safe to ship in a web build).
const URL_TEMPLATE := "wss://soaumlzwlsiscnimwoid.supabase.co/realtime/v1/websocket?apikey=%s&vsn=1.0.0"
const API_KEY := "sb_publishable_gGPwhzUvJKcqlAiaoI7EnQ_JNbA6yyV"
const HEARTBEAT_SECONDS := 20.0

var _ws: WebSocketPeer = WebSocketPeer.new()
var _topic: String = ""
var _ref: int = 0
var _opened: bool = false
var _joined_channel: bool = false
var _failed: bool = false
var _closed_emitted: bool = false
var _hb: float = 0.0


func connect_room(url: String, code: String) -> void:
	_topic = "realtime:dealers_call_%s" % code.strip_edges().to_upper()
	var ws_url: String = url if url != "" else URL_TEMPLATE % API_KEY
	_opened = false
	_joined_channel = false
	_failed = false
	_closed_emitted = false
	_hb = 0.0
	_ws = WebSocketPeer.new()
	var err: int = _ws.connect_to_url(ws_url)
	if err != OK:
		_failed = true
		_emit_closed("Could not open the connection.")


func poll(delta: float) -> void:
	if _failed:
		return
	_ws.poll()
	var state: int = _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _opened:
			_opened = true
			opened.emit()
			_send_join()
		while _ws.get_available_packet_count() > 0:
			var raw: String = _ws.get_packet().get_string_from_utf8()
			_handle(raw)
		_hb += delta
		if _hb >= HEARTBEAT_SECONDS:
			_hb = 0.0
			_send_json({"topic": "phoenix", "event": "heartbeat", "payload": {}, "ref": _next_ref()})
	elif state == WebSocketPeer.STATE_CLOSED:
		_emit_closed("Connection closed.")


func send_message(data: Dictionary) -> void:
	if not _joined_channel:
		return
	_send_json({
		"topic": _topic,
		"event": "broadcast",
		"payload": {"type": "broadcast", "event": "msg", "payload": data},
		"ref": _next_ref(),
	})


func leave() -> void:
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close(1000, "bye")
	_emit_closed("")


func is_joined() -> bool:
	return _joined_channel


func _next_ref() -> String:
	_ref += 1
	return str(_ref)


func _send_json(data: Dictionary) -> void:
	if _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_ws.send_text(JSON.stringify(data))


func _send_join() -> void:
	_send_json({
		"topic": _topic,
		"event": "phx_join",
		"payload": {
			"config": {
				"broadcast": {"ack": false, "self": false},
				"presence": {"enabled": false},
				"private": false,
			},
			"access_token": API_KEY,
		},
		"ref": _next_ref(),
	})


func _handle(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed
	var event: String = str(msg.get("event", ""))
	if event == "phx_reply":
		if _joined_channel:
			return
		var payload: Dictionary = msg.get("payload", {})
		var status: String = str(payload.get("status", ""))
		if status == "ok":
			_joined_channel = true
			joined.emit()
		elif status == "error":
			_failed = true
			_emit_closed("Could not join the room.")
		return
	if event == "system":
		var sys_payload: Dictionary = msg.get("payload", {})
		if str(sys_payload.get("status", "")) == "error" and not _joined_channel:
			_failed = true
			_emit_closed("Could not join the room.")
		return
	if event == "broadcast":
		var payload2: Dictionary = msg.get("payload", {})
		var inner: Variant = payload2.get("payload", {})
		if inner is Dictionary:
			message_received.emit(inner)
		return


func _emit_closed(reason: String) -> void:
	if _closed_emitted:
		return
	_closed_emitted = true
	closed.emit(reason)
