extends CanvasLayer
## HUD for Dealer's Call: top strip (round, dealer, seats, status), table log,
## round-result scorecard, bottom action strip with phase-legal choices/hotkeys,
## bankroll flash deltas, and menu/settings + help overlay.

signal settings_changed(settings: Dictionary)

const C_CREAM := Color("f4ead4")
const C_BRASS := Color("e8be74")
const C_MUTED := Color("9cb0b4")
const C_GOOD := Color("93d99a")
const C_BAD := Color("ec8d79")
const C_PANEL := Color(0.045, 0.075, 0.09, 0.88)
const C_BORDER := Color(0.55, 0.42, 0.25, 0.9)
const DELTA_DISPLAY_MS := 2800

var _controller: GameController = null
var _looking: bool = true
var _cinematic_mode: bool = false
var _busy: bool = false
var _busy_message: String = ""

var _reticle: Label
var _look_hint: Label
var _round_label: Label
var _dealer_label: Label
var _phase_badge: Label
var _status_label: Label
var _chips_row: HBoxContainer
var _menu_button: Button
var _log_panel: PanelContainer
var _log_label: RichTextLabel
var _result_panel: PanelContainer
var _result_title: Label
var _result_body: RichTextLabel
var _hand_label: Label
var _action_panel: PanelContainer
var _buttons_row: HBoxContainer
var _offer_row: HBoxContainer
var _offer_presets_row: HBoxContainer
var _offer_spin: SpinBox
var _offer_hint: Label
var _waiting_label: Label
var _btn_double: Button
var _btn_out: Button
var _btn_take: Button
var _btn_takeover_fold: Button
var _btn_challenge: Button
var _btn_fold: Button
var _btn_request: Button
var _btn_accept: Button
var _btn_refuse: Button
var _btn_next: Button

var _menu_overlay: Control
var _seat_option: OptionButton
var _sens_slider: HSlider
var _invert_check: CheckButton
var _reduce_check: CheckButton
var _mute_check: CheckButton
var _volume_slider: HSlider
var _pixel_option: OptionButton

var _world_markers_root: Control
var _bot_marker_pool: Array[Dictionary] = []
var _showdown_marker_pool: Array[Dictionary] = []

var _bankroll_deltas: Dictionary = {}
var _delta_timer: Timer


func _ready() -> void:
	layer = 10
	_delta_timer = Timer.new()
	_delta_timer.name = "DeltaClearTimer"
	_delta_timer.one_shot = true
	_delta_timer.timeout.connect(_prune_expired_deltas)
	add_child(_delta_timer)
	_build_ui()
	refresh()


func bind(controller: GameController) -> void:
	if _controller != null:
		if _controller.state_changed.is_connected(refresh):
			_controller.state_changed.disconnect(refresh)
		if _controller.bankroll_changed.is_connected(_on_bankroll_changed):
			_controller.bankroll_changed.disconnect(_on_bankroll_changed)
		if _controller.cards_dealt.is_connected(clear_bankroll_deltas):
			_controller.cards_dealt.disconnect(clear_bankroll_deltas)
	_controller = controller
	_bankroll_deltas.clear()
	if _controller != null:
		_controller.state_changed.connect(refresh)
		_controller.bankroll_changed.connect(_on_bankroll_changed)
		_controller.cards_dealt.connect(clear_bankroll_deltas)
	refresh()


func clear_bankroll_deltas() -> void:
	if _bankroll_deltas.is_empty():
		return
	_bankroll_deltas.clear()
	_rebuild_chips()


func set_looking(looking: bool) -> void:
	_looking = looking
	_update_reticle_and_hint()


func set_cinematic_mode(active: bool) -> void:
	_cinematic_mode = active
	_update_reticle_and_hint()


func set_presentation_busy(busy: bool, message: String = "") -> void:
	_busy = busy
	_busy_message = message
	refresh()


func is_presentation_busy() -> bool:
	return _busy


func is_menu_open() -> bool:
	return _menu_overlay != null and _menu_overlay.visible


func close_menu() -> void:
	if is_menu_open():
		_set_menu_visible(false)


func _update_reticle_and_hint() -> void:
	if _reticle != null:
		_reticle.visible = _looking and not _cinematic_mode
	if _look_hint != null:
		if _cinematic_mode:
			_look_hint.text = "SHOWDOWN VIEW"
		else:
			_look_hint.text = "ESC  free cursor" if _looking else "ESC  back to look mode"


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_reticle = Label.new()
	_reticle.text = "+"
	_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_reticle.add_theme_font_size_override("font_size", 18)
	_reticle.add_theme_color_override("font_color", Color(0.96, 0.9, 0.78, 0.65))
	_reticle.anchor_left = 0.5
	_reticle.anchor_top = 0.5
	_reticle.anchor_right = 0.5
	_reticle.anchor_bottom = 0.5
	_reticle.offset_left = -12.0
	_reticle.offset_top = -12.0
	_reticle.offset_right = 12.0
	_reticle.offset_bottom = 12.0
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_reticle)

	_build_world_markers_layer(root)
	_build_top_strip(root)
	_build_log_panel(root)
	_build_result_panel(root)
	_build_action_panel(root)
	_build_menu(root)
	set_looking(true)


