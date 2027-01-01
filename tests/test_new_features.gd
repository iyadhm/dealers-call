extends SceneTree
## Headless checks for the phone / quality / look-limit / dealer-timeout / chat
## features. Run: godot --headless --path <project> --script res://tests/test_new_features.gd

const CFG_PATH := "user://dealers_call_settings.cfg"

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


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


func _find_seed(seats: int, wanted_dealer: int) -> int:
	for s in range(1, 3000):
		var c := GameController.new()
		c.start_match(seats, s)
		if c.dealer_index == wanted_dealer:
			return s
	return -1


func _count_meshes(room_root: Node) -> int:
	var total: int = 0
	var stack: Array = [room_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			total += 1
		for ch in n.get_children():
			stack.append(ch)
	return total


## Finds a match where the human dealer doubled and then a bot asked the dealer
## for an offer, so the dealer's offer reply is waiting.
func _find_offer_reply_match() -> GameController:
	for s in range(1, 400):
		var probe := GameController.new()
		probe.start_match(4, s)
		if probe.dealer_index != 0:
			continue
		if not probe.human_double():
			continue
		var guard: int = 0
		while guard < 300 and probe.phase != GameController.PHASE_ROUND_END and probe.phase != GameController.PHASE_GAME_OVER:
			if probe.can_human_respond_offer():
				return probe
			if probe.has_pending_bot_action():
				probe.advance_bot_action()
			else:
				break
			guard += 1
	return null


func _run() -> void:
	var had_cfg: bool = FileAccess.file_exists(CFG_PATH)
	var original_cfg: String = FileAccess.get_file_as_string(CFG_PATH) if had_cfg else ""

	var scene: PackedScene = load("res://main.tscn")
	var main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var hud = main.hud
	var view = main.view
	# Leave the main menu so the in-game HUD (Chat button, look drag) is active.
	hud._set_main_menu_visible(false)

	# --- Look limits: side only, not behind.
	check(view.yaw_limit_deg <= 60.0, "look yaw limit is small (side only)")
	check(view.max_pitch_deg <= 30.0 and view.min_pitch_deg >= -40.0, "look pitch limit is small")
	view.set_looking(true)
	view.apply_look_delta(-99999.0, 0.0)
	check(absf(view.rotation.y) <= deg_to_rad(view.yaw_limit_deg) + 0.001, "yaw clamps to the limit")
	view.apply_look_delta(0.0, -99999.0)
	check(view.camera.rotation.x <= deg_to_rad(view.max_pitch_deg) + 0.001, "pitch clamps to the top limit")
	view.reset_view()
	view.set_looking(false)

	# --- Touch drag look.
	view.touch_look_enabled = true
	view.reset_view()
	main._look_touch_id = 0
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2(80.0, -20.0)
	check(main._handle_touch_look(drag), "touch drag is used for looking")
	check(view.rotation.y < -0.01, "touch drag turns the camera")
	drag.relative = Vector2(99999.0, 0.0)
	main._handle_touch_look(drag)
	check(absf(view.rotation.y) <= deg_to_rad(view.yaw_limit_deg) + 0.001, "touch drag stays inside the yaw limit")
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.pressed = true
	touch.position = hud._chat_button.get_global_rect().get_center()
	main._handle_touch_look(touch)
	expect_eq(main._look_touch_id, -1, "a touch on a HUD button does not start a look drag")
	view.reset_view()
	view.touch_look_enabled = false

	# --- Touch mode helpers.
	hud.set_touch_mode(true)
	check(hud._look_hint.text.contains("DRAG"), "touch mode shows the drag-to-look hint")
	check(hud._chat_button.custom_minimum_size.y >= 30.0, "touch mode makes top-bar buttons bigger")
	hud.set_touch_mode(false)
	check(hud._look_hint.text.contains("ESC"), "desktop mode keeps the Esc hint")

	# --- Merged meshes and quality levels.
	var terrace_meshes: int = _count_meshes(main.room)
	check(main.room.get_node_or_null("MergedStatic") != null, "static terrace boxes are merged into shared meshes")
	check(terrace_meshes < 800, "terrace draws far fewer parts after the merge (%d)" % terrace_meshes)
	check(main.room._low_hide_nodes.size() > 0, "background crowd has its own low-quality meshes")
	main._apply_quality("low", false)
	expect_eq(main.quality_level, "low", "low quality resolves")
	check(main.room.low_quality, "room gets low quality")
	expect_eq(main.world_viewport.positional_shadow_atlas_size, 0, "low quality turns off the shadow map")
	expect_eq(Engine.max_fps, 30, "low quality caps at 30 frames per second")
	var hidden_all: bool = true
	for n in main.room._low_hide_nodes:
		if n.visible:
			hidden_all = false
	check(hidden_all, "low quality hides the background crowd")
	main._load_map("observatory")
	await process_frame
	check(main.room.low_quality and main.room._table_spot != null and not main.room._table_spot.shadow_enabled, "low quality turns off the observatory lamp shadow")
	var obs_meshes: int = _count_meshes(main.room)
	check(obs_meshes < 400, "observatory draws far fewer parts after the merge (%d)" % obs_meshes)
	main._apply_quality("high", false)
	expect_eq(main.quality_level, "high", "high quality resolves")
	expect_eq(main.world_viewport.positional_shadow_atlas_size, 1024, "high quality turns the shadow map back on")
	expect_eq(Engine.max_fps, 0, "high quality has no frame cap")
	check(not main.room.low_quality and main.room._table_spot.shadow_enabled, "high quality turns the lamp shadow back on")
	main._load_map("terrace")
	await process_frame

	# --- Quality option in the Options menu.
	check(hud._quality_option != null and hud._quality_option.item_count == 3, "Options has a quality picker (Auto, Low, High)")
	hud._on_quality_selected(1)
	expect_eq(str(hud.get_settings().get("quality", "")), "low", "quality pick goes into the settings")
	hud._on_quality_selected(2)
	expect_eq(main.quality_level, "high", "picking High applies high quality")
	hud._on_quality_selected(0)
	expect_eq(str(hud.get_settings().get("quality", "")), "auto", "picking Auto saves auto")

	# --- Chat button, box and bubbles.
	check(hud._chat_button != null and hud._chat_button.name == "ChatButton", "top bar has a Chat button")
	check(not hud.is_chat_open(), "chat box starts closed")
	hud._toggle_chat()
	check(hud.is_chat_open(), "Chat button opens the chat box")
	hud._chat_edit.text = "  hello\nthere  "
	hud._on_chat_send_pressed()
	check(not hud.is_chat_open(), "sending closes the chat box")
	expect_eq(hud.get_chat_bubble_text(0), "hello there", "your own message shows in your bubble")
	check(hud._own_bubble_panel != null, "own bubble panel exists")
	hud.show_chat_bubble(1, "nice hand")
	expect_eq(str(hud.get_active_bot_bubbles().get(1, "")), "nice hand", "other seat bubble is active")
	expect_eq(OnlineSession.clean_chat("   "), "", "blank chat is ignored")
	expect_eq(OnlineSession.clean_chat("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"), "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMN", "chat is cut to 40 characters")

	# --- Top bar fits on small screens: the Menu button must stay inside the bar.
	hud.set_touch_mode(true)
	hud.set_hud_scale(1.25)
	await process_frame
	await process_frame
	var scale_now: float = hud.get_hud_scale()
	var bar_right: float = (hud._ui_root.size.x - 12.0) * scale_now
	check(hud._menu_button.get_global_rect().end.x <= bar_right + 1.0, "touch 125%%: Menu button stays inside the top bar (%.1f <= %.1f)" % [hud._menu_button.get_global_rect().end.x, bar_right])
	check(hud._steps_row.get_child_count() == 0 and not hud._steps_row.visible, "wide top bar keeps the tracker in the title row")
	# Simulate a phone held sideways: 800 CSS px at 125% gives 640 layout units.
	hud._ui_root.size = Vector2(640.0, 288.0)
	hud._relayout_top_row()
	await process_frame
	await process_frame
	bar_right = (hud._ui_root.size.x - 12.0) * scale_now
	check(not hud._look_hint.visible, "narrow top bar hides the look hint")
	check(hud._steps_row.visible and hud._steps_row.get_child_count() == hud._step_nodes.size(), "narrow top bar moves the step tracker to its own line")
	check(hud._dealer_label.visible, "narrow top bar keeps the dealer label when it fits")
	check(hud._menu_button.get_global_rect().end.x <= bar_right + 1.0, "800 px phone: Menu button stays inside the top bar (%.1f <= %.1f)" % [hud._menu_button.get_global_rect().end.x, bar_right])
	check(hud._chips_row.get_combined_minimum_size().x <= hud._ui_root.size.x - 52.0, "800 px phone: four seat plates fit the top bar (%.1f)" % hud._chips_row.get_combined_minimum_size().x)
	# An even narrower screen drops the dealer label too.
	hud._ui_root.size = Vector2(520.0, 234.0)
	hud._relayout_top_row()
	await process_frame
	await process_frame
	bar_right = (hud._ui_root.size.x - 12.0) * scale_now
	check(not hud._dealer_label.visible, "very narrow top bar hides the dealer label")
	check(hud._menu_button.get_global_rect().end.x <= bar_right + 1.0, "very narrow phone: Menu button stays inside the top bar")
	hud.set_hud_scale(1.0)
	hud.set_touch_mode(false)
	await process_frame
	await process_frame
	check(hud._steps_row.get_child_count() == 0 and not hud._steps_row.visible, "wide top bar gets the step tracker back in the title row")

	# --- Dealer idle timer (controller level): dealer choice goes out.
	var human_dealer_seed: int = _find_seed(4, 0)
	check(human_dealer_seed > 0, "found a seed where the human is dealer")
	var dc := GameController.new()
	dc.start_match(4, human_dealer_seed)
	check(dc.human_dealer_pending(), "human dealer owes an answer at the dealer choice")
	check(dc.auto_resolve_idle_dealer(), "idle dealer is resolved automatically")
	check(dc.phase == GameController.PHASE_TAKEOVER, "silent dealer goes out and the takeover step starts")
	check(not dc.human_dealer_pending(), "nothing is pending for the dealer after the idle action")
	check(not dc.auto_resolve_idle_dealer(), "idle resolve is a no-op when nothing is pending")

	# --- Dealer idle timer (controller level): offer reply is refused.
	var offer_match: GameController = _find_offer_reply_match()
	if offer_match != null:
		check(offer_match.human_dealer_pending(), "human dealer owes an answer to a deal request")
		check(offer_match.auto_resolve_idle_dealer(), "idle dealer offer reply is resolved automatically")
		check(not offer_match.can_human_respond_offer(), "the offer is no longer waiting after the idle reply")
	else:
		check(false, "found a match with a bot request to the human dealer")

	# --- Dealer idle timer in the scene: 6 minutes by default, fires at the limit.
	check(is_equal_approx(main.dealer_idle_timeout, 360.0), "dealer timeout default is 6 minutes (360 s)")
	main.controller.clear_state()
	main.controller.start_match(4, human_dealer_seed)
	main.skip_animations()
	await process_frame
	main._dealer_idle = 0.0
	main.dealer_idle_timeout = 0.05
	expect_eq(main.controller.phase, GameController.PHASE_DEALER_CHOICE, "scene match starts at the dealer choice")
	await create_timer(0.4).timeout
	check(main.controller.phase != GameController.PHASE_DEALER_CHOICE, "scene idle timer acts for a silent dealer after the limit")
	main.dealer_idle_timeout = 360.0

	# Restore the real settings file.
	if had_cfg:
		var f := FileAccess.open(CFG_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(original_cfg)
			f.close()
	elif FileAccess.file_exists(CFG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG_PATH))

	print("New feature tests: %d checks, %d failure(s)" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
