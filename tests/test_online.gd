extends SceneTree
## Headless tests for online play. A host session and two client sessions talk
## through the in-memory relay and drive a full match with the real session,
## snapshot and controller code.
## Run: godot --headless --path <project> --script res://tests/test_online.gd
## Add "-- --live" to also check the real Supabase Realtime connection.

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


func _pump(sessions: Array, seconds: float) -> void:
	var steps: int = maxi(1, int(ceil(seconds / 0.05)))
	for i in range(steps):
		for session in sessions:
			if session != null and session is OnlineSession:
				session.update(0.05)


func _act_human(session: OnlineSession) -> bool:
	var c: GameController = session.controller
	if c == null or c.players.is_empty():
		return false
	if c.phase == GameController.PHASE_ROUND_END or c.phase == GameController.PHASE_GAME_OVER:
		return false
	if c.can_human_double():
		c.human_double()
		return true
	if c.can_human_go_out():
		c.human_go_out()
		return true
	if c.can_human_takeover():
		if c.round_number % 2 == 0:
			c.human_take_dealer()
		else:
			c.human_decline_takeover()
		return true
	if c.can_human_respond_offer():
		c.human_respond_offer(c.round_number % 2 == 0)
		return true
	if c.can_human_offer():
		if c.phase == GameController.PHASE_OFFERS:
			c.human_request_offer(maxi(1, c.max_human_offer() / 10))
		else:
			c.human_challenge()
		return true
	if c.can_human_challenge_or_fold():
		c.human_fold()
		return true
	return false


func _profile(pname: String, character: String) -> Dictionary:
	return {
		"name": pname,
		"character": character,
		"seats": 3,
		"map": "terrace",
		"win_target": 1000000,
	}


func _check_same_as_host(label: String, host: OnlineSession, client: OnlineSession) -> void:
	var hc: GameController = host.controller
	var cc: GameController = client.controller
	var n: int = hc.players.size()
	var r: int = client._view_seat
	expect_eq(cc.phase, hc.phase, "%s phase matches host" % label)
	expect_eq(cc.round_number, hc.round_number, "%s round matches host" % label)
	expect_eq(cc.status_text, hc.status_text, "%s status matches host" % label)
	expect_eq(cc.win_target, hc.win_target, "%s win target matches host" % label)
	expect_eq(cc.dealer_index, posmod(hc.dealer_index - r, n), "%s dealer rotation" % label)
	for k in range(n):
		var host_index: int = (r + k) % n
		var hs: GameController.Seat = hc.players[host_index]
		var cs: GameController.Seat = cc.players[k]
		expect_eq(cs.name, hs.name, "%s seat %d name" % [label, k])
		expect_eq(cs.bankroll, hs.bankroll, "%s seat %d bankroll" % [label, k])
		expect_eq(cs.character_id, hs.character_id, "%s seat %d character" % [label, k])
		expect_eq(cs.eliminated, hs.eliminated, "%s seat %d eliminated" % [label, k])
		expect_eq(cs.folded, hs.folded, "%s seat %d folded" % [label, k])
		if k == 0:
			expect_eq(cs.hand, hs.hand, "%s own hand visible" % label)