func _build_world_markers_layer(root: Control) -> void:
	_world_markers_root = Control.new()
	_world_markers_root.name = "WorldMarkers"
	_world_markers_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world_markers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_world_markers_root)

	_bot_marker_pool.clear()
	for i in range(4):
		var panel := _panel(Color(0.04, 0.075, 0.09, 0.86), C_BORDER, 9.0, 4.0)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.visible = false
		_world_markers_root.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(box)
		var top_row := HBoxContainer.new()
		top_row.alignment = BoxContainer.ALIGNMENT_CENTER
		top_row.add_theme_constant_override("separation", 6)
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top_row)
		var name_lbl := _label("", 12, C_CREAM)
		var money_lbl := _label("", 12, C_BRASS)
		top_row.add_child(name_lbl)
		top_row.add_child(money_lbl)
		var tag_lbl := _label("", 10, C_BRASS)
		tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(tag_lbl)
		_bot_marker_pool.append({
			"panel": panel,
			"name": name_lbl,
			"money": money_lbl,
			"tag": tag_lbl,
		})

	_showdown_marker_pool.clear()
	for i in range(5):
		var header_panel := _panel(Color(0.035, 0.065, 0.08, 0.90), C_BORDER, 10.0, 3.0)
		header_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header_panel.visible = false
		_world_markers_root.add_child(header_panel)
		var header_lbl := _label("", 13, C_CREAM)
		header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header_panel.add_child(header_lbl)

		var verdict_panel := _panel(Color(0.035, 0.065, 0.08, 0.92), C_BORDER, 10.0, 3.0)
		verdict_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		verdict_panel.visible = false
		_world_markers_root.add_child(verdict_panel)
		var verdict_lbl := _label("", 13, C_BRASS)
		verdict_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		verdict_panel.add_child(verdict_lbl)

		_showdown_marker_pool.append({
			"header_panel": header_panel,
			"header_label": header_lbl,
			"verdict_panel": verdict_panel,
			"verdict_label": verdict_lbl,
		})


func update_world_overlays(bot_markers: Array, showdown_markers: Array) -> void:
	if _world_markers_root == null:
		return
	var menu_open: bool = is_menu_open()
	_world_markers_root.visible = not menu_open
	if menu_open:
		return

	for i in range(_bot_marker_pool.size()):
		var entry: Dictionary = _bot_marker_pool[i]
		var panel: PanelContainer = entry["panel"]
		if i >= bot_markers.size():
			panel.visible = false
			continue
		var info: Dictionary = bot_markers[i]
		var pos: Vector2 = info["screen_pos"]
		var accent: Color = info["accent"]
		var acting: bool = bool(info["acting"])
		var eliminated: bool = bool(info["eliminated"])
		(entry["name"] as Label).text = str(info["name"])
		(entry["name"] as Label).add_theme_color_override("font_color", Color("7b878c") if eliminated else accent.lightened(0.25))
		(entry["money"] as Label).text = str(info["money"])
		(entry["money"] as Label).add_theme_color_override("font_color", C_BAD if eliminated else C_CREAM)
		var tag_text: String = str(info["tag"])
		var tag_lbl: Label = entry["tag"]
		tag_lbl.visible = tag_text != ""
		tag_lbl.text = tag_text
		tag_lbl.add_theme_color_override("font_color", C_BAD if eliminated else (C_BRASS if acting else C_MUTED))
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		if style != null:
			style.border_color = accent.lightened(0.2) if acting else Color(accent.r, accent.g, accent.b, 0.55)
			style.set_border_width_all(2 if acting else 1)
		var size: Vector2 = panel.get_combined_minimum_size()
		panel.size = size
		panel.position = Vector2(pos.x - size.x * 0.5, pos.y - size.y * 0.5)
		panel.visible = true

	for i in range(_showdown_marker_pool.size()):
		var entry: Dictionary = _showdown_marker_pool[i]
		var header_panel: PanelContainer = entry["header_panel"]
		var verdict_panel: PanelContainer = entry["verdict_panel"]
		if i >= showdown_markers.size():
			header_panel.visible = false
			verdict_panel.visible = false
			continue
		var info: Dictionary = showdown_markers[i]
		var accent: Color = info["accent"]
		var header_lbl: Label = entry["header_label"]
		header_lbl.text = str(info["header_text"])
		header_lbl.add_theme_color_override("font_color", accent.lightened(0.25))
		var h_style := header_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if h_style != null:
			h_style.border_color = accent
		var h_size: Vector2 = header_panel.get_combined_minimum_size()
		header_panel.size = h_size
		var h_pos: Vector2 = info["header_pos"]
		header_panel.position = Vector2(h_pos.x - h_size.x * 0.5, h_pos.y - h_size.y * 0.5)
		header_panel.visible = true

		var show_verdict: bool = bool(info["show_verdict"])
		verdict_panel.visible = show_verdict
		if show_verdict:
			var v_color: Color = info["verdict_color"]
			var verdict_lbl: Label = entry["verdict_label"]
			verdict_lbl.text = str(info["verdict_text"])
			verdict_lbl.add_theme_color_override("font_color", v_color)
			var v_style := verdict_panel.get_theme_stylebox("panel") as StyleBoxFlat
			if v_style != null:
				v_style.border_color = v_color
			var v_size: Vector2 = verdict_panel.get_combined_minimum_size()
			verdict_panel.size = v_size
			var v_pos: Vector2 = info["verdict_pos"]
			verdict_panel.position = Vector2(v_pos.x - v_size.x * 0.5, v_pos.y - v_size.y * 0.5)


