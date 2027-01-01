extends SceneTree
## Playtester: boots the real game windowed and drives it with real input
## events (mouse clicks on HUD controls, mouse nudges, typed keys) instead of
## calling handlers directly. It proves that every button, the offer price box
## and the menu still work, and walks real rounds with the bot pacer timers.
## Run: godot --path <project> --script res://tests/playtest_ui.gd

var _main: Variant
var _fails: Array[String] = []
var _passes: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  ", label)
	else:
		_fails.append(label)
		print("  FAIL  ", label)


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _wait_until(cond: Callable, timeout: float) -> bool:
	var waited: float = 0.0
	while waited < timeout:
		if cond.call():
			return true
		await create_timer(0.05).timeout
		waited += 0.05
	return bool(cond.call())


func _mouse(pos: Vector2, pressed: bool) -> void:
	var wpos: Vector2 = _to_window(pos)
	var ev := InputEventMouseButton.new()
	ev.position = wpos
	ev.global_position = wpos
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)


func _to_window(pos: Vector2) -> Vector2:
	# Synthetic input events arrive in window pixels, like real OS events, while
	# controls report logical viewport coordinates (the window is scaled to fit).
	return root.get_final_transform() * pos


func _move_to(pos: Vector2) -> void:
	# Warp the real OS pointer too, so stray real motion events never pull the
	# hover away from the control between our synthetic press and release.
	var wpos: Vector2 = _to_window(pos)
	Input.warp_mouse(wpos)
	var mm := InputEventMouseMotion.new()
	mm.position = wpos
	mm.global_position = wpos
	Input.parse_input_event(mm)
	await _frames(2)


func _click_at(pos: Vector2) -> void:
	await _move_to(pos)
	_mouse(pos, true)
	await _frames(2)
	_mouse(pos, false)
	await _frames(3)


func _click(ctrl: Control) -> void:
	if ctrl == null:
		_ok(false, "click target is null")
		return
	# Let containers settle their layout before reading the click position.
	await _frames(3)
	if not ctrl.is_visible_in_tree():
		_ok(false, "click target hidden: %s" % str(ctrl.name))
		return
	var pos: Vector2 = ctrl.get_global_rect().get_center()
	await _move_to(pos)
	var hov: Control = root.gui_get_hovered_control()
	if ctrl is BaseButton and hov != ctrl:
		print("    [click miss] target=", ctrl.get_path(), " rect=", ctrl.get_global_rect(), " hovered=", hov.get_path() if hov != null else "none", " pos=", pos)
	_mouse(pos, true)
	await _frames(2)
	_mouse(pos, false)
	await _frames(3)


