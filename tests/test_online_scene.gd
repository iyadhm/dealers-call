extends SceneTree
## Headless integration test for the online flow through the real scene + HUD:
## host opens Play Online, creates a room; a second scene joins with the code;
## the host starts; both scenes enter the match view and stay in sync.
## Run: godot --headless --path <project> --script res://tests/test_online_scene.gd

var _checks: int = 0
var _failures: int = 0


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("  FAIL: %s" % message)


func expect_eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		print("  FAIL: %s (expected %s, got %s)" % [message, str(expected), str(actual)])


func _initialize() -> void:
	_run.call_deferred()


func _wait_frames(count: int) -> void:
	for i in range(count):
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _run() -> void:
	MemoryRelay.reset_bus()
	var scene: PackedScene = load("res://main.tscn")
	var host_main = scene.instantiate()
	host_main.online_relay_override = MemoryRelay.new()
	root.add_child(host_main)
	var client_main = scene.instantiate()
	client_main.online_relay_override = MemoryRelay.new()
	root.add_child(client_main)
	await _wait_frames(3)

	var hh = host_main.hud
	var ch = client_main.hud
	check(hh.is_main_menu_open(), "host main menu shows")
	check(ch.is_main_menu_open(), "client main menu shows")

	# Host: type a name, press Play Online, then Create Room.
	hh._name_edit.text = "Hosty"
	hh._on_name_changed("Hosty")
	hh._on_play_online_pressed()
	check(hh.is_online_lobby_open(), "Play Online opens the lobby on the host")
	hh._on_online_create_pressed()
	await _wait_frames(3)
	check(host_main.online_session != null and host_main.online_session.is_host, "host session created")
	if host_main.online_session == null:
		print("Online scene: %d checks, %d failures" % [_checks, _failures])
		quit(1)
		return
	await _wait(0.2)
	await _wait_frames(2)
	var room_code: String = host_main.online_session.code
	check(hh._online_room_label.text.contains(room_code), "host lobby shows the room code")
	check(hh._online_start_btn.visible, "host lobby shows Start Match")

	# Client: type a name, open the lobby, type the code, press Join Room.
	ch._name_edit.text = "Guesty"
	ch._on_name_changed("Guesty")
	ch._on_character_pressed("farida")
	ch._on_play_online_pressed()
	ch._online_code_edit.text = room_code.to_lower()
	ch._on_online_join_pressed()
	check(client_main.online_session != null and not client_main.online_session.is_host, "client session created")
	await _wait(0.4)
	await _wait_frames(2)
	check(host_main.online_session._seats.size() == 2, "host lobby lists the guest")
	check(ch._online_room_label.text.contains(room_code), "client lobby shows the room code")
	check(not ch._online_start_btn.visible, "client does not get a Start button")
	check(ch._online_players_label.text.contains("Guesty"), "client lobby lists itself")
	check(hh._online_players_label.text.contains("Hosty") and hh._online_players_label.text.contains("Guesty"), "host lobby lists both players")

	# Host starts the match.
	hh._on_online_start_pressed()
	await _wait(0.3)
	await _wait_frames(3)
	check(not hh.is_main_menu_open(), "host leaves the main menu after Start")
	check(not hh.is_online_lobby_open(), "host lobby closes after Start")
	check(not ch.is_main_menu_open(), "client leaves the main menu on the first snapshot")
	check(not ch.is_online_lobby_open(), "client lobby closes on the first snapshot")
	var hc: GameController = host_main.controller
	var cc: GameController = client_main.controller
	expect_eq(hc.players.size(), 4, "host table has 4 seats (2 players + 2 bots)")
	expect_eq(hc.players[0].name, "Hosty", "host is seat 0 on the host")
	expect_eq(hc.players[1].name, "Guesty", "client sits at seat 1 on the host")
	check(hc.players[2].human == false and hc.players[3].human == false, "empty seats are bots")
	expect_eq(cc.players.size(), 4, "client table has 4 seats")
	expect_eq(cc.players[0].name, "Guesty", "client is seat 0 on its own screen")
	expect_eq(cc.players[3].name, "Hosty", "host sits clockwise behind the client on its screen")
	expect_eq(cc.phase, hc.phase, "client phase matches host right after the deal")
	expect_eq(cc.round_number, hc.round_number, "client round matches host")
	check(host_main.online_session != null and host_main.online_session.started, "host session is running")
	check(client_main.online_session != null and client_main.online_session.started, "client session is running")
	check(hh._gameplay_root.visible, "host gameplay HUD is visible")
	check(ch._gameplay_root.visible, "client gameplay HUD is visible")

	# Let the deal animations finish; the client must not run bots itself.
	await _wait(2.2)
	await _wait_frames(3)
	expect_eq(cc.phase, hc.phase, "client phase still matches host after the deal animation")
	check(not cc.has_pending_bot_action(), "client never thinks a bot is pending")
	for k in range(4):
		var host_index: int = (1 + k) % 4
		expect_eq(cc.players[k].bankroll, hc.players[host_index].bankroll, "client seat %d bankroll matches host" % k)
		expect_eq(cc.players[k].name, hc.players[host_index].name, "client seat %d name matches host" % k)
	check(cc.players[0].character_id == "farida" and hc.players[1].character_id == "farida", "client keeps its chosen character (client has '%s', host sees '%s')" % [cc.players[0].character_id, hc.players[1].character_id])

	# Leaving the room takes the client back to the main menu.
	ch._on_online_leave_pressed()
	await _wait_frames(3)
	check(ch.is_main_menu_open(), "client returns to the main menu after leaving")
	check(client_main.online_session == null, "client session is cleared on leave")
	check(not cc.action_hook.is_valid(), "client controller hook is cleared on leave")

	host_main._on_online_leave_requested()
	await _wait_frames(3)
	check(hh.is_main_menu_open(), "host returns to the main menu after leaving")
	check(host_main.online_session == null, "host session is cleared on leave")

	print("Online scene: %d checks, %d failures" % [_checks, _failures])
	if _failures > 0:
		quit(1)
	else:
		quit(0)
