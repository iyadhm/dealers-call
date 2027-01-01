extends SceneTree
## Headless integration test for main.tscn: wires the real scene, HUD, timers,
## 3D cards, deck shuffle/deal, top-down showdown theatre, dealer marker, audio
## and settings together and drives the game through HUD hotkeys and menu controls.
## Run: godot --headless --path <project> --script res://tests/test_scene.gd

const CFG_PATH := "user://dealers_call_settings.cfg"

var _failures: int = 0
var _checks: int = 0
var _current: String = "scene"


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("  FAIL [%s]: %s" % [_current, message])


func expect_eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		print("  FAIL [%s]: %s (expected %s, got %s)" % [_current, message, str(expected), str(actual)])


func _key(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	return ev


func _find_seed(seats: int, wanted_dealer: int) -> int:
	for s in range(1, 3000):
		var c := GameController.new()
		c.start_match(seats, s)
		if c.dealer_index == wanted_dealer:
			return s
	return -1


func _set_hand(c: GameController, index: int, cards: Array) -> void:
	c.players[index].hand.clear()
	for card in cards:
		c.players[index].hand.append(int(card))


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _wait_until(condition: Callable, timeout: float) -> bool:
	var waited: float = 0.0
	while waited < timeout:
		if condition.call():
			return true
		await create_timer(0.1).timeout
		waited += 0.1
	return bool(condition.call())


func _run() -> void:
	# Preserve any real user settings file touched by the settings round-trip test.
	var had_cfg: bool = FileAccess.file_exists(CFG_PATH)
	var original_cfg: String = ""
	if had_cfg:
		original_cfg = FileAccess.get_file_as_string(CFG_PATH)

	var scene: PackedScene = load("res://main.tscn")
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var c: GameController = main.controller
	var hud = main.hud

	# -----------------------------------------------------------------------
	_current = "boot_main_menu"
	# -----------------------------------------------------------------------
	check(hud.is_main_menu_open(), "main menu shows at boot")
	check(not hud.is_menu_open(), "in-game menu hidden while the main menu shows")
	check(c.players.is_empty() and not main.is_dealing(), "no match runs before Play")
	expect_eq(GameController.BOT_ROSTER.size(), 8, "eight characters in the roster")
	expect_eq(hud._char_grid.get_child_count(), 5, "main menu offers the five visible characters")
	check(not hud._char_buttons.has("nour") and not hud._char_buttons.has("ziad") and not hud._char_buttons.has("youssef"), "Nour, Ziad and Youssef are off the menu for now")
	# Winning prize picker in the main menu (default $10,000,000).
	check(hud._prize_option != null and hud.get_profile().get("win_target", 0) == GameController.WIN_TARGET, "winning prize defaults to $10,000,000")
	hud._prize_option.select(0)
	hud._on_prize_selected(0)
	expect_eq(hud.get_profile().get("win_target", 0), 1000000, "prize picker updates the profile")
	hud._prize_option.select(2)
	hud._on_prize_selected(2)
	expect_eq(hud.get_profile().get("win_target", 0), 10000000, "prize picker returns to $10,000,000")
	check(hud._win_overlay != null and not hud._win_overlay.visible, "win screen starts hidden")
	check(hud._char_buttons.has("malek") and hud._char_buttons.has("karim") and hud._char_buttons.has("farida"), "visible characters are selectable")
	check(hud._help_overlay != null and not hud._help_overlay.visible, "How to Play page starts hidden")
	hud._on_help_pressed()
	check(hud._help_overlay.visible, "How to Play opens from the menu")
	hud._on_close_help_pressed()
	check(not hud._help_overlay.visible, "How to Play closes again")
	check(hud._main_menu_overlay.find_child("PlayOnlineButton", true, false) != null, "main menu offers Play Online")
	hud._on_play_online_pressed()
	check(hud.is_online_lobby_open(), "Play Online opens the lobby panel")
	check(hud._online_create_btn.visible and hud._online_join_btn.visible, "lobby offers Create Room and Join Room")
	hud.close_online_lobby()
	check(not hud.is_online_lobby_open(), "lobby panel closes again")
	# Location picker: Campus Terrace is the default map and Observatory swaps live.
	check(hud._map_buttons.has("terrace") and hud._map_buttons.has("observatory"), "main menu offers both locations")
	expect_eq(main.current_map_id, "terrace", "campus terrace is the default map")
	check(main.room.has_method("_build_kiosk"), "terrace map is loaded at boot")
	check(main.audio.get_ambience_mode() == "campus", "terrace map plays the busy campus ambience")
	check(main.room._preview_character != null, "current character preview stands in the scene before picking")
	hud._on_map_pressed("observatory")
	await process_frame
	expect_eq(main.current_map_id, "observatory", "choosing Observatory swaps the map behind the menu")
	check(not main.room.has_method("_build_kiosk"), "observatory map is the night room")
	check(main.audio.get_ambience_mode() == "room", "observatory map plays the room ambience")
	check(main.room._preview_character != null, "character preview stands in the observatory too")
	hud._on_map_pressed("terrace")
	await process_frame
	expect_eq(main.current_map_id, "terrace", "choosing Campus Terrace swaps back")
	check(main.room.has_method("_build_kiosk") and main.room._preview_character != null, "terrace reloads with the character preview")
	# Pick a name and a character, then press Play.
	hud._name_edit.text = "Ace"
	hud._on_name_changed("Ace")
	hud._on_character_pressed("karim")
	check(hud._player_character == "karim", "character pick updates the profile")
	check(hud.get_profile().get("name", "") == "Ace", "profile keeps the typed name")
	check(main.room._preview_character != null and main.room._preview_character.find_children("*", "MeshInstance3D", true, false).size() > 5, "chosen character shows in the scene during selection")
	check(hud.get_profile().get("map", "") == "terrace", "profile carries the chosen location")
	hud._on_play_pressed()
	check(not hud.is_main_menu_open(), "Play closes the main menu")
	check(main.room._preview_character == null, "Play removes the preview character from the table")
	check(c.players.size() == 4, "Play starts a 4-seat match")
	expect_eq(c.win_target, GameController.WIN_TARGET, "match uses the chosen winning prize")
	expect_eq(c.players[0].name, "Ace", "human seat carries the typed name")
	expect_eq(c.players[0].accent, Color("6cc58a"), "human seat uses the chosen character's color")
	var seen_chars: Array[String] = ["karim"]
	for i in range(1, c.players.size()):
		var cid: String = c.players[i].character_id
		check(cid != "" and not seen_chars.has(cid), "bot seat %d uses a different character (%s)" % [i, cid])
		seen_chars.append(cid)
		expect_eq(main.room._bot_character_ids.get(i, ""), cid, "room renders bot seat %d as its character" % i)

	# -----------------------------------------------------------------------
	_current = "boot_and_initial_deal_animation"
	# -----------------------------------------------------------------------
	check(c != null, "controller exists")
	check(hud != null, "hud exists")
	check(main.room != null, "room exists")
	check(main.view != null, "first person view exists")
	check(main.audio != null, "audio exists")
	check(main.deck != null, "table deck prop exists")
	check(main.world_container is SubViewportContainer, "world container is SubViewportContainer")
	check(main.world_viewport is SubViewport, "world viewport is SubViewport")
	expect_eq(main.world_container.stretch, true, "SubViewportContainer stretch enabled")
	expect_eq(main.world_container.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "nearest filter for pixel look")
	expect_eq(main.world_container.stretch_shrink, main.PIXEL_SHRINK, "pixelation is the fixed PIXEL_SHRINK value")
	check(main.PIXEL_SHRINK == 3, "pixelation is chunky 3x by default")
	expect_eq(main.world_viewport.msaa_3d, Viewport.MSAA_DISABLED, "3D anti-aliasing stays off for the pixel look")
	check(not hud.has_method("_on_pixel_selected"), "no clean-3D / pixel toggle exists in the HUD")
	check(not hud.get_settings().has("pixel_shrink"), "pixelation is not an optional setting")
	check(main.world_viewport.get_child_count() >= 1, "world viewport has 3D children")
	check(main.room.get_parent() == main.world_viewport, "room is inside the SubViewport (not the main viewport)")
	# Cards render in their own full-resolution pass above the pixel room.
	check(main.card_container is SubViewportContainer, "card container sits above the pixel room")
	check(main.card_viewport is SubViewport, "native-resolution card viewport exists")
	check(main.card_viewport.transparent_bg, "card viewport has a transparent background")
	check(main.card_camera is Camera3D, "card viewport has its own camera")
	expect_eq(main.view.camera.cull_mask, main.WORLD_LAYER_MASK, "room camera draws only layer 1 (pixel room)")
	expect_eq(main.card_camera.cull_mask, main.CARD_LAYER_MASK, "card camera draws only layer 2 (cards)")
	check(main.cards_root.get_parent() == main.card_viewport, "cards live in the crisp card viewport")
	check(main.card_camera.global_transform.is_equal_approx(main.view.camera.global_transform), "card camera mirrors the seat camera")
	check(absf(main.card_camera.fov - main.view.camera.fov) < 0.01, "card camera mirrors the camera FOV")
	check(main._player_cards.size() == 4 and main._player_cards[0].size() > 0, "human cards exist after the deal")
	if main._player_cards.size() == 4 and main._player_cards[0].size() > 0:
		var first_card: Node3D = main._player_cards[0][0]
		for child in first_card.get_children():
			if child is MeshInstance3D:
				expect_eq((child as MeshInstance3D).layers, main.CARD_LAYER_MASK, "card mesh %s is on layer 2" % str(child.name))
	var deck_top: Node3D = main.deck.get_node_or_null("IdleDeck/DeckTopCard")
	check(deck_top != null, "deck top card exists")
	if deck_top != null:
		for child in deck_top.get_children():
			if child is MeshInstance3D:
				expect_eq((child as MeshInstance3D).layers, 1, "deck top card mesh %s stays in the pixel room" % str(child.name))
	expect_eq(c.players.size(), 4, "default match has 4 seats")
	expect_eq(c.phase, "dealer_choice", "starts at dealer choice")
	check(c.round_number == 1, "round 1")
	expect_eq(main.cards_root.get_child_count(), 4, "one card holder per seat")
	expect_eq(hud._chips_row.get_child_count(), 4, "four seat chips in HUD")
	expect_eq(hud._result_panel.visible, false, "result panel hidden at start")
	expect_eq(hud._menu_overlay.visible, false, "menu hidden at start")
	check(not hud._reticle.visible, "reticle hidden at start (free cursor)")
	check(not main.view.is_looking(), "game starts with a free cursor so buttons work at once")
	check(hud._look_hint.text.contains("look around"), "top bar hint explains ESC look mode")

	# With reduced_motion=false at boot, shuffle + deal animation should be active and skippable.
	check(main.is_dealing(), "deal animation starts after Play")
	check(main.deck.is_shuffling(), "table deck plays riffle shuffle")
	check(hud.is_presentation_busy(), "HUD locks actions during deal animation")
	# Pressing Space skips the deal animation immediately.
	main._input(_key(KEY_SPACE))
	await process_frame
	check(not main.is_dealing(), "Space skips deal animation")
	check(not main.deck.is_shuffling(), "skip stops deck shuffle")
	check(not hud.is_presentation_busy(), "HUD unlocks after deal")
	expect_eq(hud._status_label.text, c.status_text, "HUD status mirrors controller status after deal")
	_check_cards(main, c, "initial deal")
	_check_dealer_marker(main, c, "initial dealer marker")
	if c.dealer_index == GameController.HUMAN_INDEX:
		check(hud._btn_double.visible and hud._btn_out.visible, "human dealer sees Double/Out buttons")
		check(not hud._waiting_label.visible, "no waiting label when human dealer acts")
	else:
		check(not hud._btn_double.visible and not hud._btn_out.visible, "human sees no dealer buttons while bot decides")
		check(hud._waiting_label.visible, "waiting label shown while bot dealer thinks")
		check(hud._waiting_label.text.contains(c.players[c.dealer_index].name), "waiting label names the bot dealer")
		check(hud._status_label.text.contains(c.players[c.dealer_index].name), "status names the bot dealer")

	# -----------------------------------------------------------------------
	_current = "pointer_forwarding_through_main"
	# -----------------------------------------------------------------------
	main.view.reset_view()
	main.view.set_looking(true)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(120.0, 0.0)
	main._input(motion)
	check(absf(main.view.rotation.y - (-120.0 * main.view.look_sensitivity)) < 0.001, "main._input forwards mouse motion to SubViewport camera")
	main.view.reset_view()

	# -----------------------------------------------------------------------
	_current = "speaker_turn_glance"
	# -----------------------------------------------------------------------
	# Stop the bot pacer so no other state change overrides the glance under test.
	main._bot_timer.stop()
	main.view.clear_glance()
	await _wait(0.3)
	check(absf(main.view.get_glance_yaw()) < 0.01, "no glance offset when nobody is acting")
	main.view.glance_at(Vector3(-2.2, 2.0, -3.0))
	await _wait(1.0)
	var glance_yaw: float = main.view.get_glance_yaw()
	check(glance_yaw > 0.1, "glance_at turns the camera toward a bot on the left (yaw=%.2f)" % glance_yaw)
	var forward_dir: Vector3 = -main.view.camera.global_transform.basis.z
	check(forward_dir.x < -0.02, "camera forward actually points left toward the speaker")
	check(absf(glance_yaw) <= deg_to_rad(main.view.GLANCE_MAX_DEG) + 0.001, "glance stays within the clamp")
	check(absf(main.view.rotation.y) < 0.0001, "glance does not change the player's look yaw")
	main.view.reduced_motion = true
	await _wait(0.9)
	check(absf(main.view.get_glance_yaw()) < 0.03, "reduced camera motion turns the glance off")
	main.view.reduced_motion = false
	main.view.clear_glance()
	await _wait(0.9)
	main.view.reset_view()
	main._maybe_schedule_bot()
	await process_frame

	# -----------------------------------------------------------------------
	_current = "human_dealer_double_hotkey_and_showdown_theatre"
	# -----------------------------------------------------------------------
	var human_seed: int = _find_seed(4, GameController.HUMAN_INDEX)
	check(human_seed > 0, "found a seed where human is dealer")
	c.start_match(4, human_seed)
	main.skip_animations()
	await process_frame
	expect_eq(c.dealer_index, 0, "human dealer via seeded match")
	check(hud._btn_double.visible and hud._btn_out.visible, "dealer buttons visible for human")
	expect_eq(main.cards_root.get_child_count(), 4, "new round rebuilt 4 card holders")
	_check_cards(main, c, "after seeded deal")
	_check_dealer_marker(main, c, "dealer marker at human seat")
	check(hud._hand_label.text.contains("YOUR HAND"), "hand summary visible")
	check(hud._hand_label.text.contains("Ace") or hud._hand_label.text.contains("King") or hud._hand_label.text.contains("Queen") or hud._hand_label.text.contains("Joker") or hud._hand_label.text.contains("10"), "hand summary lists cards")

	# Match point callout: one win away from the target shows the banner.
	hud.refresh()
	var mp_before: int = c.players[0].bankroll
	c.players[0].bankroll = 5000000
	hud.refresh()
	check(hud._match_point_label.visible, "match point banner shows at $5,000,000 (one double from $10,000,000)")
	check(hud._match_point_label.text.contains("MATCH POINT") and hud._match_point_label.text.contains("You"), "match point banner names the seat at match point")
	c.players[0].bankroll = 4000000
	hud.refresh()
	check(not hud._match_point_label.visible, "match point banner hides when one win is not enough")
	c.players[0].bankroll = mp_before
	hud.refresh()

	# Hotkey D doubles.
	hud._unhandled_key_input(_key(KEY_D))
	await process_frame
	expect_eq(c.players[0].bankroll, 200000, "D hotkey doubles human bankroll")
	expect_eq(c.phase, "offers", "offers phase after doubling")
	check(not hud._btn_double.visible, "Double button hidden after doubling")
	check(hud._waiting_label.visible, "waiting label shown while bots take their turns")
	check(hud._waiting_label.text.contains("thinking"), "waiting label says a bot is thinking")

	# Let the real bot pacer timer run. Refuse any bot offer with N until round resolves.
	var finished: bool = false
	var waited: float = 0.0
	while waited < 20.0:
		if c.phase == "round_end" or c.phase == "game_over":
			finished = true
			break
		if c.can_human_respond_offer():
			hud._unhandled_key_input(_key(KEY_N))
		await create_timer(0.2).timeout
		waited += 0.2
	check(finished, "bot pacer timer drives the round to completion (took %.1fs)" % waited)
	if str(c.last_showdown.get("outcome", "")) != "no_winner":
		check(main.is_showdown_active(), "real showdown enters top-down showdown theatre")
		check(main.view.is_cinematic(), "camera enters cinematic mode during showdown")
		check(main.showdown_root.visible and main.showdown_root.get_child_count() >= 1, "showdown table displays card mats")
		if main.is_showdown_animating():
			expect_eq(hud._result_panel.visible, false, "result panel stays hidden until showdown flips finish")
			main.skip_animations()
			await process_frame
	expect_eq(hud._result_panel.visible, true, "result review panel visible after showdown reveal")
	check(hud.result_text().length() > 20, "result panel lists revealed hands")
	check(hud._result_title.text.contains("ROUND 1") or hud._result_title.text.contains("MATCH OVER"), "result title set")
	check(hud._btn_next.visible, "Next Round button visible")
	check(hud._btn_next.text.contains("Next Round"), "Next Round label set")
	check(not hud._log_panel.visible, "Table Talk log hides while the showdown view owns the felt")
	check(hud._log_label.text.length() > 0, "table log keeps its entries")
	check(not hud._log_label.text.contains("TABLE TALK"), "log label holds events only")
	check(hud.result_text().contains("WIN") or hud.result_text().contains("LOSE") or hud.result_text().contains("TIE"), "result table shows word badges")
	var showdown_result_rect: Rect2 = hud._result_panel.get_global_rect()
	var showdown_action_rect: Rect2 = hud._action_panel.get_global_rect()
	check(Rect2(0.0, 0.0, 1280.0, 720.0).encloses(showdown_result_rect), "scorecard panel stays inside the window")
	check(not showdown_result_rect.intersects(showdown_action_rect), "scorecard panel does not overlap the action panel")
	expect_eq(hud._result_panel.offset_left, -276.0, "scorecard uses the narrow right-hand column in showdown view")
	for slot_info in main._showdown_slots:
		var slot_node: Node3D = slot_info["slot"]
		for offset_key in ["header_offset", "verdict_offset"]:
			var slot_world: Vector3 = slot_node.to_global(slot_info[offset_key])
			if main.view.camera.is_position_behind(slot_world):
				continue
			var slot_vp: Vector2 = main.view.camera.unproject_position(slot_world)
			var slot_screen: Vector2 = Vector2(slot_vp.x / main.world_viewport.size.x * 1280.0, slot_vp.y / main.world_viewport.size.y * 720.0)
			check(slot_screen.y > 150.0 and slot_screen.y < 610.0, "%s %s sits between the top strip and action panel (y=%d)" % [str(slot_node.name), offset_key, int(slot_screen.y)])
			check(slot_screen.x > 40.0 and slot_screen.x < 980.0, "%s %s sits left of the scorecard column (x=%d)" % [str(slot_node.name), offset_key, int(slot_screen.x)])
	check(c.dealer_index >= 0 and c.dealer_index < 4, "dealer index valid at round end")
	_check_cards(main, c, "after showdown reveal")

	# Enter starts the next round and pans/returns from showdown back to seat.
	var prev_dealer: int = c.dealer_index
	hud._unhandled_key_input(_key(KEY_ENTER))
	await process_frame
	main.skip_animations()
	await process_frame
	expect_eq(c.round_number, 2, "Enter advanced to round 2")
	expect_eq(c.phase, "dealer_choice", "round 2 starts at dealer choice")
	expect_eq(c.dealer_index, prev_dealer, "dealer carried into round 2")
	check(not main.is_showdown_active(), "showdown theatre cleared for round 2")
	check(not main.view.is_cinematic(), "camera returned to seated control for round 2")
	expect_eq(hud._result_panel.visible, false, "result panel hidden in new round")
	check(not hud._log_panel.visible, "log panel stays closed in normal play until asked for")
	hud._toggle_log()
	check(hud._log_panel.visible, "Log button opens the table log")
	hud._toggle_log()
	check(not hud._log_panel.visible, "Log button closes the table log again")
	expect_eq(hud._result_panel.offset_left, -452.0, "scorecard panel returns to wide layout in normal play")
	expect_eq(main.cards_root.get_child_count(), 4, "cards rebuilt for round 2")
	_check_cards(main, c, "new round cards reset face down for bots")
	_check_dealer_marker(main, c, "dealer marker in round 2")

	# -----------------------------------------------------------------------
	_current = "bot_dealer_offer_ui_flow_and_presets"
	# -----------------------------------------------------------------------
	var dealer3_seed: int = _find_seed(4, 3)
	c.start_match(4, dealer3_seed)
	main.skip_animations()
	await process_frame
	expect_eq(c.dealer_index, 3, "bot seat 3 is dealer")
	# Force hands so Pike/Sable doubles with four Aces and the other bots are weak.
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	main._rebuild_cards()
	check(await _wait_until(func() -> bool: return c.phase == "offers", 4.0), "bot dealer doubles via pacer timer")
	expect_eq(c.current_offerer, 0, "human is first offerer")
	expect_eq(c.players[3].bankroll, 200000, "dealer doubled to 200k")
	check(hud._offer_row.visible, "offer controls visible for human offerer")
	check(hud._offer_presets_row.get_child_count() == 4, "four offer percentage presets available")
	check(hud._btn_challenge.visible and hud._btn_fold.visible, "Challenge and Fold visible for human offerer")
	expect_eq(int(hud._offer_spin.max_value), 200000, "offer spin max equals dealer bankroll")
	expect_eq(int(hud._offer_spin.min_value), 1000, "offer spin min is 1,000 in clean steps")
	expect_eq(float(hud._offer_spin.value), 10000.0, "offer spin default 10,000")
	check(hud._offer_hint.text.contains("200,000"), "offer hint shows max")
	# Verify offer preset updates spinbox, then request 10,000.
	hud._on_offer_preset_pressed(0.25)
	expect_eq(int(hud._offer_spin.value), 50000, "25% preset sets spinbox to 50,000")
	# A typed price must count even when the Request button/hotkey is used
	# without pressing Enter in the price box first.
	hud._offer_spin.get_line_edit().text = "42000"
	hud._unhandled_key_input(_key(KEY_A))
	await process_frame
	expect_eq(c.phase, "offer_response", "A requests a deal")
	expect_eq(int(c.pending_offer.get("amount", 0)), 42000, "typed price 42,000 is applied when requesting a deal")
	check(not hud._offer_row.visible, "offer controls hidden while dealer responds")
	check(hud._waiting_label.visible, "waiting label while dealer bot considers the offer")
	check(not hud._btn_accept.visible and not hud._btn_refuse.visible, "no accept/refuse when bot is dealer")
	check(await _wait_until(func() -> bool: return c.phase == "challenge_decision", 4.0), "dealer bot refuses the offer")
	expect_eq(c.current_offerer, 0, "human decides challenge or fold after refusal")
	check(hud._btn_challenge.visible and hud._btn_fold.visible, "Challenge/Fold visible after refusal")
	check(hud._offer_row.visible, "offer row stays visible after refusal so the request can be changed")
	check(hud._offer_hint.text.contains("2 left"), "offer hint shows 2 requests left after the first refusal")
	check(not hud._waiting_label.visible, "no waiting label while human decides")
	hud._unhandled_key_input(_key(KEY_C))
	await process_frame
	expect_eq(c.challengers, [0] as Array[int], "C hotkey challenges")
	check(hud._waiting_label.visible, "waiting label after human challenges")
	check(await _wait_until(func() -> bool: return c.phase == "round_end" or c.phase == "game_over", 12.0), "remaining bots act and round resolves")
	# Let the showdown theatre finish naturally or wait until it completes.
	check(await _wait_until(func() -> bool: return not main.is_showdown_animating(), 4.5), "showdown animation finishes automatically")
	expect_eq(hud._result_panel.visible, true, "result panel shown after showdown animation")
	check(hud._log_label.text.contains("Showdown") or hud._log_label.text.contains("dealer") or hud._log_label.text.length() > 0, "log populated after showdown")
	_check_cards(main, c, "offer flow showdown reveal")
	expect_eq(hud._btn_next.text.contains("Next Round") or hud._btn_next.text.contains("New Match"), true, "next button label set")

	# -----------------------------------------------------------------------
	_current = "win_screen_and_custom_prize"
	# -----------------------------------------------------------------------
	hud.set_win_target(200000)
	expect_eq(c.win_target, 200000, "winning prize can be set to $200,000")
	c.start_match(4, human_seed)
	main.skip_animations()
	await process_frame
	_set_hand(c, 0, [4, 4, 4, 4])
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	check(not hud._win_overlay.visible, "win screen stays hidden during the last round")
	hud._unhandled_key_input(_key(KEY_D))
	await process_frame
	var win_waited: float = 0.0
	while win_waited < 20.0 and c.phase != "round_end" and c.phase != "game_over":
		if c.can_human_respond_offer():
			hud._unhandled_key_input(_key(KEY_N))
		await create_timer(0.2).timeout
		win_waited += 0.2
	expect_eq(c.phase, "game_over", "round win at the custom prize ends the match")
	expect_eq(c.match_winner, 0, "human takes the match")
	if main.is_showdown_animating():
		main.skip_animations()
	await process_frame
	await process_frame
	check(hud._win_overlay.visible, "win screen shows after the showdown reveal")
	check(hud._win_title.text == "YOU WIN!", "win screen shows YOU WIN for the human winner")
	check(hud.win_text().contains("PRIZE") and hud.win_text().contains("200,000"), "win screen shows the custom prize")
	check(hud.win_text().contains("Final bankroll"), "win screen shows the winner's bankroll")
	check(hud.result_text().length() > 0, "result panel still holds the last round")
	hud._on_win_again_pressed()
	await process_frame
	main.skip_animations()
	await process_frame
	expect_eq(c.round_number, 1, "Play Again starts a new match")
	expect_eq(c.phase, "dealer_choice", "new match is at dealer choice")
	expect_eq(c.win_target, 200000, "Play Again keeps the custom prize")
	check(not hud._win_overlay.visible, "win screen hides in the new match")
	hud.set_win_target(GameController.WIN_TARGET)
	expect_eq(c.win_target, GameController.WIN_TARGET, "prize reset to $10,000,000 for later tests")

	# -----------------------------------------------------------------------
	_current = "menu_new_match_seat_counts"
	# -----------------------------------------------------------------------
	hud._set_menu_visible(true)
	check(hud._menu_overlay.visible, "menu opens")
	# Esc closes the menu without toggling look mode behind it.
	main._input(_key(KEY_ESCAPE))
	await process_frame
	expect_eq(hud._menu_overlay.visible, false, "Escape closes open menu")

	hud._set_menu_visible(true)
	# 5 players (index 2 in OptionButton: 3,4,5).
	hud._seat_option.select(2)
	hud._on_start_new_match()
	main.skip_animations()
	await process_frame
	expect_eq(c.players.size(), 5, "5-seat match started from the menu")
	expect_eq(c.round_number, 1, "new match resets to round 1")
	expect_eq(hud._menu_overlay.visible, false, "menu closes after starting a match")
	expect_eq(hud._chips_row.get_child_count(), 5, "5 seat chips")
	expect_eq(main.cards_root.get_child_count(), 5, "5 card holders")
	check(main.room.card_areas[4].visible, "5th card area visible")
	check(main.room.bot_figures[4].visible, "5th bot figure visible")
	_check_cards(main, c, "5-seat deal")
	_check_dealer_marker(main, c, "5-seat dealer marker")

	# 3 players (index 0).
	hud._seat_option.select(0)
	hud._on_start_new_match()
	main.skip_animations()
	await process_frame
	expect_eq(c.players.size(), 3, "3-seat match started from the menu")
	expect_eq(hud._chips_row.get_child_count(), 3, "3 seat chips")
	expect_eq(main.cards_root.get_child_count(), 3, "3 card holders")
	check(not main.room.card_areas[3].visible, "4th card area hidden for 3 players")
	check(not main.room.bot_figures[3].visible, "4th bot hidden for 3 players")
	_check_cards(main, c, "3-seat deal")
	_check_dealer_marker(main, c, "3-seat dealer marker")

	# -----------------------------------------------------------------------
	_current = "look_mode_and_escape"
	# -----------------------------------------------------------------------
	main.view.set_looking(false)
	check(not hud._reticle.visible, "reticle hidden when cursor is free")
	check(hud._look_hint.text.contains("look around"), "hint explains how to resume look mode")
	expect_eq(hud._log_panel.offset_right - hud._log_panel.offset_left <= 380.0, true, "Table Talk panel stays compact")
	var esc := _key(KEY_ESCAPE)
	main.view._input(esc)
	check(main.view.is_looking(), "ESC toggles back into look mode")
	check(hud._reticle.visible, "reticle visible again")
	check(hud._look_hint.text.contains("free cursor"), "hint explains ESC frees cursor")
	main.view._input(esc)
	check(not main.view.is_looking(), "ESC again frees the cursor")
	main.view.set_looking(true)

	# -----------------------------------------------------------------------
	_current = "settings_roundtrip_and_apply"
	# -----------------------------------------------------------------------
	hud._sens_slider.value = 2.0
	await process_frame
	check(absf(main.view.look_sensitivity - 0.005) < 0.00001, "sensitivity slider applies to view (0.005)")
	hud._invert_check.button_pressed = true
	await process_frame
	expect_eq(main.view.invert_y, true, "invert Y applies to view")
	hud._reduce_check.button_pressed = true
	await process_frame
	expect_eq(main.view.reduced_motion, true, "reduced motion applies to view")
	expect_eq(main.room.reduced_motion, true, "reduced motion applies to room")
	# With reduced motion enabled, new deals finish instantaneously without animating.
	c.start_match(4, human_seed)
	await process_frame
	check(not main.is_dealing(), "reduced motion skips deal animation")
	check(not hud.is_presentation_busy(), "reduced motion keeps HUD immediately interactive")

	hud._volume_slider.value = 0.25
	await process_frame
	check(absf(main.audio._volume - 0.25) < 0.001, "volume slider applies to audio")
	hud._mute_check.button_pressed = true
	await process_frame
	expect_eq(main.audio._muted, true, "mute applies to audio")
	var saved: Dictionary = hud.get_settings()
	expect_eq(bool(saved.get("invert_y", false)), true, "get_settings reports invert_y")
	check(not saved.has("pixel_shrink"), "get_settings has no pixel_shrink option")
	expect_eq(main.world_container.stretch_shrink, main.PIXEL_SHRINK, "pixelation stays fixed after settings changes")
	check(FileAccess.file_exists(CFG_PATH), "settings file saved")
	if FileAccess.file_exists(CFG_PATH):
		var config := ConfigFile.new()
		expect_eq(config.load(CFG_PATH), OK, "settings file parses")
		expect_eq(bool(config.get_value("settings", "invert_y", false)), true, "invert_y persisted")
		check(not config.has_section_key("settings", "pixel_shrink"), "pixel_shrink is not persisted")
	hud.apply_settings({
		"sensitivity": 0.0025,
		"invert_y": false,
		"reduced_motion": false,
		"sfx_volume": 0.7,
		"sfx_muted": false,
	})
	await process_frame
	var restored: Dictionary = hud.get_settings()
	check(absf(float(restored.get("sensitivity", 0.0)) - 0.0025) < 0.00001, "apply_settings restores sensitivity control")
	expect_eq(bool(restored.get("invert_y", true)), false, "apply_settings restores invert_y control")
	hud.settings_changed.emit(restored)
	await process_frame
	check(absf(main.view.look_sensitivity - 0.0025) < 0.00001, "apply_settings restores sensitivity")
	expect_eq(main.view.invert_y, false, "apply_settings restores invert_y")
	expect_eq(main.view.reduced_motion, false, "apply_settings restores reduced_motion")
	expect_eq(main.world_container.stretch_shrink, main.PIXEL_SHRINK, "pixelation unchanged by settings")
	check(absf(main.audio._volume - 0.7) < 0.001, "apply_settings restores volume")
	expect_eq(main.audio._muted, false, "apply_settings restores mute")

	# -----------------------------------------------------------------------
	_current = "teardown"
	# -----------------------------------------------------------------------
	main.audio.set_muted(true)
	await _wait(0.15)
	main.queue_free()
	await process_frame
	await process_frame
	if had_cfg:
		var f := FileAccess.open(CFG_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(original_cfg)
			f.close()
	else:
		if FileAccess.file_exists(CFG_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG_PATH))

	print("")
	print("Scene integration tests: %d checks, %d failure(s)" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check_cards(main: Variant, c: GameController, tag: String) -> void:
	var holders: Array = main.cards_root.get_children()
	expect_eq(holders.size(), c.players.size(), "%s: one card holder per player" % tag)
	for i in range(mini(holders.size(), c.players.size())):
		var holder: Node3D = holders[i]
		var card_nodes: Array = holder.get_children()
		var seat: GameController.Seat = c.players[i]
		expect_eq(card_nodes.size(), seat.hand.size(), "%s: seat %d card count matches hand" % [tag, i])
		for j in range(card_nodes.size()):
			var card: Variant = card_nodes[j]
			if j < seat.hand.size():
				expect_eq(int(card.rank), int(seat.hand[j]), "%s: seat %d card %d rank matches hand" % [tag, i, j])
			var should_show: bool = i == GameController.HUMAN_INDEX or c.is_player_revealed(i)
			expect_eq(bool(card.face_up), should_show, "%s: seat %d card %d face state (revealed=%s)" % [tag, i, j, str(c.is_player_revealed(i))])
			if should_show:
				var rot_x: float = float(card.rotation.x)
				check(absf(rot_x) < 0.001 or absf(absf(rot_x) - TAU) < 0.001, "%s: revealed card %d.%d ends upright (rot.x=%f)" % [tag, i, j, rot_x])


func _check_dealer_marker(main: Variant, c: GameController, tag: String) -> void:
	check(c.dealer_index >= 0 and c.dealer_index < c.players.size(), "%s: dealer index valid" % tag)
	var expected: Vector3 = main.get_dealer_marker_target(c.dealer_index)
	var actual: Vector3 = main.dealer_marker.position
	check(actual.distance_to(expected) < 0.02, "%s: dealer medallion at current dealer spot (expected %s, got %s)" % [tag, str(expected), str(actual)])
	var marker: Node3D = main.dealer_marker
	check(marker.get_node_or_null("BrassBase") != null, "%s: dealer marker has a base" % tag)
	check(marker.get_node_or_null("BrassMedallion") != null, "%s: dealer marker has a standing medallion" % tag)
	var letter: Label3D = marker.get_node_or_null("DealerLetter")
	check(letter != null and letter.text == "D", "%s: dealer marker shows a D" % tag)
	if letter != null:
		check(absf(letter.rotation.x) < 0.01 and letter.position.y > 0.1, "%s: dealer letter stands upright facing the player" % tag)
