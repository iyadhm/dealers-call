class_name MemoryRelay
extends Relay
## In-memory relay for headless tests. Relays that connect with the same room
## code talk to each other through a shared bus. No network is used.

static var _rooms: Dictionary = {}
var _code: String = ""
var _inbox: Array[Dictionary] = []
var _joined: bool = false
var _dead: bool = false


static func reset_bus() -> void:
	_rooms.clear()


func connect_room(_url: String, code: String) -> void:
	_code = code.strip_edges().to_upper()
	_joined = true
	_dead = false
	if not _rooms.has(_code):
		_rooms[_code] = []
	_rooms[_code].append(self)
	opened.emit()
	joined.emit()


func send_message(data: Dictionary) -> void:
	if not _joined or _dead:
		return
	for peer in _rooms.get(_code, []):
		if peer != self and is_instance_valid(peer) and not peer._dead:
			peer._inbox.append(data.duplicate(true))


func poll(_delta: float) -> void:
	if _dead:
		return
	while not _inbox.is_empty():
		var msg: Dictionary = _inbox.pop_front()
		message_received.emit(msg)


func leave() -> void:
	_joined = false
	var list: Array = _rooms.get(_code, [])
	list.erase(self)
	closed.emit("")


## Simulates a sudden network drop: the peer stops sending and receiving, and
## its connection-closed signal fires.
func drop() -> void:
	if _dead:
		return
	_dead = true
	_joined = false
	var list: Array = _rooms.get(_code, [])
	list.erase(self)
	closed.emit("Connection lost.")


func restore() -> void:
	if not _dead:
		return
	_dead = false
	_joined = true
	if not _rooms.has(_code):
		_rooms[_code] = []
	if not _rooms[_code].has(self):
		_rooms[_code].append(self)
	_inbox.clear()


func is_joined() -> bool:
	return _joined