func _build_top_strip(root: Control) -> void:
	var top_panel := _panel()
	top_panel.anchor_left = 0.0
	top_panel.anchor_top = 0.0
	top_panel.anchor_right = 1.0
	top_panel.anchor_bottom = 0.0
	top_panel.offset_left = 16.0
	top_panel.offset_top = 10.0
	top_panel.offset_right = -16.0
	top_panel.offset_bottom = 10.0
	top_panel.grow_vertical = Control.GROW_DIRECTION_END
	root.add_child(top_panel)

	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 5)
	top_panel.add_child(top_box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	top_box.add_child(title_row)

	var title := _label("DEALER'S CALL", 19, C_BRASS)
	title_row.add_child(title)
	_round_label = _label("ROUND 0", 14, C_CREAM)
	title_row.add_child(_round_label)
	_dealer_label = _label("DEALER: -", 14, C_CREAM)
	title_row.add_child(_dealer_label)
	_phase_badge = _label("", 12, C_BRASS)
	title_row.add_child(_phase_badge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(spacer)

	_look_hint = _label("ESC  free cursor", 12, C_MUTED)
	title_row.add_child(_look_hint)
	_menu_button = _button("Menu", 13)
	_menu_button.pressed.connect(_toggle_menu)
	title_row.add_child(_menu_button)

	_chips_row = HBoxContainer.new()
	_chips_row.add_theme_constant_override("separation", 8)
	top_box.add_child(_chips_row)

	_status_label = _label("", 14, C_CREAM)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_box.add_child(_status_label)


func _build_log_panel(root: Control) -> void:
	_log_panel = _panel(Color(0.045, 0.075, 0.09, 0.68), Color(0.55, 0.42, 0.25, 0.42), 11.0, 7.0)
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_top = 0.0
	_log_panel.anchor_right = 0.0
	_log_panel.anchor_bottom = 0.0
	_log_panel.offset_left = 16.0
	_log_panel.offset_top = 152.0
	_log_panel.offset_right = 248.0
	_log_panel.offset_bottom = 152.0
	_log_panel.grow_vertical = Control.GROW_DIRECTION_END
	_log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_log_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	_log_panel.add_child(box)
	box.add_child(_label("TABLE TALK", 10, C_BRASS))
	_log_label = RichTextLabel.new()
	_log_label.bbcode_enabled = true
	_log_label.fit_content = true
	_log_label.scroll_active = false
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.custom_minimum_size.x = 204.0
	_log_label.add_theme_font_size_override("normal_font_size", 11)
	_log_label.add_theme_color_override("default_color", Color(0.85, 0.89, 0.88, 0.9))
	_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_log_label)


func _build_result_panel(root: Control) -> void:
	_result_panel = _panel(C_PANEL, C_BRASS, 14.0, 10.0)
	_result_panel.anchor_left = 1.0
	_result_panel.anchor_top = 1.0
	_result_panel.anchor_right = 1.0
	_result_panel.anchor_bottom = 1.0
	_result_panel.offset_left = -368.0
	_result_panel.offset_top = -16.0
	_result_panel.offset_right = -16.0
	_result_panel.offset_bottom = -16.0
	_result_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_result_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_result_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_result_panel.add_child(box)
	_result_title = _label("ROUND RESULT", 15, C_BRASS)
	box.add_child(_result_title)
	_result_body = RichTextLabel.new()
	_result_body.bbcode_enabled = true
	_result_body.fit_content = true
	_result_body.scroll_active = false
	_result_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_body.custom_minimum_size.x = 316.0
	_result_body.add_theme_font_size_override("normal_font_size", 12)
	_result_body.add_theme_color_override("default_color", C_CREAM)
	_result_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_result_body)


func _build_action_panel(root: Control) -> void:
	_action_panel = _panel(Color(0.045, 0.075, 0.09, 0.9), C_BORDER, 16.0, 10.0)
	_action_panel.anchor_left = 0.5
	_action_panel.anchor_top = 1.0
	_action_panel.anchor_right = 0.5
	_action_panel.anchor_bottom = 1.0
	_action_panel.offset_left = 0.0
	_action_panel.offset_top = -16.0
	_action_panel.offset_right = 0.0
	_action_panel.offset_bottom = -16.0
	_action_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_action_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_action_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	_action_panel.add_child(box)

	_hand_label = _label("", 13, C_CREAM)
	_hand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hand_label)

	_offer_row = HBoxContainer.new()
	_offer_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_offer_row.add_theme_constant_override("separation", 8)
	box.add_child(_offer_row)
	_offer_hint = _label("Ask dealer to pay", 12, C_MUTED)
	_offer_row.add_child(_offer_hint)
	_offer_spin = SpinBox.new()
	_offer_spin.prefix = "$"
	_offer_spin.min_value = 1.0
	_offer_spin.max_value = 100000.0
	_offer_spin.step = 1000.0
	_offer_spin.value = 10000.0
	_offer_spin.custom_minimum_size.x = 132.0
	_offer_spin.add_theme_font_size_override("font_size", 14)
	_offer_row.add_child(_offer_spin)

	_offer_presets_row = HBoxContainer.new()
	_offer_presets_row.add_theme_constant_override("separation", 4)
	_offer_row.add_child(_offer_presets_row)
	for preset in [["10%", 0.10], ["25%", 0.25], ["50%", 0.50], ["Max", 1.0]]:
		var p_btn := _button(str(preset[0]), 11)
		p_btn.add_theme_stylebox_override("normal", _make_style(Color("163038"), Color(0.55, 0.42, 0.25, 0.7), 1, 5, 7.0, 4.0))
		p_btn.add_theme_stylebox_override("hover", _make_style(Color("234a54"), C_BRASS, 1, 5, 7.0, 4.0))
		p_btn.pressed.connect(_on_offer_preset_pressed.bind(float(preset[1])))
		_offer_presets_row.add_child(p_btn)

	_btn_request = _button("Request Deal (A)", 14)
	_btn_request.pressed.connect(_on_request_pressed)
	_offer_row.add_child(_btn_request)

	_buttons_row = HBoxContainer.new()
	_buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons_row.add_theme_constant_override("separation", 10)
	box.add_child(_buttons_row)

	_btn_double = _add_action_button("Double (D)", _on_double_pressed)
	_btn_out = _add_action_button("Out (O)", _on_out_pressed)
	_btn_take = _add_action_button("Take Dealer (T)", _on_take_pressed)
	_btn_takeover_fold = _add_action_button("Fold (F)", _on_fold_pressed)
	_btn_challenge = _add_action_button("Challenge (C)", _on_challenge_pressed)
	_btn_fold = _add_action_button("Fold (F)", _on_fold_pressed)
	_btn_accept = _add_action_button("Accept Deal (Y)", _on_accept_pressed)
	_btn_accept.add_theme_stylebox_override("normal", _button_style(Color("1d4739"), C_GOOD))
	_btn_accept.add_theme_stylebox_override("hover", _button_style(Color("28614d"), C_BRASS))
	_btn_refuse = _add_action_button("Refuse (N)", _on_refuse_pressed)
	_btn_next = _add_action_button("Next Round (Enter)", _on_next_pressed)
	_waiting_label = _label("", 13, C_MUTED)
	_waiting_label.visible = false
	_buttons_row.add_child(_waiting_label)