func _run() -> void:
	MemoryRelay.reset_bus()
	var host := OnlineSession.new()
	host.controller = GameController.new()
	host.lobby_updated.connect(func(_info: Dictionary) -> void: pass)
	var lost_messages: Array[String] = []
	host.connection_lost.connect(func(reason: String) -> void: lost_messages.append(reason))
	host.setup_host(MemoryRelay.new(), _profile("Host", "malek"), "", "p_host")
	check(host.connected, "host joins the room")
	check(host.code.length() == OnlineSession.CODE_LENGTH, "host gets a 5-letter room code")

	var c1 := OnlineSession.new()
	c1.controller = GameController.new()
	var c1_lobbies: Array[Dictionary] = []
	c1.lobby_updated.connect(func(info: Dictionary) -> void: c1_lobbies.append(info))
	c1.setup_client(MemoryRelay.new(), host.code, _profile("Ziad Fan", "ziad"), "p_c1")
	var c2 := OnlineSession.new()
	c2.controller = GameController.new()
	c2.setup_client(MemoryRelay.new(), host.code, _profile("Nour Fan", "nour"), "p_c2")
	var c3 := OnlineSession.new()
	c3.controller = GameController.new()
	var c3_lost: Array[String] = []
	c3.connection_lost.connect(func(reason: String) -> void: c3_lost.append(reason))
	c3.setup_client(MemoryRelay.new(), host.code, _profile("Extra", "karim"), "p_c3")

	_pump([host, c1, c2, c3], 0.3)
	expect_eq(host._seats.size(), 3, "host keeps host + 2 clients (room size 3)")
	check(c1.connected, "client 1 is connected")
	check(c3_lost.size() == 1 and c3_lost[0].contains("full"), "a fourth player is told the room is full")
	check(not c1_lobbies.is_empty(), "client 1 got lobby updates")
	if not c1_lobbies.is_empty():
		var last_lobby: Dictionary = c1_lobbies[c1_lobbies.size() - 1]
		expect_eq(last_lobby.get("role", ""), "client", "client lobby role")
		expect_eq(last_lobby.get("code", ""), host.code, "client lobby carries the room code")
		expect_eq((last_lobby.get("players", []) as Array).size(), 3, "client sees 3 players in the room")
	expect_eq(c1._view_seat, 1, "client 1 is seat 1")
	expect_eq(c2._view_seat, 2, "client 2 is seat 2")

	# Host starts the match with the two clients; no bots needed for 3 seats.
	check(host.host_start(), "host starts the match")
	_pump([host, c1, c2], 0.3)
	check(c1.started, "client 1 received the first snapshot")
	check(c2.started, "client 2 received the first snapshot")
	var hc: GameController = host.controller
	expect_eq(hc.players.size(), 3, "match has 3 seats")
	check(hc.players[0].human and hc.players[1].human and hc.players[2].human, "all three seats are human")
	check(hc.third_person and hc.simulate_bots, "host runs third-person rules and runs bots")
	check(not c1.controller.simulate_bots, "client never simulates bots")
	check(not c1.controller.has_pending_bot_action(), "client has no pending bot action")

	# Hidden hands: a snapshot for seat 1 never carries another seat's cards.
	var snap1: Dictionary = hc.get_snapshot(1)
	var raw_players: Array = snap1.get("players", [])
	expect_eq((raw_players[1] as Dictionary).get("hand", []), hc.players[1].hand, "own hand is in the snapshot")
	for i in [0, 2]:
		var hidden: Array = (raw_players[i] as Dictionary).get("hand", [])
		expect_eq(hidden.size(), hc.players[i].hand.size(), "hidden hand has the right card count")
		var all_zero: bool = true
		for card in hidden:
			if int(card) != 0:
				all_zero = false
		check(all_zero, "seat %d hand is hidden from seat 1" % i)

	_check_same_as_host("first snapshot c1", host, c1)
	_check_same_as_host("first snapshot c2", host, c2)

	# Chat: the host line reaches both clients with the right seat in their view;
	# a client line reaches the host and the other client and is shown once.
	var host_chat: Array = []
	var c1_chat: Array = []
	var c2_chat: Array = []
	host.chat_received.connect(func(seat: int, text: String) -> void: host_chat.append([seat, text]))
	c1.chat_received.connect(func(seat: int, text: String) -> void: c1_chat.append([seat, text]))
	c2.chat_received.connect(func(seat: int, text: String) -> void: c2_chat.append([seat, text]))
	check(host.send_chat("  hello table  "), "host sends a chat line")
	_pump([host, c1, c2], 0.3)
	expect_eq(host_chat.size(), 1, "host sees its own chat once")
	expect_eq(c1_chat.size(), 1, "client 1 gets the host chat once")
	if c1_chat.size() == 1:
		expect_eq(int(c1_chat[0][0]), 2, "host chat is seat 2 in client 1's view")
		expect_eq(str(c1_chat[0][1]), "hello table", "host chat arrives cleaned")
	expect_eq(c2_chat.size(), 1, "client 2 gets the host chat once")
	if c2_chat.size() == 1:
		expect_eq(int(c2_chat[0][0]), 1, "host chat is seat 1 in client 2's view")
	host_chat.clear()
	c1_chat.clear()
	c2_chat.clear()
	check(c1.send_chat("my deal"), "client 1 sends a chat line")
	_pump([host, c1, c2], 0.3)
	expect_eq(host_chat.size(), 1, "host gets the client chat once")
	if host_chat.size() == 1:
		expect_eq(int(host_chat[0][0]), 1, "client 1 chat is seat 1 on the host")
		expect_eq(str(host_chat[0][1]), "my deal", "client chat arrives at the host")
	expect_eq(c2_chat.size(), 1, "client 2 gets client 1's chat once")
	if c2_chat.size() == 1:
		expect_eq(int(c2_chat[0][0]), 2, "client 1 chat is seat 2 in client 2's view")
	expect_eq(c1_chat.size(), 1, "client 1 sees its own chat exactly once")
	if c1_chat.size() == 1:
		expect_eq(int(c1_chat[0][0]), 0, "own chat is seat 0 for the sender")
	check(not c1.send_chat("too fast"), "a second chat inside 2 seconds is ignored")
	check(not c1.send_chat("   "), "blank chat is ignored")
	expect_eq(OnlineSession.clean_chat("a\nb"), "a b", "newlines turn into spaces")

	# Client 1 tries to act out of turn: the host ignores it.
	var phase_before: String = hc.phase
	c1.controller.human_fold()
	_pump([host, c1, c2], 0.1)
	expect_eq(hc.phase, phase_before, "out-of-turn action is ignored by the host")

	# Play the match to the end.
	var sessions: Array = [host, c1, c2]
	var drop_tested: bool = false
	var rejoined: OnlineSession = null
	var iterations: int = 0
	var bot_took_seat: bool = false
	var came_back: bool = false
	while iterations < 6000 and hc.phase != GameController.PHASE_GAME_OVER:
		iterations += 1
		_pump(sessions, 0.05)
		if hc.has_pending_bot_action():
			hc.advance_bot_action()
		_act_human(host)
		_act_human(c1)
		_act_human(c2)
		if rejoined != null:
			_act_human(rejoined)
		_pump(sessions, 0.05)
		if hc.phase == GameController.PHASE_GAME_OVER:
			break
		if hc.phase == GameController.PHASE_ROUND_END:
			if not bot_took_seat and hc.round_number >= 2:
				# Client 2 drops silently: a bot must take seat 2.
				c2.relay.drop()
				_pump([host, c1], 8.0)
				bot_took_seat = not hc.players[2].human
				check(bot_took_seat, "silent client seat becomes a bot")
				check(hc.event_log.any(func(line: String) -> bool: return line.contains("left the table")), "host logs the seat takeover")
				# Client 2 comes back with the same peer id and gets the seat back.
				rejoined = OnlineSession.new()
				rejoined.controller = GameController.new()
				rejoined.setup_client(MemoryRelay.new(), host.code, _profile("Nour Fan", "nour"), "p_c2")
				sessions.append(rejoined)
				_pump(sessions, 0.3)
				came_back = hc.players[2].human
				check(came_back, "returning client gets the seat back")
				check(rejoined.started, "returning client receives snapshots again")
				drop_tested = true
			hc.start_next_round()
			_pump(sessions, 0.2)
	check(hc.phase == GameController.PHASE_GAME_OVER, "match reaches game over")
	check(iterations < 6000, "match finishes in a sane number of steps (rounds=%d)" % hc.round_number)
	check(bot_took_seat and came_back, "drop and rejoin were exercised")
	_pump(sessions, 0.3)
	_check_same_as_host("final c1", host, c1)
	if rejoined != null:
		_check_same_as_host("final rejoined c2", host, rejoined)
	expect_eq(c1.controller.match_winner, posmod(hc.match_winner - 1, hc.players.size()), "client 1 sees the same match winner")

	# Next round after game over = rematch; host starts it, clients follow.
	if rejoined != null:
		host.controller.start_next_round()
		_pump(sessions, 0.3)
		expect_eq(rejoined.controller.round_number, hc.round_number, "rematch round syncs to the returning client")
		expect_eq(rejoined.controller.phase, hc.phase, "rematch phase syncs to the returning client")

	# Leaving closes the room cleanly.
	c1.leave()
	host.leave()
	_pump([host, c1], 0.1)
	check(c1.controller.action_hook.is_null(), "leaving clears the controller hook")

	print("Online in-memory: %d checks, %d failures" % [_checks, _failures])
	if "--live" in OS.get_cmdline_user_args():
		await _run_live()
	if _failures > 0:
		print("ONLINE TESTS FAILED: %d" % _failures)
		quit(1)
	else:
		print("ONLINE TESTS PASSED")
		quit(0)