func _key_event(code: Key, pressed: bool, ctrl_down: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	if ctrl_down:
		ev.ctrl_pressed = true
	Input.parse_input_event(ev)


func _tap(code: Key) -> void:
	_key_event(code, true)
	await _frames(2)
	_key_event(code, false)
	await _frames(2)


func _type_text(text: String) -> void:
	for ch in text:
		var code: Key = OS.find_keycode_from_string(ch.to_upper())
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.unicode = ch.unicode_at(0)
		ev.pressed = true
		Input.parse_input_event(ev)
		await _frames(1)
		var up := InputEventKey.new()
		up.keycode = code
		up.physical_keycode = code
		up.pressed = false
		Input.parse_input_event(up)
		await _frames(1)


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


func _free_cursor() -> void:
	if _main.view.is_looking():
		await _tap(KEY_ESCAPE)
		await _frames(3)


func _find_button(root_node: Node, text: String) -> Button:
	for node in root_node.find_children("*", "Button", true, false):
		var b: Button = node
		if b.text == text and b.is_visible_in_tree():
			return b
	return null


func _start_match(c: GameController, seats: int, seed_value: int) -> void:
	c.start_match(seats, seed_value)
	_main.skip_animations()
	await _frames(4)


func _run() -> void:
	# Synthetic events must be handled at once, not merged with the next frame.
	Input.use_accumulated_input = false
	var cfg_had: bool = FileAccess.file_exists("user://dealers_call_settings.cfg")
	var cfg_saved: String = ""
	if cfg_had:
		cfg_saved = FileAccess.get_file_as_string("user://dealers_call_settings.cfg")
	# Start from default settings so slider checks are deterministic.
	if cfg_had:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://dealers_call_settings.cfg"))

	var scene: PackedScene = load("res://main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	await _frames(3)
	var c: GameController = _main.controller
	var hud: Variant = _main.hud

	# =======================================================================
	print("== 0. main menu: name, character, Play ==")
	# =======================================================================
	_ok(hud.is_main_menu_open(), "main menu shows at boot")
	_ok(not _main.is_dealing() and c.players.is_empty(), "no match runs before Play")
	_ok(hud._char_grid.get_child_count() == 5, "main menu lists the five visible characters")
	_ok(not hud._char_buttons.has("nour") and not hud._char_buttons.has("ziad") and not hud._char_buttons.has("youssef"), "Nour, Ziad and Youssef are off the menu for now")
	_ok(hud._main_menu_overlay.find_child("PlayOnlineButton", true, false) != null, "main menu offers Play Online")
	_ok(_main.current_map_id == "terrace" and _main.room.has_method("_build_kiosk"), "campus terrace is the default map at boot")
	_ok(_main.room._preview_character != null, "a character preview stands in the scene at boot")
	_ok(hud._map_buttons.has("terrace") and hud._map_buttons.has("observatory"), "location picker offers both maps")
	var mm_panel: Control = hud._main_menu_overlay.find_child("MainMenuPanel", true, false) as Control
	_ok(mm_panel != null and Rect2(Vector2.ZERO, hud.get_viewport().get_visible_rect().size).encloses(mm_panel.get_global_rect()), "main menu panel fits inside the window")
	# Swap locations with real clicks.
	await _click(hud._map_buttons["observatory"])
	await _frames(4)
	_ok(_main.current_map_id == "observatory" and not _main.room.has_method("_build_kiosk"), "clicking Home loads the night room behind the menu")
	_ok(_main.room._preview_character != null, "character preview stays visible in the observatory")
	await _click(hud._map_buttons["terrace"])
	await _frames(4)
	_ok(_main.current_map_id == "terrace" and _main.room.has_method("_build_kiosk"), "clicking A3det GAD loads the courtyard again")
	_ok(str(hud._map_buttons["observatory"].text).contains("Home"), "night room button is named Home")
	_ok(str(hud._map_buttons["terrace"].text).contains("A3det GAD"), "courtyard button is named A3det GAD")
	_ok(hud._main_menu_overlay.find_child("MapBlurb", true, false) == null, "location description is gone from the menu")
	_ok(hud._main_menu_overlay.find_child("CharacterSwatch", true, false) == null, "character description row is gone from the menu")
	# Options opened from the main menu must close with its Close Menu button.
	var mm_options: Button = hud._main_menu_overlay.find_child("MainOptionsButton", true, false) as Button
	_ok(mm_options != null, "main menu has an Options button")
	if mm_options != null:
		await _click(mm_options)
		await _frames(3)
		_ok(hud.is_menu_open(), "main menu Options opens the options menu")
		var mm_close: Button = _find_button(hud._menu_overlay, "Close Menu")
		_ok(mm_close != null, "options menu has a Close Menu button")
		if mm_close != null:
			await _click(mm_close)
		await _frames(3)
		_ok(not hud.is_menu_open(), "Close Menu closes options opened from the main menu")
		_ok(hud.is_main_menu_open(), "main menu stays visible after closing its options")
	var name_le: LineEdit = hud._name_edit
	await _click_at(name_le.get_global_rect().get_center())
	_ok(root.gui_get_focus_owner() == name_le, "clicking the name box focuses it")
	await _tap(KEY_END)
	for i in range(10):
		await _tap(KEY_BACKSPACE)
	await _type_text("Ace")
	_ok(name_le.text.contains("Ace"), "typed name appears in the name box")
	await _click(hud._char_buttons["karim"])
	_ok(hud._player_character == "karim", "clicking a character selects it")
	_ok(str(hud._char_buttons["karim"].text).begins_with(">"), "the selected character is marked")
	await _frames(3)
	_ok(_main.room._preview_character != null and _main.room._preview_character.find_children("*", "MeshInstance3D", true, false).size() > 5, "chosen character model shows in the scene during selection")
	# Winning prize picker via the real popup (default $10,000,000, row 2).
	_ok(hud._prize_option != null and hud._prize_option.get_selected_id() == 10000000, "winning prize defaults to $10,000,000")
	await _click(hud._prize_option)
	await _frames(3)
	var prize_popup: PopupMenu = hud._prize_option.get_popup()
	_ok(prize_popup.visible, "clicking the prize option opens its popup")
	if prize_popup.visible:
		var p_top: float = prize_popup.get_theme_stylebox("panel").content_margin_top
		var p_sep: float = float(prize_popup.get_theme_constant("v_separation"))
		var p_item_h: float = (prize_popup.size.y - p_top * 2.0 - p_sep * 4.0) / 5.0
		var p_row: int = 3
		var p_pos := Vector2(
			prize_popup.position.x + prize_popup.size.x * 0.5,
			prize_popup.position.y + p_top + float(p_row) * (p_item_h + p_sep) + p_item_h * 0.5
		)
		await _click_at(p_pos)
		await _frames(3)
		_ok(hud._prize_option.get_selected_id() == 25000000, "clicking '$25,000,000' selects the winning prize")
		_ok(hud.get_profile().get("win_target", 0) == 25000000, "prize pick goes into the match profile")
		_ok(not prize_popup.visible, "prize popup closes after a choice")
		if prize_popup.visible:
			await _tap(KEY_ESCAPE)
	var play_btn: Button = _find_button(hud._main_menu_overlay, "Play")
	_ok(play_btn != null, "Play button exists")
	await _click(play_btn)
	await _frames(4)
	_ok(not hud.is_main_menu_open(), "Play closes the main menu")
	_ok(c.players.size() == 4 and c.players[0].name == "Ace", "Play starts the match with the typed name")
	_ok(c.win_target == 25000000, "Play starts the match with the chosen winning prize")
	hud._prize_option.select(2)
	hud._on_prize_selected(2)
	_ok(c.win_target == 10000000 and hud.get_profile().get("win_target", 0) == 10000000, "prize picker can be set back to $10,000,000")
	_ok(c.players[0].accent == Color("6cc58a"), "player seat uses the chosen character's color")
	var bot_names: Array[String] = []
	for i in range(1, c.players.size()):
		bot_names.append(c.players[i].name)
	_ok(not bot_names.has("Karim"), "the chosen character is not also a bot")

	# =======================================================================
	print("== 1. boot, cursor, menu ==")
	# =======================================================================
	# A real click on the window skips the opening deal animation.
	await _click_at(Vector2(640.0, 360.0))
	await _frames(3)
	_ok(not _main.is_dealing(), "a left click skips the deal animation")
	_ok(not _main.view.is_looking() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "game starts with a free, visible cursor so buttons work at once")
	_ok(not hud._reticle.visible, "reticle hidden while the cursor is free")
	_ok(hud._look_hint.text.contains("look around"), "top bar tells the player how to start mouse look")

	# Menu button and menu controls (work at once, no ESC needed).
	await _click(hud._menu_button)
	_ok(hud.is_menu_open(), "clicking Menu opens the menu")
	var menu_panel: Control = null
	for ch in hud._menu_overlay.get_children():
		if ch is CenterContainer and ch.get_child_count() > 0:
			menu_panel = ch.get_child(0) as Control
	var view_size: Vector2 = hud.get_viewport().get_visible_rect().size
	_ok(menu_panel != null and Rect2(Vector2.ZERO, view_size).encloses(menu_panel.get_global_rect()), "menu fits inside the window")
	var start_btn: Button = _find_button(hud._menu_overlay, "Start New Match")
	_ok(start_btn != null, "Start New Match button exists")
	# Sensitivity slider: click near the middle.
	var sens_rect: Rect2 = hud._sens_slider.get_global_rect()
	var old_sens: float = _main.view.look_sensitivity
	await _click_at(Vector2(sens_rect.position.x + sens_rect.size.x * 0.75, sens_rect.get_center().y))
	_ok(absf(_main.view.look_sensitivity - old_sens) > 0.0005, "clicking the sensitivity slider changes look sensitivity")
	# Volume slider: click near the left.
	var vol_rect: Rect2 = hud._volume_slider.get_global_rect()
	var old_vol: float = _main.audio._volume
	await _click_at(Vector2(vol_rect.position.x + vol_rect.size.x * 0.20, vol_rect.get_center().y))
	_ok(absf(_main.audio._volume - old_vol) > 0.05, "clicking the volume slider changes the sound volume")
	# Room sound slider: click near the right.
	var room_rect: Rect2 = hud._room_slider.get_global_rect()
	var old_room: float = _main.audio._room_volume
	await _click_at(Vector2(room_rect.position.x + room_rect.size.x * 0.85, room_rect.get_center().y))
	_ok(absf(_main.audio._room_volume - old_room) > 0.05, "clicking the room sound slider changes the ambience level")
	# Checkboxes.
	await _click(hud._invert_check)
	_ok(_main.view.invert_y, "clicking Invert Y turns it on")
	await _click(hud._invert_check)
	_ok(not _main.view.invert_y, "clicking Invert Y again turns it off")
	await _click(hud._reduce_check)
	_ok(_main.view.reduced_motion and _main.room.reduced_motion, "clicking Reduced camera motion turns it on")
	await _click(hud._reduce_check)
	_ok(not _main.view.reduced_motion and not _main.room.reduced_motion, "clicking Reduced camera motion again turns it off")
	await _click(hud._mute_check)
	_ok(_main.audio._muted, "clicking Mute sound turns it on")
	await _click(hud._mute_check)
	_ok(not _main.audio._muted, "clicking Mute sound again turns it off")

	# Seat count option via the real popup.
	await _click(hud._seat_option)
	await _frames(3)
	var popup: PopupMenu = hud._seat_option.get_popup()
	_ok(popup.visible, "clicking the seat option opens its popup")
	if popup.visible:
		# Click the third row ('5 players') of the embedded popup.
		var margin_top: float = popup.get_theme_stylebox("panel").content_margin_top
		var v_sep: float = float(popup.get_theme_constant("v_separation"))
		var item_h: float = (popup.size.y - margin_top * 2.0 - v_sep * 2.0) / 3.0
		var row: int = 2
		var item_pos := Vector2(
			popup.position.x + popup.size.x * 0.5,
			popup.position.y + margin_top + float(row) * (item_h + v_sep) + item_h * 0.5
		)
		await _click_at(item_pos)
		await _frames(3)
		_ok(hud._seat_option.get_selected_id() == 5, "clicking '5 players' in the popup selects five seats")
		_ok(not popup.visible, "popup closes after a choice")
		if popup.visible:
			await _tap(KEY_ESCAPE)
	await _click(start_btn)
	await _frames(4)
	await _click_at(Vector2(640.0, 360.0))
	await _frames(4)
	_ok(not hud.is_menu_open(), "menu closes after starting a match")
	_ok(c.players.size() == 5, "Start New Match starts the chosen 5-seat match")
	_ok(_main.cards_root.get_child_count() == 5, "5 card holders built for the 5-seat match")
	_ok(hud._chips_row.get_child_count() == 5, "5 seat chips built for the 5-seat match")
	await _click(hud._menu_button)
	await _frames(3)
	var close_btn: Button = _find_button(hud._menu_overlay, "Close Menu")
	_ok(close_btn != null, "Close Menu button exists")
	if close_btn != null:
		await _click(close_btn)
	_ok(not hud.is_menu_open(), "Close Menu button closes the menu")

	# ESC closes an open menu and keeps the cursor free; a second ESC toggles look mode.
	await _click(hud._menu_button)
	_ok(hud.is_menu_open(), "Menu opens again")
	await _tap(KEY_ESCAPE)
	_ok(not hud.is_menu_open(), "ESC closes the open menu")
	_ok(not _main.view.is_looking() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "closing the menu with ESC keeps the cursor free")
	await _tap(KEY_ESCAPE)
	_ok(_main.view.is_looking() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "ESC captures the mouse for look mode")
	_ok(hud._reticle.visible, "reticle shows in look mode")
	# A real mouse nudge while looking turns the camera.
	var yaw_before: float = _main.view.rotation.y
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(80.0, 0.0)
	motion.position = Vector2(640.0, 360.0)
	Input.parse_input_event(motion)
	await _frames(2)
	_ok(absf(_main.view.rotation.y - yaw_before) > 0.01, "mouse motion turns the view while looking")
	await _tap(KEY_ESCAPE)
	_ok(not _main.view.is_looking() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "ESC frees the cursor again")
	_main.view.reset_view()
	await _free_cursor()

	# =======================================================================
	print("== 2. human dealer: Double click, offer price box, request, challenge, next round ==")
	# =======================================================================
	# Human dealer (seat 0), 4 seats.
	await _start_match(c, 4, _find_seed(4, 0))
	await _free_cursor()
	_ok(hud._btn_double.visible and hud._btn_out.visible, "Double and Out buttons show for the human dealer")
	await _click(hud._btn_double)
	_ok(c.players[0].bankroll == 200000, "clicking Double doubles the human bankroll")
	_ok(c.phase == "offers", "Double click moves the round to the offers phase")

	# Bot dealer (seat 3, Sable) with four aces doubles, human is first offerer.
	await _start_match(c, 4, _find_seed(4, 3))
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	_main._rebuild_cards()
	_ok(await _wait_until(func() -> bool: return c.phase == "offers" and c.current_offerer == 0, 6.0), "bot dealer decides on the pacer timer (offers phase, human first)")
	await _free_cursor()
	_ok(hud._offer_row.visible, "offer row is visible for the human offerer")
	_ok(hud._offer_spin.max_value == 200000.0, "offer price box max equals the dealer bankroll")

	# Preset buttons via real clicks.
	await _click(hud._offer_presets_row.get_child(0))
	_ok(int(hud._offer_spin.value) == 20000, "clicking the 10% preset sets the price to 20,000")
	await _click(hud._offer_presets_row.get_child(1))
	_ok(int(hud._offer_spin.value) == 50000, "clicking the 25% preset sets the price to 50,000")
	await _click(hud._offer_presets_row.get_child(2))
	_ok(int(hud._offer_spin.value) == 100000, "clicking the 50% preset sets the price to 100,000")
	await _click(hud._offer_presets_row.get_child(3))
	_ok(int(hud._offer_spin.value) == 200000, "clicking the Max preset sets the price to 200,000")

	# Type a price and click Request Deal WITHOUT pressing Enter first.
	var le: LineEdit = hud._offer_spin.get_line_edit()
	await _click_at(le.get_global_rect().get_center())
	_ok(root.gui_get_focus_owner() == le, "clicking the price box focuses it")
	await _tap(KEY_END)
	for i in range(10):
		await _tap(KEY_BACKSPACE)
	await _type_text("33000")
	_ok(le.text.contains("33000"), "typed digits appear in the price box")
	await _click(hud._btn_request)
	_ok(c.phase == "offer_response" or c.phase == "challenge_decision", "clicking Request Deal sends the offer")
	_ok(str(c.status_text).contains("33,000") or c.event_log.any(func(line: String) -> bool: return line.contains("$33,000")), "the typed price 33,000 is the amount that reached the controller")

	# Dealer bot refuses on its timer; human then challenges by click.
	_ok(await _wait_until(func() -> bool: return c.phase == "challenge_decision" and c.current_offerer == 0, 6.0), "bot dealer refuses the offer (challenge decision)")
	await _free_cursor()
	_ok(hud._btn_challenge.visible and hud._btn_fold.visible, "Challenge and Fold buttons show")
	await _click(hud._btn_challenge)
	_ok(c.challengers.has(0), "clicking Challenge locks in the human challenge")
	_ok(await _wait_until(func() -> bool: return _main.is_showdown_active(), 8.0), "round reaches the showdown theatre")
	await _frames(4)
	await _click_at(Vector2(640.0, 360.0))
	await _frames(4)
	_ok(not _main.is_showdown_animating(), "a click skips the showdown animation")
	_ok(hud._result_panel.visible, "scorecard panel is visible after the showdown")
	_ok(not hud._log_panel.visible, "Table Talk log hides during the showdown view")
	var screen := Rect2(0.0, 0.0, 1280.0, 720.0)
	var res_rect: Rect2 = hud._result_panel.get_global_rect()
	var act_rect: Rect2 = hud._action_panel.get_global_rect()
	_ok(screen.encloses(res_rect), "scorecard panel stays inside the screen")
	_ok(not res_rect.intersects(act_rect), "scorecard panel does not overlap the action panel")
	_ok(res_rect.position.x > 900.0, "scorecard panel sits in the right-hand column during showdown")
	_ok(hud.result_text().contains("WIN") or hud.result_text().contains("LOSE") or hud.result_text().contains("TIE"), "scorecard lists the showdown verdicts")
	# Every showdown label panel stays clear of the action panel.
	var overlap_found: bool = false
	for entry in hud._showdown_marker_pool:
		for panel_key in ["header_panel", "verdict_panel"]:
			var marker_panel: PanelContainer = entry[panel_key]
			if marker_panel.visible and marker_panel.get_global_rect().intersects(act_rect):
				overlap_found = true
	_ok(not overlap_found, "showdown header/verdict labels never overlap the action panel")
	_ok(hud._btn_next.visible, "Next Round button is visible")
	await _click(hud._btn_next)
	_ok(c.round_number == 2, "clicking Next Round advances to round 2")
	await _frames(3)
	await _click_at(Vector2(640.0, 360.0))
	await _frames(4)
	_ok(not _main.is_showdown_active() and not _main.is_dealing(), "round 2 returns to the seat with cards dealt")
	_ok(not hud._log_panel.visible, "log panel is closed in normal play by default")
	await _click(hud._log_button)
	_ok(hud._log_panel.visible, "clicking Log opens the table log")
	await _click(hud._log_button)
	_ok(not hud._log_panel.visible, "clicking Log again closes the table log")

	# =======================================================================
	print("== 3. human dealer responding to a bot offer: Accept and Refuse ==")
	# =======================================================================
	await _start_match(c, 4, _find_seed(4, 0))
	await _free_cursor()
	await _click(hud._btn_double)
	await _frames(2)
	c._request_offer(1, 10000)
	await _frames(3)
	_ok(c.phase == "offer_response" and c.dealer_index == 0, "bot offer reaches the human dealer")
	_ok(hud._btn_accept.visible and hud._btn_refuse.visible, "Accept Deal and Refuse buttons show to the human dealer")
	_ok(hud._btn_accept.text.contains("10,000"), "Accept Deal shows the offered amount")
	var before: int = c.players[0].bankroll
	await _click(hud._btn_accept)
	_ok(c.players[0].bankroll == before - 10000, "clicking Accept Deal pays the offered amount")
	_ok(c.players[1].folded, "the offering bot folds after the deal is accepted")
	await _frames(3)

	# Refuse path.
	await _start_match(c, 4, _find_seed(4, 0))
	await _free_cursor()
	await _click(hud._btn_double)
	await _frames(2)
	c._request_offer(2, 20000)
	await _frames(3)
	_ok(c.phase == "offer_response" and c.dealer_index == 0, "second bot offer reaches the human dealer")
	await _click(hud._btn_refuse)
	_ok(c.phase == "challenge_decision", "clicking Refuse moves the bot offerer to challenge or fold")
	_ok(c.pending_offer.is_empty(), "the refused offer is cleared")
	# Let the remaining bots finish the round (a click skips any showdown).
	_ok(await _run_round_to_end(c, 25.0), "round resolves after the refused offer")
	if _main.is_showdown_active():
		await _frames(3)
		await _click_at(Vector2(640.0, 360.0))
		await _frames(3)

	# =======================================================================
	print("== 4. human dealer goes Out, bots take over; human folds in challenge decision ==")
	# =======================================================================
	await _start_match(c, 4, _find_seed(4, 0))
	await _free_cursor()
	await _click(hud._btn_out)
	_ok(c.phase == "takeover", "clicking Out opens the takeover decision")
	_ok(c.players[0].folded, "going Out folds the human dealer for the round")
	# Bots decide on the pacer timer; a new dealer takes over or the round ends without a winner.
	_ok(await _wait_until(func() -> bool: return c.phase == "dealer_choice" or c.phase == "round_end" or c.phase == "game_over", 10.0), "bots resolve the takeover on the pacer timer")
	print("  after takeover: phase=", c.phase, " dealer=", c.dealer_index, " winner=", c.match_winner)

	# Bot dealer with an unplayable hand goes Out, giving the human Take Dealer / Fold.
	await _start_match(c, 4, _find_seed(4, 3))
	_set_hand(c, 3, [4, 4, 4, 4, 4])
	_ok(await _wait_until(func() -> bool: return c.phase == "takeover", 6.0), "bot dealer going Out opens the takeover phase")
	await _free_cursor()
	_ok(hud._btn_take.visible and hud._btn_takeover_fold.visible, "Take Dealer and Fold buttons show during takeover")
	await _click(hud._btn_takeover_fold)
	_ok(c.human_takeover_choice == "fold", "clicking Fold declines the dealer role")
	# Let the rest of the round play out; skip any showdown by clicking.
	_ok(await _run_round_to_end(c, 30.0), "round finishes after declining the takeover")

	# =======================================================================
	print("== 5. Fold (F) button in a challenge decision ==")
	# =======================================================================
	await _start_match(c, 4, _find_seed(4, 3))
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	_main._rebuild_cards()
	_ok(await _wait_until(func() -> bool: return c.phase == "offers" and c.current_offerer == 0, 6.0), "offer phase reached for the fold test")
	await _free_cursor()
	await _click(hud._btn_fold)
	_ok(c.players[0].folded, "clicking Fold folds the human offerer")
	# Other bots act on timers; skip the showdown if one happens.
	_ok(await _run_round_to_end(c, 30.0), "round finishes after the human folds")
	await _frames(3)
	if _main.is_showdown_active():
		await _click_at(Vector2(640.0, 360.0))
		await _frames(3)

	# =======================================================================
	print("== 6. showdown layouts for 1, 3 and 4 challengers ==")
	# =======================================================================
	await _check_showdown(c, 1)
	await _check_showdown(c, 3)
	await _check_showdown(c, 4)

	# =======================================================================
	print("== 7. win screen and custom winning prize ==")
	# =======================================================================
	hud.set_win_target(200000)
	await _start_match(c, 4, _find_seed(4, 0))
	await _free_cursor()
	_ok(c.win_target == 200000, "match starts with the custom $200,000 prize")
	_set_hand(c, 0, [4, 4, 4, 4])
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	_main._rebuild_cards()
	await _click(hud._btn_double)
	var win_waited: float = 0.0
	while win_waited < 25.0 and c.phase != "round_end" and c.phase != "game_over":
		if _main.is_showdown_active():
			await _click_at(Vector2(640.0, 360.0))
		elif hud._btn_refuse.is_visible_in_tree():
			await _click(hud._btn_refuse)
		await create_timer(0.1).timeout
		win_waited += 0.1
	_ok(c.phase == "game_over" and c.match_winner == 0, "round win at the custom prize ends the match")
	if _main.is_showdown_active() and _main.is_showdown_animating():
		await _click_at(Vector2(640.0, 360.0))
	await _frames(5)
	_ok(hud._win_overlay.visible, "win screen shows when the match ends")
	_ok(hud._win_title.text == "YOU WIN!", "win screen shows YOU WIN for the human winner")
	_ok(hud.win_text().contains("PRIZE") and hud.win_text().contains("200,000"), "win screen shows the custom prize")
	var win_panel: Control = hud._win_overlay.find_child("WinPanel", true, false) as Control
	_ok(win_panel != null and Rect2(Vector2.ZERO, view_size).encloses(win_panel.get_global_rect()), "win screen panel fits inside the window")
	var again_btn: Button = _find_button(hud._win_overlay, "Play Again (Enter)")
	_ok(again_btn != null, "Play Again button exists on the win screen")
	if again_btn != null:
		await _click(again_btn)
	await _frames(5)
	_ok(c.round_number == 1 and c.phase == "dealer_choice", "Play Again starts a new match")
	_ok(c.win_target == 200000, "Play Again keeps the custom prize")
	_ok(not hud._win_overlay.visible, "win screen hides after Play Again")
	hud.set_win_target(GameController.WIN_TARGET)

	print("")
	print("PLAYTEST: %d passed, %d failed" % [_passes, _fails.size()])
	for f in _fails:
		print("  - ", f)
	# Restore settings file.
	if cfg_had:
		var f := FileAccess.open("user://dealers_call_settings.cfg", FileAccess.WRITE)
		if f != null:
			f.store_string(cfg_saved)
			f.close()
	_main.queue_free()
	await _frames(2)
	quit(1 if _fails.size() > 0 else 0)


## Acts like a player until the round is over: clicks visible action buttons
## when the game waits for the human, and clicks once to skip any showdown.
func _run_round_to_end(c: GameController, timeout: float) -> bool:
	var hud: Variant = _main.hud
	var waited: float = 0.0
	while waited < timeout:
		if c.phase == "round_end" or c.phase == "game_over":
			return true
		if _main.is_showdown_active():
			if _main.is_showdown_animating() or not hud._btn_next.is_visible_in_tree():
				await _click_at(Vector2(640.0, 360.0))
		elif not hud.is_presentation_busy() and not _main.view.is_looking():
			if hud._btn_request.is_visible_in_tree():
				await _click(hud._btn_request)
			elif hud._btn_accept.is_visible_in_tree():
				await _click(hud._btn_refuse)
			elif hud._btn_challenge.is_visible_in_tree():
				await _click(hud._btn_challenge)
			elif hud._btn_take.is_visible_in_tree():
				await _click(hud._btn_take)
			elif hud._btn_double.is_visible_in_tree():
				await _click(hud._btn_double)
			elif hud._btn_out.is_visible_in_tree():
				await _click(hud._btn_out)
		elif not hud.is_presentation_busy() and _main.view.is_looking():
			await _free_cursor()
		await create_timer(0.1).timeout
		waited += 0.1
	return c.phase == "round_end" or c.phase == "game_over"


## Builds a showdown with a fixed number of challengers and checks that every
## header, verdict and mat label stays inside the free stage area.
func _check_showdown(c: GameController, challenger_count: int) -> void:
	var seats: int = 5 if challenger_count == 4 else 4
	var dealer_seat: int = seats - 1
	await _start_match(c, seats, _find_seed(seats, dealer_seat))
	_set_hand(c, dealer_seat, [4, 4, 4, 4])
	var hands := {
		0: [0, 1, 2, 3],
		1: [3, 3, 2, 2],
		2: [1, 1, 0, 4],
		3: [2, 2, 3, 4],
		4: [0, 0, 1, 1],
	}
	for i in range(seats):
		if i == dealer_seat:
			continue
		_set_hand(c, i, hands.get(i, [0, 2, 3, 4]))
	_main._rebuild_cards()
	_main._on_bot_timer_timeout()
	_ok(c.phase == "offers" and c.current_offerer == 0, "showdown setup %d challengers: offers phase reached" % challenger_count)
	# Each bot offerer challenges (seats 1..count-1) or folds; the human is last.
	for i in range(1, seats):
		if i == dealer_seat:
			continue
		if i < challenger_count:
			c._challenge(i)
		else:
			c._fold(i)
	c._challenge(0)
	_ok(await _wait_until(func() -> bool: return _main.is_showdown_active(), 6.0), "showdown with %d challenger(s) opens the theatre" % challenger_count)
	await _frames(4)
	_main.skip_animations()
	await _frames(6)
	_ok(_main._showdown_slots.size() == challenger_count + 1, "showdown with %d challenger(s) builds %d mats" % [challenger_count, challenger_count + 1])
	var act_rect: Rect2 = _main.hud._action_panel.get_global_rect()
	var top_rect: Rect2 = _main.hud._top_panel.get_global_rect()
	var res_rect: Rect2 = _main.hud._result_panel.get_global_rect()
	var hit: String = ""
	var cam: Camera3D = _main.view.camera
	var vp_size := Vector2(_main.world_viewport.size)
	for slot_info in _main._showdown_slots:
		var slot: Node3D = slot_info["slot"]
		for key in ["header_offset", "verdict_offset"]:
			var world_p: Vector3 = slot.to_global(slot_info[key])
			var vp_p: Vector2 = cam.unproject_position(world_p)
			var ref: Vector2 = Vector2(1280.0, 720.0)
			var scr: Vector2 = Vector2(vp_p.x / vp_size.x * ref.x, vp_p.y / vp_size.y * ref.y)
			# Label panels are about 60 px tall (header, 2 lines) or 30 px (verdict).
			var half_h: float = 30.0 if key == "header_offset" else 18.0
			var half_w: float = 95.0
			var label_rect := Rect2(scr.x - half_w, scr.y - half_h, half_w * 2.0, half_h * 2.0)
			if label_rect.intersects(act_rect):
				hit += " %s/%s overlaps action panel" % [slot.name, key]
			if label_rect.intersects(top_rect):
				hit += " %s/%s overlaps top strip" % [slot.name, key]
			if label_rect.intersects(res_rect):
				hit += " %s/%s overlaps scorecard" % [slot.name, key]
			if not Rect2(0, 0, 1280, 720).encloses(label_rect):
				hit += " %s/%s leaves screen" % [slot.name, key]
			if key == "header_offset":
				print("    %s header at screen %s" % [slot.name, str(scr.round())])
	_ok(hit == "", "showdown with %d challenger(s): all labels clear the HUD panels%s" % [challenger_count, hit])
	_ok(not _main.hud._log_panel.visible, "showdown with %d challenger(s): log hidden" % challenger_count)
	# Advance by controller call to keep the layout checks short.
	c.start_next_round()
	await _frames(3)
	_main.skip_animations()
	await _frames(4)