func _add_action_button(text: String, callback: Callable) -> Button:
	var btn := _button(text, 14)
	btn.pressed.connect(callback)
	_buttons_row.add_child(btn)
	return btn


func _build_menu(root: Control) -> void:
	_menu_overlay = Control.new()
	_menu_overlay.name = "MenuOverlay"
	_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_overlay.visible = false
	root.add_child(_menu_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.06, 0.58)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_overlay.add_child(center)

	var panel := _panel(C_PANEL, C_BRASS, 22.0, 14.0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(_label("MENU & SETTINGS", 20, C_BRASS))

	var match_row := HBoxContainer.new()
	match_row.add_theme_constant_override("separation", 10)
	box.add_child(match_row)
	match_row.add_child(_label("New match — seats", 14, C_CREAM))
	_seat_option = OptionButton.new()
	for count in range(GameController.MIN_SEATS, GameController.MAX_SEATS + 1):
		_seat_option.add_item("%d players" % count, count)
	_seat_option.select(1)
	_seat_option.custom_minimum_size.x = 130.0
	match_row.add_child(_seat_option)
	var start_btn := _button("Start New Match", 14)
	start_btn.pressed.connect(_on_start_new_match)
	match_row.add_child(start_btn)

	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 10)
	box.add_child(sens_row)
	var sens_label := _label("Mouse sensitivity", 14, C_CREAM)
	sens_label.custom_minimum_size.x = 180.0
	sens_row.add_child(sens_label)
	_sens_slider = HSlider.new()
	_sens_slider.min_value = 0.2
	_sens_slider.max_value = 3.0
	_sens_slider.step = 0.05
	_sens_slider.value = 1.0
	_sens_slider.custom_minimum_size.x = 240.0
	_sens_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sens_slider.value_changed.connect(_on_setting_changed)
	sens_row.add_child(_sens_slider)

	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 10)
	box.add_child(vol_row)
	var vol_label := _label("Sound volume", 14, C_CREAM)
	vol_label.custom_minimum_size.x = 180.0
	vol_row.add_child(vol_label)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 1.0
	_volume_slider.step = 0.05
	_volume_slider.value = 0.7
	_volume_slider.custom_minimum_size.x = 240.0
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume_slider.value_changed.connect(_on_setting_changed)
	vol_row.add_child(_volume_slider)

	var pixel_row := HBoxContainer.new()
	pixel_row.add_theme_constant_override("separation", 10)
	box.add_child(pixel_row)
	var pixel_label := _label("3D pixel look", 14, C_CREAM)
	pixel_label.custom_minimum_size.x = 180.0
	pixel_row.add_child(pixel_label)
	_pixel_option = OptionButton.new()
	_pixel_option.add_item("Off — crisp native 3D", 1)
	_pixel_option.add_item("2x pixel — balanced", 2)
	_pixel_option.add_item("3x pixel — chunkiest", 3)
	_pixel_option.select(1)
	_pixel_option.custom_minimum_size.x = 240.0
	_pixel_option.item_selected.connect(_on_pixel_selected)
	pixel_row.add_child(_pixel_option)

	_invert_check = CheckButton.new()
	_invert_check.text = "Invert Y (vertical look)"
	_invert_check.add_theme_font_size_override("font_size", 14)
	_invert_check.add_theme_color_override("font_color", C_CREAM)
	_invert_check.toggled.connect(_on_setting_changed)
	box.add_child(_invert_check)

	_reduce_check = CheckButton.new()
	_reduce_check.text = "Reduced camera motion (disables pans, animations & lean-in)"
	_reduce_check.add_theme_font_size_override("font_size", 14)
	_reduce_check.add_theme_color_override("font_color", C_CREAM)
	_reduce_check.toggled.connect(_on_setting_changed)
	box.add_child(_reduce_check)

	_mute_check = CheckButton.new()
	_mute_check.text = "Mute sound"
	_mute_check.add_theme_font_size_override("font_size", 14)
	_mute_check.add_theme_color_override("font_color", C_CREAM)
	_mute_check.toggled.connect(_on_setting_changed)
	box.add_child(_mute_check)

	box.add_child(_label("HOW TO PLAY", 11, C_BRASS))
	var rules_text := (
		"• 20-card deck (4 each of A > K > Q > J > 10). Hands: 4 of a Kind > 3 of a Kind > Two Pairs > One Pair > High Card.\n"
		+ "• Dealer chooses Double (once/round) or Out (others may Take Dealer or Fold).\n"
		+ "• Players may Request Deal (ask dealer to pay them to fold); refused offers must Challenge or Fold.\n"
		+ "• Showdown: winners double, losers halve (losing dealer halves once). First to $10,000,000 + a round win wins."
	)
	var rules_label := _label(rules_text, 12, C_CREAM)
	rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_label.custom_minimum_size.x = 580.0
	box.add_child(rules_label)

	var controls_title := _label("CONTROLS", 11, C_BRASS)
	box.add_child(controls_title)
	var controls_text := (
		"Mouse: look around   |   Hold Right Mouse: lean in   |   Esc: free cursor / close menu\n"
		+ "D Double   O Out   T Take Dealer   A Request Deal   C Challenge   F Fold   Y Accept   N Refuse   Enter Next"
	)
	var controls_label := _label(controls_text, 12, C_MUTED)
	controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_label.custom_minimum_size.x = 580.0
	box.add_child(controls_label)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(close_row)
	var close_btn := _button("Close Menu", 14)
	close_btn.pressed.connect(_toggle_menu)
	close_row.add_child(close_btn)


# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _make_style(bg: Color, border: Color, border_width: int, radius: int, margin_h: float, margin_v: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	return style


func _panel(bg: Color = C_PANEL, border: Color = C_BORDER, margin_h: float = 14.0, margin_v: float = 10.0) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_style(bg, border, 2, 8, margin_h, margin_v))
	return panel


func _label(text: String, size: int = 14, color: Color = C_CREAM) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button_style(bg: Color, border: Color) -> StyleBoxFlat:
	return _make_style(bg, border, 2, 6, 12.0, 7.0)


func _button(text: String, size: int = 15) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", size)
	button.add_theme_color_override("font_color", C_CREAM)
	button.add_theme_color_override("font_hover_color", Color("fff6e0"))
	button.add_theme_color_override("font_pressed_color", C_CREAM)
	button.add_theme_color_override("font_focus_color", C_CREAM)
	button.add_theme_stylebox_override("normal", _button_style(Color("1b3a42"), C_BORDER))
	button.add_theme_stylebox_override("hover", _button_style(Color("27525c"), C_BRASS))
	button.add_theme_stylebox_override("pressed", _button_style(Color("12282e"), C_BRASS))
	button.add_theme_stylebox_override("disabled", _button_style(Color("1a252a"), Color(0.4, 0.4, 0.4, 0.6)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


# ---------------------------------------------------------------------------
# Refresh logic and bankroll deltas
# ---------------------------------------------------------------------------

func _on_bankroll_changed(player_index: int, old_value: int, new_value: int, _reason: String) -> void:
	var delta: int = new_value - old_value
	if delta == 0:
		return
	var now: int = Time.get_ticks_msec()
	_bankroll_deltas[player_index] = {"delta": delta, "expires": now + DELTA_DISPLAY_MS}
	if _delta_timer != null:
		_delta_timer.start(float(DELTA_DISPLAY_MS) / 1000.0 + 0.05)
	_rebuild_chips()


func _prune_expired_deltas() -> void:
	var now: int = Time.get_ticks_msec()
	var removed: bool = false
	for key in _bankroll_deltas.keys():
		if int(_bankroll_deltas[key].get("expires", 0)) <= now:
			_bankroll_deltas.erase(key)
			removed = true
	if removed:
		_rebuild_chips()


func refresh() -> void:
	if _controller == null or _status_label == null:
		return
	var c: GameController = _controller
	_round_label.text = "ROUND %d" % c.round_number
	if c.dealer_index >= 0 and c.dealer_index < c.players.size():
		_dealer_label.text = "DEALER: %s" % c.players[c.dealer_index].name.to_upper()
	else:
		_dealer_label.text = "DEALER: -"
	_phase_badge.text = _phase_callout(c)
	_status_label.text = _busy_message if (_busy and _busy_message != "") else c.status_text
	_rebuild_chips()
	_rebuild_log()
	_rebuild_result()
	_refresh_actions()


func _phase_callout(c: GameController) -> String:
	if _busy and _cinematic_mode:
		return "• SHOWDOWN"
	if _busy:
		return "• DEALING"
	match c.phase:
		GameController.PHASE_DEALER_CHOICE:
			return "• DEALER CALL"
		GameController.PHASE_TAKEOVER:
			return "• TAKEOVER"
		GameController.PHASE_OFFERS:
			return "• OFFERS"
		GameController.PHASE_OFFER_RESPONSE:
			return "• DEALER RESPONSE"
		GameController.PHASE_CHALLENGE_DECISION:
			return "• CHALLENGE"
		GameController.PHASE_ROUND_END:
			return "• ROUND END"
		GameController.PHASE_GAME_OVER:
			return "• MATCH OVER"
	return ""


func _acting_index() -> int:
	var c: GameController = _controller
	if c == null or _busy:
		return -1
	match c.phase:
		GameController.PHASE_DEALER_CHOICE, GameController.PHASE_OFFER_RESPONSE:
			return c.dealer_index
		GameController.PHASE_OFFERS, GameController.PHASE_CHALLENGE_DECISION:
			return c.current_offerer
	return -1


func _rebuild_chips() -> void:
	for child in _chips_row.get_children():
		_chips_row.remove_child(child)
		child.queue_free()
	var c: GameController = _controller
	if c == null:
		return
	var now: int = Time.get_ticks_msec()
	var acting: int = _acting_index()
	for i in range(c.players.size()):
		var seat: GameController.Seat = c.players[i]
		var is_dealer: bool = i == c.dealer_index
		var is_acting: bool = i == acting and c.phase != GameController.PHASE_TAKEOVER
		var delta_info: Dictionary = _bankroll_deltas.get(i, {})
		var active_delta: int = int(delta_info.get("delta", 0)) if int(delta_info.get("expires", 0)) > now else 0

		var border: Color = Color(0.55, 0.42, 0.25, 0.55)
		if is_acting:
			border = seat.accent.lightened(0.2)
		elif is_dealer:
			border = C_BRASS
		var bg: Color = Color(0.07, 0.11, 0.125, 0.9)
		if i == GameController.HUMAN_INDEX:
			bg = Color(0.08, 0.145, 0.165, 0.94)
		if is_acting:
			bg = bg.lightened(0.08)
		if seat.eliminated:
			bg = Color(0.05, 0.06, 0.07, 0.85)

		var chip := PanelContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_stylebox_override("panel", _make_style(bg, border, 2 if (is_dealer or is_acting) else 1, 6, 8.0, 4.0))
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chips_row.add_child(chip)

		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 1)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(box)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(row)

		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(10.0, 10.0)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var dot_style := StyleBoxFlat.new()
		dot_style.bg_color = seat.accent if not seat.eliminated else Color(0.35, 0.38, 0.4)
		dot_style.set_corner_radius_all(5)
		dot.add_theme_stylebox_override("panel", dot_style)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(dot)

		var name_text: String = "You" if i == GameController.HUMAN_INDEX else seat.name
		row.add_child(_label(name_text, 13, C_CREAM if not seat.eliminated else C_MUTED))
		var money_color: Color = C_BRASS if not seat.eliminated else C_MUTED
		if active_delta > 0:
			money_color = C_GOOD
		elif active_delta < 0:
			money_color = C_BAD
		row.add_child(_label("$%s" % GameController.format_money(seat.bankroll), 13, money_color))

		if active_delta != 0:
			var prefix: String = "+" if active_delta > 0 else "-"
			var delta_label := _label(
				"%s$%s" % [prefix, GameController.format_money(absi(active_delta))],
				11,
				C_GOOD if active_delta > 0 else C_BAD
			)
			row.add_child(delta_label)

		var tags: Array[String] = []
		if is_acting:
			tags.append("TURN")
		if is_dealer:
			tags.append("DEALER")
		if seat.doubled:
			tags.append("DOUBLED")
		if seat.eliminated:
			tags.append("ELIMINATED")
		elif seat.folded:
			tags.append("FOLDED")
		if not tags.is_empty():
			box.add_child(_label(" ".join(tags), 10, C_BRASS if is_acting else C_MUTED))


func _esc(text: String) -> String:
	return text.replace("[", "[lb]")


func _rebuild_log() -> void:
	var c: GameController = _controller
	if c == null or c.event_log.is_empty():
		_log_panel.visible = false
		return
	_log_panel.visible = true
	var lines: Array[String] = []
	var start: int = maxi(0, c.event_log.size() - 4)
	for i in range(start, c.event_log.size()):
		var text: String = _esc(c.event_log[i])
		if i == c.event_log.size() - 1:
			lines.append("[color=#f4ead4]%s[/color]" % text)
		else:
			lines.append("[color=#7f9499]%s[/color]" % text)
	_log_label.text = "\n".join(lines)


func _describe(cards: Array) -> String:
	return GameRules.hand_name(GameRules.evaluate_hand(cards))


func _outcome_text(c: GameController, result: Dictionary, outcome: String) -> String:
	if outcome == "pure_tie":
		return "Pure tie — no bankroll changes; %s stays dealer." % c.players[c.dealer_index].name
	if outcome == "no_winner":
		var note: String = str(result.get("note", ""))
		return note if note != "" else "Round ended with no winner."
	var winner: int = int(result.get("round_winner", -1))
	if winner >= 0 and winner < c.players.size():
		if outcome == "challenger_wins":
			return "%s wins and takes the dealer seat." % c.players[winner].name
		return "%s wins and stays dealer." % c.players[winner].name
	return "Round complete."


func _rebuild_result() -> void:
	var c: GameController = _controller
	if _busy or c == null or c.last_showdown.is_empty():
		_result_panel.visible = false
		return
	if c.phase != GameController.PHASE_ROUND_END and c.phase != GameController.PHASE_GAME_OVER:
		_result_panel.visible = false
		return
	_result_panel.visible = true
	var result: Dictionary = c.last_showdown
	if c.phase == GameController.PHASE_GAME_OVER and c.match_winner >= 0:
		_result_title.text = "MATCH OVER — %s WINS" % c.players[c.match_winner].name.to_upper()
	else:
		_result_title.text = "ROUND %d SCORECARD" % c.round_number

	var lines: Array[String] = []
	var dealer_name: String = str(result.get("dealer_name", ""))
	var dealer_hand: Array = result.get("dealer_hand", [])
	var dealer_before: int = int(result.get("dealer_bankroll_before", 0))
	var dealer_after: int = int(result.get("dealer_bankroll_after", 0))
	var outcome: String = str(result.get("outcome", ""))
	if dealer_hand.size() == GameRules.CARDS_PER_HAND:
		var dealer_line: String = "[color=#e8be74]Dealer %s[/color]  %s" % [
			_esc(dealer_name), _esc(_describe(dealer_hand))
		]
		if dealer_after != dealer_before:
			dealer_line += "   [color=#ec8d79]$%s -> $%s[/color]" % [
				GameController.format_money(dealer_before), GameController.format_money(dealer_after)
			]
		lines.append(dealer_line)

	var entries: Array = result.get("entries", [])
	if entries.is_empty():
		lines.append("[color=#9cb0b4]No challengers were revealed.[/color]")
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		var result_code: String = str(entry.get("result", "tie"))
		var color_hex: String = "#9cb0b4"
		var badge: String = "TIE"
		if result_code == "win":
			color_hex = "#93d99a"
			badge = "WIN"
		elif result_code == "lose":
			color_hex = "#ec8d79"
			badge = "LOSE"
		var hand_cards: Array = entry.get("hand", [])
		var old_money: String = GameController.format_money(int(entry.get("old_bankroll", 0)))
		var new_money: String = GameController.format_money(int(entry.get("new_bankroll", 0)))
		var line: String = "[color=%s]%s[/color]  %s  [color=%s][%s][/color]  $%s -> $%s" % [
			color_hex,
			_esc(str(entry.get("name", ""))),
			_esc(_describe(hand_cards)),
			color_hex,
			badge,
			old_money,
			new_money,
		]
		lines.append(line)
	lines.append("")
	lines.append("[color=#e8be74]%s[/color]" % _esc(_outcome_text(c, result, outcome)))

	var eliminated: Array = result.get("eliminated", [])
	if not eliminated.is_empty():
		var names: Array[String] = []
		for idx_variant in eliminated:
			var idx: int = int(idx_variant)
			if idx >= 0 and idx < c.players.size():
				names.append(c.players[idx].name)
		if not names.is_empty():
			lines.append("[color=#ec8d79]Eliminated: %s[/color]" % _esc(", ".join(names)))
	_result_body.text = "\n".join(lines)


func _configure_offer_spin(max_offer: int) -> void:
	var top: int = maxi(1, max_offer)
	var previous: float = _offer_spin.value
	var floor_value: int = 1000 if top >= 1000 else 1
	_offer_spin.min_value = float(floor_value)
	_offer_spin.max_value = float(top)
	_offer_spin.step = float(floor_value)
	_offer_spin.value = clampf(previous, float(floor_value), float(top))


func _on_offer_preset_pressed(fraction: float) -> void:
	if _controller == null or not _controller.can_human_offer():
		return
	var max_offer: int = _controller.max_human_offer()
	if max_offer <= 0:
		return
	var floor_value: int = 1000 if max_offer >= 1000 else 1
	var target: int = roundi(float(max_offer) * fraction)
	if max_offer >= 1000:
		target = int(roundf(float(target) / 1000.0) * 1000.0)
	_offer_spin.value = float(clampi(target, floor_value, max_offer))


func _refresh_actions() -> void:
	var c: GameController = _controller
	if c == null:
		return
	var can_double: bool = not _busy and c.can_human_double()
	var can_out: bool = not _busy and c.can_human_go_out()
	var can_takeover: bool = not _busy and c.can_human_takeover()
	var max_offer: int = c.max_human_offer()
	var can_offer: bool = not _busy and c.can_human_offer() and max_offer > 0
	var can_cf: bool = not _busy and c.can_human_challenge_or_fold()
	var can_respond: bool = not _busy and c.can_human_respond_offer()
	var round_over: bool = not _busy and (c.phase == GameController.PHASE_ROUND_END or c.phase == GameController.PHASE_GAME_OVER)

	_btn_double.visible = can_double
	_btn_out.visible = can_out
	_btn_take.visible = can_takeover
	_btn_takeover_fold.visible = can_takeover
	_btn_challenge.visible = can_cf
	_btn_fold.visible = can_cf
	_btn_accept.visible = can_respond
	_btn_refuse.visible = can_respond
	_btn_next.visible = round_over
	_offer_row.visible = can_offer

	if can_respond:
		var amount: int = int(c.pending_offer.get("amount", 0))
		_btn_accept.text = "Accept Deal (Y)  Pay $%s" % GameController.format_money(amount)
	else:
		_btn_accept.text = "Accept Deal (Y)"
	if round_over:
		_btn_next.text = "New Match (Enter)" if c.phase == GameController.PHASE_GAME_OVER else "Next Round (Enter)"
	if can_offer:
		_configure_offer_spin(max_offer)
		_offer_hint.text = "Ask dealer to pay (max $%s)" % GameController.format_money(max_offer)

	if c.players.size() > 0:
		var human: GameController.Seat = c.players[GameController.HUMAN_INDEX]
		if human.eliminated:
			_hand_label.text = "You are eliminated from this match."
		elif _busy and not _cinematic_mode:
			_hand_label.text = ""
		elif human.hand.is_empty():
			_hand_label.text = ""
		else:
			_hand_label.text = "YOUR HAND   %s" % c.hand_summary(GameController.HUMAN_INDEX)
	else:
		_hand_label.text = ""

	var any_action: bool = can_double or can_out or can_takeover or can_offer or can_cf or can_respond or round_over
	_waiting_label.visible = false
	_waiting_label.text = ""
	if _busy:
		_waiting_label.visible = true
		_waiting_label.text = _busy_message if _busy_message != "" else "Dealing..."
		return

	var human_eliminated: bool = c.players.size() > 0 and c.players[GameController.HUMAN_INDEX].eliminated
	if human_eliminated and not round_over:
		_waiting_label.visible = true
		_waiting_label.text = "You are eliminated — watching the bots."
	elif not any_action:
		_waiting_label.visible = true
		var pending: int = c.pending_bot_index()
		if c.phase == GameController.PHASE_TAKEOVER and c.human_takeover_choice != "":
			_waiting_label.text = "Waiting for the other players to choose..."
		elif pending >= 0:
			_waiting_label.text = "%s is thinking..." % c.players[pending].name
		else:
			_waiting_label.text = ""


# ---------------------------------------------------------------------------
# Menu + settings
# ---------------------------------------------------------------------------

func _toggle_menu() -> void:
	_set_menu_visible(not _menu_overlay.visible)


func _set_menu_visible(show_menu: bool) -> void:
	_menu_overlay.visible = show_menu
	if show_menu and _controller != null and _seat_option != null:
		for i in range(_seat_option.item_count):
			if _seat_option.get_item_id(i) == _controller.seat_count:
				_seat_option.select(i)
				break


func _on_start_new_match() -> void:
	if _controller == null:
		return
	var seats: int = _seat_option.get_selected_id()
	_set_menu_visible(false)
	_controller.start_match(seats)


func _on_setting_changed(_value: Variant = null) -> void:
	settings_changed.emit(get_settings())


func _on_pixel_selected(_index: int) -> void:
	settings_changed.emit(get_settings())


func get_settings() -> Dictionary:
	if _sens_slider == null:
		return {}
	return {
		"sensitivity": float(_sens_slider.value) * 0.0025,
		"invert_y": _invert_check.button_pressed,
		"reduced_motion": _reduce_check.button_pressed,
		"pixel_shrink": _pixel_option.get_selected_id(),
		"sfx_volume": float(_volume_slider.value),
		"sfx_muted": _mute_check.button_pressed,
	}


func apply_settings(settings: Dictionary) -> void:
	if _sens_slider == null:
		return
	if settings.has("sensitivity"):
		_sens_slider.set_value_no_signal(clampf(float(settings["sensitivity"]) / 0.0025, 0.2, 3.0))
	if settings.has("invert_y"):
		_invert_check.set_pressed_no_signal(bool(settings["invert_y"]))
	if settings.has("reduced_motion"):
		_reduce_check.set_pressed_no_signal(bool(settings["reduced_motion"]))
	if settings.has("pixel_shrink"):
		var shrink: int = clampi(int(settings["pixel_shrink"]), 1, 3)
		for i in range(_pixel_option.item_count):
			if _pixel_option.get_item_id(i) == shrink:
				_pixel_option.select(i)
				break
	if settings.has("sfx_volume"):
		_volume_slider.set_value_no_signal(clampf(float(settings["sfx_volume"]), 0.0, 1.0))
	if settings.has("sfx_muted"):
		_mute_check.set_pressed_no_signal(bool(settings["sfx_muted"]))


# ---------------------------------------------------------------------------
# Action callbacks
# ---------------------------------------------------------------------------

func _on_double_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_double():
		_controller.human_double()


func _on_out_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_go_out():
		_controller.human_go_out()


func _on_take_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_takeover():
		_controller.human_take_dealer()


func _on_fold_pressed() -> void:
	if _busy or _controller == null:
		return
	if _controller.can_human_takeover():
		_controller.human_decline_takeover()
	elif _controller.can_human_challenge_or_fold():
		_controller.human_fold()


func _on_challenge_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_challenge_or_fold():
		_controller.human_challenge()


func _on_request_pressed() -> void:
	if _busy or _controller == null or not _controller.can_human_offer():
		return
	var max_offer: int = _controller.max_human_offer()
	if max_offer <= 0:
		return
	var amount: int = int(clampf(roundf(_offer_spin.value), 1.0, float(max_offer)))
	_controller.human_request_offer(amount)


func _on_accept_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_respond_offer():
		_controller.human_respond_offer(true)


func _on_refuse_pressed() -> void:
	if not _busy and _controller != null and _controller.can_human_respond_offer():
		_controller.human_respond_offer(false)


func _on_next_pressed() -> void:
	if _busy or _controller == null:
		return
	if _controller.phase == GameController.PHASE_ROUND_END or _controller.phase == GameController.PHASE_GAME_OVER:
		_controller.start_next_round()


# ---------------------------------------------------------------------------
# Keyboard shortcuts (used when the mouse is captured or buttons are unclicked)
# ---------------------------------------------------------------------------

func _unhandled_key_input(event: InputEvent) -> void:
	if _controller == null or not event.pressed or event.echo:
		return
	if _busy:
		return
	if _menu_overlay != null and _menu_overlay.visible:
		var menu_key := event as InputEventKey
		if menu_key != null and (menu_key.keycode == KEY_ESCAPE or menu_key.physical_keycode == KEY_ESCAPE):
			_set_menu_visible(false)
			get_viewport().set_input_as_handled()
		return
	var key_event := event as InputEventKey
	if key_event == null:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	var c: GameController = _controller
	var handled: bool = true
	match key_event.keycode:
		KEY_D:
			if c.can_human_double():
				c.human_double()
		KEY_O:
			if c.can_human_go_out():
				c.human_go_out()
		KEY_T:
			if c.can_human_takeover():
				c.human_take_dealer()
		KEY_F:
			if c.can_human_takeover():
				c.human_decline_takeover()
			elif c.can_human_challenge_or_fold():
				c.human_fold()
		KEY_A:
			if c.can_human_offer():
				_on_request_pressed()
		KEY_C:
			if c.can_human_challenge_or_fold():
				c.human_challenge()
		KEY_Y:
			if c.can_human_respond_offer():
				c.human_respond_offer(true)
		KEY_N:
			if c.can_human_respond_offer():
				c.human_respond_offer(false)
		KEY_ENTER, KEY_KP_ENTER:
			if c.phase == GameController.PHASE_ROUND_END or c.phase == GameController.PHASE_GAME_OVER:
				c.start_next_round()
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()