func _run_live() -> void:
	print("== live Supabase Realtime check ==")
	var live_checks_before: int = _checks
	var live_failures_before: int = _failures
	var suffix: String = str(randi() % 100000)
	var host := OnlineSession.new()
	host.controller = GameController.new()
	host.setup_host(SupabaseRelay.new(), _profile("Live Host", "malek"), "", "live_host_" + suffix)
	var client := OnlineSession.new()
	client.controller = GameController.new()
	var lobbies: Array[Dictionary] = []
	client.lobby_updated.connect(func(info: Dictionary) -> void: lobbies.append(info))
	client.setup_client(SupabaseRelay.new(), host.code, _profile("Live Guest", "ziad"), "live_guest_" + suffix)
	var waited: float = 0.0
	while waited < 12.0 and not (host.connected and client.connected):
		host.update(0.05)
		client.update(0.05)
		await create_timer(0.05).timeout
		waited += 0.05
	check(host.connected, "live: host joins the Supabase channel (code %s)" % host.code)
	check(client.connected, "live: client joins the Supabase channel")
	if host.connected and client.connected:
		var wait_lobby: float = 0.0
		var saw_two: bool = false
		while wait_lobby < 8.0 and not saw_two:
			host.update(0.05)
			client.update(0.05)
			await create_timer(0.05).timeout
			wait_lobby += 0.05
			saw_two = host._seats.size() == 2 and not lobbies.is_empty() and (lobbies[lobbies.size() - 1].get("players", []) as Array).size() == 2
		check(not lobbies.is_empty(), "live: client receives the lobby message")
		check(host._seats.size() == 2, "live: host sees the guest in the room")
		if saw_two:
			var live_lobby: Dictionary = lobbies[lobbies.size() - 1]
			expect_eq((live_lobby.get("players", []) as Array).size(), 2, "live: lobby lists both players")
			check(host.host_start(), "live: host starts the match")
			var wait_snap: float = 0.0
			while wait_snap < 6.0 and not client.started:
				host.update(0.05)
				client.update(0.05)
				await create_timer(0.05).timeout
				wait_snap += 0.05
			check(client.started, "live: client receives its first snapshot")
			if client.started:
				expect_eq(client.controller.phase, host.controller.phase, "live: client phase matches host")
				expect_eq(client.controller.players.size(), host.controller.players.size(), "live: seat count matches")
				expect_eq(client.controller.players[0].name, "Live Guest", "live: viewer sits at seat 0 on the client")
				# Live chat through the real relay in both directions.
				var host_chats: Array = []
				var client_chats: Array = []
				host.chat_received.connect(func(seat: int, text: String) -> void: host_chats.append([seat, text]))
				client.chat_received.connect(func(seat: int, text: String) -> void: client_chats.append([seat, text]))
				check(host.send_chat("live hello"), "live: host sends chat")
				var wait_host_chat: float = 0.0
				while wait_host_chat < 5.0 and not client_chats.any(func(e: Array) -> bool: return e[1] == "live hello"):
					host.update(0.05)
					client.update(0.05)
					await create_timer(0.05).timeout
					wait_host_chat += 0.05
				var host_local: int = posmod(0 - client._view_seat, client.controller.players.size())
				check(host_local != 0, "live: host seat is not the guest's own seat")
				check(client_chats.any(func(e: Array) -> bool: return e[0] == host_local and e[1] == "live hello"), "live: guest receives host chat above host seat %d (got %s)" % [host_local, str(client_chats)])
				check(host_chats == [[0, "live hello"]], "live: host sees own chat once at seat 0 (got %s)" % str(host_chats))
				check(client.send_chat("guest reply"), "live: guest sends chat")
				var wait_guest_chat: float = 0.0
				while wait_guest_chat < 5.0 and not host_chats.any(func(e: Array) -> bool: return e[1] == "guest reply"):
					host.update(0.05)
					client.update(0.05)
					await create_timer(0.05).timeout
					wait_guest_chat += 0.05
				check(host_chats.any(func(e: Array) -> bool: return e[0] == 1 and e[1] == "guest reply"), "live: host receives guest chat at seat 1")
				# Let the host rebroadcast reach the guest too, then check no own duplicate.
				for _i in 10:
					host.update(0.05)
					client.update(0.05)
					await create_timer(0.05).timeout
				var own_replies: Array = client_chats.filter(func(e: Array) -> bool: return e[1] == "guest reply")
				check(own_replies == [[0, "guest reply"]], "live: guest sees own chat once at seat 0 (got %s)" % str(own_replies))
	print("Live Supabase: %d checks, %d failures" % [_checks - live_checks_before, _failures - live_failures_before])
