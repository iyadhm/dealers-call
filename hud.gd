extends CanvasLayer
## Pixel-art HUD for Dealer's Call: framed top strip (round, dealer, seats,
## status), Table Talk log, round scorecard, bottom action strip with
## phase-legal choices/hotkeys, bankroll flash deltas, and menu/settings + help.
##
## Styling: bitmap pixel fonts (assets/ui), nine-slice pixel frames, beveled
## pixel buttons, brass rivets, pixel icons and square corners. The 3D pixel
## look is mandatory; there is no clean-3D toggle here.

signal settings_changed(settings: Dictionary)

const FONT_SMALL: Font = preload("res://assets/ui/pixel_font_small.fnt")
const FONT_BIG: Font = preload("res://assets/ui/pixel_font_big.fnt")
const FS_SMALL := 18
const FS_BIG := 27

const C_CREAM := Color("f4ead4")
const C_BRASS := Color("f0c36a")
const C_MUTED := Color("a3b5b6")
const C_GOOD := Color("93e09c")
const C_BAD := Color("f08f7a")
const C_INK := Color("0a1418")
const C_PANEL := Color(0.043, 0.078, 0.094, 0.94)
const C_PANEL_ALT := Color(0.055, 0.098, 0.115, 0.94)
const C_BORDER := Color(0.72, 0.55, 0.32, 1.0)
const C_WOOD_HI := Color("7a5636")
const C_WOOD_LO := Color("3a2718")
const C_SHADOW := Color(0.0, 0.0, 0.0, 0.55)
const DELTA_DISPLAY_MS := 2800

var _controller: GameController = null
var _looking: bool = false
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
var _top_panel: PanelContainer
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

var _world_markers_root: Control
var _bot_marker_pool: Array[Dictionary] = []
var _showdown_marker_pool: Array[Dictionary] = []

var _bankroll_deltas: Dictionary = {}
var _delta_timer: Timer

var _tex_cache: Dictionary = {}
var _theme: Theme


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
	refresh()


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
			_look_hint.text = "ESC  free cursor" if _looking else "ESC  look around"


# ---------------------------------------------------------------------------
# Pixel art texture helpers (generated once, cached)
# ---------------------------------------------------------------------------

func _pattern_texture(key: String, rows: Array, palette: Dictionary, px_scale: int = 2) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var row_count: int = rows.size()
	var col_count: int = str(rows[0]).length()
	var img := Image.create_empty(col_count * px_scale, row_count * px_scale, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for ry in range(row_count):
		var row: String = str(rows[ry])
		for rx in range(col_count):
			var ch: String = row.substr(rx, 1)
			if not palette.has(ch):
				continue
			var col: Color = palette[ch]
			for py in range(px_scale):
				for px in range(px_scale):
					img.set_pixel(rx * px_scale + px, ry * px_scale + py, col)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


## Nine-slice pixel frame: notched corners, 2px brass border, dark inner line,
## rivets at the corners and a subtle checker dither in the fill.
func _frame_texture(key: String, bg: Color, bg_alt: Color, border: Color, inner: Color, tip: Color) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var s := 24
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(s):
		for x in range(s):
			var dx: int = mini(x, s - 1 - x)
			var dy: int = mini(y, s - 1 - y)
			var d: int = mini(dx, dy)
			var c: Color
			if dx < 2 and dy < 2:
				c = Color(0, 0, 0, 0)
			elif d < 2:
				c = border
			elif d == 2:
				c = inner
			elif dx == 3 and dy == 3:
				c = tip
			elif ((x >> 1) + (y >> 1)) % 2 == 0:
				c = bg
			else:
				c = bg_alt
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


## Beveled pixel button texture: 1px notch corners, dark outline, bright
## top/left inner edge, shaded bottom/right inner edge, dithered fill.
func _button_texture(key: String, bg: Color, bg_alt: Color, hi: Color, lo: Color, outline: Color) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var s := 16
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(s):
		for x in range(s):
			var dx: int = mini(x, s - 1 - x)
			var dy: int = mini(y, s - 1 - y)
			var c: Color
			if dx == 0 and dy == 0:
				c = Color(0, 0, 0, 0)
			elif dx == 0 or dy == 0:
				c = outline
			elif x <= 1 or y <= 1:
				c = hi
			elif x >= s - 2 or y >= s - 2:
				c = lo
			elif ((x >> 1) + (y >> 1)) % 2 == 0:
				c = bg
			else:
				c = bg_alt
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


func _flat_texture(key: String, w: int, h: int, fill: Color, outline: Color, hi: Color = Color(0, 0, 0, 0), lo: Color = Color(0, 0, 0, 0), px_scale: int = 2) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var W: int = w * px_scale
	var H: int = h * px_scale
	var img := Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	for y in range(H):
		for x in range(W):
			var dx: int = mini(x, W - 1 - x)
			var dy: int = mini(y, H - 1 - y)
			var c: Color = fill
			if dx == 0 and dy == 0:
				c = Color(0, 0, 0, 0)
			elif dx == 0 or dy == 0:
				c = outline
			elif hi.a > 0.0 and (dy == 1):
				c = hi
			elif lo.a > 0.0 and (dy == H - 2):
				c = lo
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


func _check_texture(key: String, is_on: bool) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var cells := 7
	var sc := 2
	var s := cells * sc
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	var outline := Color("2a1c10")
	var frame := Color("8a6a3e") if not is_on else Color("c9973f")
	var fill := Color("122228") if not is_on else Color("e8be74")
	var mark := Color("2a1c10")
	for y in range(s):
		for x in range(s):
			var dx: int = mini(x, s - 1 - x)
			var dy: int = mini(y, s - 1 - y)
			var c: Color = fill
			if dx == 0 and dy == 0:
				c = Color(0, 0, 0, 0)
			elif dx == 0 or dy == 0:
				c = outline
			elif dx == 1 or dy == 1:
				c = frame
			img.set_pixel(x, y, c)
	if is_on:
		# Chunky 2px-thick X drawn inside the box.
		for i in range(6, s - 6):
			for t in range(sc):
				img.set_pixel(i, i + t, mark)
				img.set_pixel(i + t, i, mark)
				img.set_pixel(s - 1 - i - t, i, mark)
				img.set_pixel(s - 1 - i, i + t, mark)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


func _make_stylebox(tex: Texture2D, margin: int, mh: float, mv: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = float(margin)
	sb.texture_margin_top = float(margin)
	sb.texture_margin_right = float(margin)
	sb.texture_margin_bottom = float(margin)
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = mh
	sb.content_margin_right = mh
	sb.content_margin_top = mv
	sb.content_margin_bottom = mv
	return sb


func _make_style(bg: Color, border: Color, border_width: int, _radius: int = 0, margin_h: float = 8.0, margin_v: float = 4.0) -> StyleBoxFlat:
	# Square corners and chunky borders: pixel-art surfaces, never rounded.
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(0)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	return style


func _frame_style(key: String, bg: Color = C_PANEL, bg_alt: Color = C_PANEL_ALT, border: Color = C_BORDER, mh: float = 16.0, mv: float = 10.0) -> StyleBoxTexture:
	var tex := _frame_texture("frame_" + key, bg, bg_alt, border, C_INK, Color("ffe2a0"))
	return _make_stylebox(tex, 8, mh, mv)


func _panel(bg: Color = C_PANEL, border: Color = C_BORDER, margin_h: float = 14.0, margin_v: float = 10.0, textured: bool = true) -> PanelContainer:
	var panel := PanelContainer.new()
	if textured:
		panel.add_theme_stylebox_override("panel", _frame_style("panel_%s_%s" % [bg.to_html(), border.to_html()], bg, bg.lightened(0.035), border, margin_h, margin_v))
	else:
		panel.add_theme_stylebox_override("panel", _make_style(bg, border, 2, 0, margin_h, margin_v))
	return panel


func _flat_plate(bg: Color, border: Color, margin_h: float = 8.0, margin_v: float = 4.0) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_style(bg, border, 2, 0, margin_h, margin_v))
	return panel


func _label(text: String, size: int = FS_SMALL, color: Color = C_CREAM, shadow: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", FONT_BIG if size >= FS_BIG else FONT_SMALL)
	label.add_theme_font_size_override("font_size", FS_BIG if size >= FS_BIG else FS_SMALL)
	label.add_theme_color_override("font_color", color)
	if shadow:
		label.add_theme_color_override("font_shadow_color", C_SHADOW)
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _rich_text() -> RichTextLabel:
	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rich.add_theme_font_override("normal_font", FONT_SMALL)
	rich.add_theme_font_override("bold_font", FONT_SMALL)
	rich.add_theme_font_override("italics_font", FONT_SMALL)
	rich.add_theme_font_override("mono_font", FONT_SMALL)
	rich.add_theme_font_size_override("normal_font_size", FS_SMALL)
	rich.add_theme_font_size_override("bold_font_size", FS_SMALL)
	rich.add_theme_font_size_override("italics_font_size", FS_SMALL)
	rich.add_theme_color_override("default_color", C_CREAM)
	rich.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rich


func _build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = FONT_SMALL
	theme.default_font_size = FS_SMALL

	# --- Buttons: beveled pixel plates.
	var btn_outline := Color("1b120b")
	var b_normal := _make_stylebox(_button_texture("btn_n", Color("213f48"), Color("254651"), Color("4c8590"), Color("132a31"), btn_outline), 6, 14.0, 9.0)
	var b_hover := _make_stylebox(_button_texture("btn_h", Color("2d5b66"), Color("336672"), Color("74b6bf"), Color("17343c"), btn_outline), 6, 14.0, 9.0)
	var b_pressed := _make_stylebox(_button_texture("btn_p", Color("16303a"), Color("193640"), Color("0e2027"), Color("3d6c77"), btn_outline), 6, 14.0, 9.0)
	var b_disabled := _make_stylebox(_button_texture("btn_d", Color("1a252a"), Color("1d292e"), Color("2a363b"), Color("141c20"), Color("101518")), 6, 14.0, 9.0)
	theme.set_stylebox("normal", "Button", b_normal)
	theme.set_stylebox("hover", "Button", b_hover)
	theme.set_stylebox("pressed", "Button", b_pressed)
	theme.set_stylebox("disabled", "Button", b_disabled)
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_font("font", "Button", FONT_SMALL)
	theme.set_font_size("font_size", "Button", FS_SMALL)
	theme.set_color("font_color", "Button", C_CREAM)
	theme.set_color("font_hover_color", "Button", Color("fff6dc"))
	theme.set_color("font_pressed_color", "Button", C_BRASS)
	theme.set_color("font_focus_color", "Button", C_CREAM)
	theme.set_color("font_hover_pressed_color", "Button", C_BRASS)
	theme.set_color("font_disabled_color", "Button", Color("6b7a7c"))
	theme.set_color("font_outline_color", "Button", Color(0, 0, 0, 0.6))
	theme.set_constant("outline_size", "Button", 0)
	theme.set_icon("arrow", "OptionButton", _pattern_texture("icon_arrow", [
		"#........#",
		"##......##",
		"###....###",
		".########.",
		"..######..",
		"...####...",
		"....##....",
	], {"#": Color("3d2a12"), " ": Color(0, 0, 0, 0)}, 2))
	theme.set_constant("arrow_margin", "OptionButton", 10)
	theme.set_constant("h_separation", "OptionButton", 8)

	# --- Text input (SpinBox line edit).
	theme.set_font("font", "LineEdit", FONT_SMALL)
	theme.set_font_size("font_size", "LineEdit", FS_SMALL)
	theme.set_stylebox("normal", "LineEdit", _make_style(Color("0c181d"), Color("8a6a3e"), 2, 0, 8.0, 4.0))
	theme.set_stylebox("focus", "LineEdit", _make_style(Color("0c181d"), C_BRASS, 2, 0, 8.0, 4.0))
	theme.set_color("font_color", "LineEdit", C_CREAM)
	theme.set_color("caret_color", "LineEdit", C_BRASS)
	theme.set_color("selection_color", "LineEdit", Color(0.94, 0.76, 0.42, 0.35))
	theme.set_icon("updown", "SpinBox", _pattern_texture("icon_updown", [
		"...##...",
		"..####..",
		".######.",
		"########",
		"........",
		"........",
		"########",
		".######.",
		"..####..",
		"...##...",
	], {"#": C_BRASS, " ": Color(0, 0, 0, 0)}, 2))

	# --- Popup menus (seat count).
	var popup := StyleBoxFlat.new()
	popup.bg_color = Color("0f1d23")
	popup.border_color = C_BORDER
	popup.set_border_width_all(2)
	popup.set_corner_radius_all(0)
	popup.content_margin_left = 8.0
	popup.content_margin_right = 8.0
	popup.content_margin_top = 6.0
	popup.content_margin_bottom = 6.0
	theme.set_stylebox("panel", "PopupMenu", popup)
	theme.set_stylebox("hover", "PopupMenu", _make_style(Color("2d5b66"), Color("74b6bf"), 1, 0, 6.0, 4.0))
	theme.set_font("font", "PopupMenu", FONT_SMALL)
	theme.set_font_size("font_size", "PopupMenu", FS_SMALL)
	theme.set_color("font_color", "PopupMenu", C_CREAM)
	theme.set_color("font_hover_color", "PopupMenu", Color("fff6dc"))
	theme.set_constant("v_separation", "PopupMenu", 6)
	theme.set_constant("h_separation", "PopupMenu", 8)

	# --- Sliders: pixel groove + pixel brass knob.
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color("0a1418")
	groove.border_color = Color("8a6a3e")
	groove.border_width_top = 2
	groove.border_width_bottom = 2
	groove.border_width_left = 2
	groove.border_width_right = 2
	groove.set_corner_radius_all(0)
	groove.content_margin_top = 5.0
	groove.content_margin_bottom = 5.0
	theme.set_stylebox("slider", "HSlider", groove)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("c9973f")
	fill.border_color = Color("f2cf7a")
	fill.border_width_top = 1
	fill.border_width_bottom = 1
	fill.content_margin_top = 5.0
	fill.content_margin_bottom = 5.0
	theme.set_stylebox("grabber_area", "HSlider", fill)
	var fill_hi := fill.duplicate() as StyleBoxFlat
	fill_hi.bg_color = Color("e8be74")
	theme.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	var grabber := _pattern_texture("icon_grabber", [
		"..######..",
		".#hhhhhh#.",
		"#hhbbbbhh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hbbbbbbh#",
		"#hhbbbbhh#",
		".#hhhhhh#.",
		"..######..",
	], {"#": Color("2a1c10"), "h": Color("f2cf7a"), "b": Color("b9863a")}, 2)
	theme.set_icon("grabber", "HSlider", grabber)
	theme.set_icon("grabber_highlight", "HSlider", grabber)
	theme.set_icon("grabber_disabled", "HSlider", grabber)

	# --- Check boxes.
	var check_on := _check_texture("check_on", true)
	var check_off := _check_texture("check_off", false)
	theme.set_icon("checked", "CheckButton", check_on)
	theme.set_icon("unchecked", "CheckButton", check_off)
	theme.set_icon("checked_disabled", "CheckButton", check_on)
	theme.set_icon("unchecked_disabled", "CheckButton", check_off)
	theme.set_font("font", "CheckButton", FONT_SMALL)
	theme.set_font_size("font_size", "CheckButton", FS_SMALL)
	theme.set_color("font_color", "CheckButton", C_CREAM)
	theme.set_color("font_hover_color", "CheckButton", Color("fff6dc"))
	theme.set_color("font_pressed_color", "CheckButton", C_CREAM)
	theme.set_color("font_hover_pressed_color", "CheckButton", Color("fff6dc"))
	theme.set_color("font_focus_color", "CheckButton", C_CREAM)
	theme.set_stylebox("normal", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("hover", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("pressed", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("hover_pressed", "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("focus", "CheckButton", StyleBoxEmpty.new())
	theme.set_constant("h_separation", "CheckButton", 8)
	return theme


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_theme = _build_theme()
	var root := Control.new()
	root.name = "HUDRoot"
	root.theme = _theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_reticle = Label.new()
	_reticle.text = "+"
	_reticle.add_theme_font_override("font", FONT_SMALL)
	_reticle.add_theme_font_size_override("font_size", FS_SMALL)
	_reticle.add_theme_color_override("font_color", Color(1.0, 0.93, 0.76, 0.75))
	_reticle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_reticle.add_theme_constant_override("shadow_offset_x", 2)
	_reticle.add_theme_constant_override("shadow_offset_y", 2)
	_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_reticle.anchor_left = 0.5
	_reticle.anchor_top = 0.5
	_reticle.anchor_right = 0.5
	_reticle.anchor_bottom = 0.5
	_reticle.offset_left = -14.0
	_reticle.offset_top = -14.0
	_reticle.offset_right = 14.0
	_reticle.offset_bottom = 14.0
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_reticle)

	_build_world_markers_layer(root)
	_build_top_strip(root)
	_build_log_panel(root)
	_build_result_panel(root)
	_build_action_panel(root)
	_build_menu(root)
	set_looking(false)


func _build_world_markers_layer(root: Control) -> void:
	_world_markers_root = Control.new()
	_world_markers_root.name = "WorldMarkers"
	_world_markers_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world_markers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_world_markers_root)

	_bot_marker_pool.clear()
	for i in range(4):
		var panel := _flat_plate(Color(0.035, 0.065, 0.08, 0.88), C_BORDER, 9.0, 4.0)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.visible = false
		_world_markers_root.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", -2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(box)
		var top_row := HBoxContainer.new()
		top_row.alignment = BoxContainer.ALIGNMENT_CENTER
		top_row.add_theme_constant_override("separation", 6)
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top_row)
		var name_lbl := _label("", FS_SMALL, C_CREAM, true)
		top_row.add_child(name_lbl)
		var money_lbl := _label("", FS_SMALL, C_BRASS, true)
		money_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(money_lbl)
		var tag_lbl := _label("", FS_SMALL, C_BRASS, true)
		tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag_lbl.visible = false
		box.add_child(tag_lbl)
		_bot_marker_pool.append({
			"panel": panel,
			"name": name_lbl,
			"money": money_lbl,
			"tag": tag_lbl,
		})

	_showdown_marker_pool.clear()
	for i in range(5):
		var header_panel := _flat_plate(Color(0.035, 0.065, 0.08, 0.92), C_BORDER, 10.0, 4.0)
		header_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header_panel.visible = false
		_world_markers_root.add_child(header_panel)
		var header_lbl := _label("", FS_SMALL, C_CREAM, true)
		header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header_panel.add_child(header_lbl)

		var verdict_panel := _flat_plate(Color(0.05, 0.09, 0.10, 0.95), C_BORDER, 10.0, 4.0)
		verdict_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		verdict_panel.visible = false
		_world_markers_root.add_child(verdict_panel)
		var verdict_lbl := _label("", FS_SMALL, C_BRASS, true)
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
		(entry["name"] as Label).add_theme_color_override("font_color", Color("7b878c") if eliminated else accent.lightened(0.35))
		(entry["money"] as Label).text = str(info["money"])
		(entry["money"] as Label).add_theme_color_override("font_color", C_BAD if eliminated else C_CREAM)
		var tag_text: String = str(info["tag"])
		var tag_lbl: Label = entry["tag"]
		tag_lbl.visible = tag_text != ""
		tag_lbl.text = tag_text
		tag_lbl.add_theme_color_override("font_color", C_BAD if eliminated else (C_BRASS if acting else C_MUTED))
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		if style != null:
			style.border_color = accent.lightened(0.25) if acting else Color(accent.r, accent.g, accent.b, 0.6)
			style.bg_color = Color(0.06, 0.11, 0.125, 0.92) if acting else Color(0.035, 0.065, 0.08, 0.88)
			style.set_border_width_all(2 if acting else 1)
		var size: Vector2 = panel.get_combined_minimum_size()
		panel.size = size
		var p_pos := Vector2(pos.x - size.x * 0.5, pos.y - size.y * 0.5)
		# Keep name plates clear of the fixed HUD panels so no name is cut off.
		if _top_panel != null:
			var top_rect: Rect2 = _top_panel.get_global_rect()
			if Rect2(p_pos, size).intersects(top_rect):
				p_pos.y = top_rect.end.y + 4.0
		if _log_panel != null and _log_panel.visible:
			var log_rect: Rect2 = _log_panel.get_global_rect()
			if Rect2(p_pos, size).intersects(log_rect):
				p_pos.x = log_rect.end.x + 4.0
		if _result_panel != null and _result_panel.visible:
			var result_rect: Rect2 = _result_panel.get_global_rect()
			if Rect2(p_pos, size).intersects(result_rect):
				p_pos.x = result_rect.position.x - size.x - 4.0
		panel.position = p_pos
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
		header_lbl.add_theme_color_override("font_color", accent.lightened(0.35))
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
				v_style.bg_color = Color(0.04, 0.07, 0.085, 0.96)
			var v_size: Vector2 = verdict_panel.get_combined_minimum_size()
			verdict_panel.size = v_size
			var v_pos: Vector2 = info["verdict_pos"]
			verdict_panel.position = Vector2(v_pos.x - v_size.x * 0.5, v_pos.y - v_size.y * 0.5)


func _build_top_strip(root: Control) -> void:
	var top_panel := _panel(C_PANEL, C_BORDER, 14.0, 8.0)
	top_panel.anchor_left = 0.0
	top_panel.anchor_top = 0.0
	top_panel.anchor_right = 1.0
	top_panel.anchor_bottom = 0.0
	top_panel.offset_left = 12.0
	top_panel.offset_top = 8.0
	top_panel.offset_right = -12.0
	top_panel.offset_bottom = 8.0
	top_panel.grow_vertical = Control.GROW_DIRECTION_END
	root.add_child(top_panel)
	_top_panel = top_panel

	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 3)
	top_panel.add_child(top_box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	top_box.add_child(title_row)

	var title := _label("DEALER'S CALL", FS_BIG, C_BRASS, true)
	title_row.add_child(title)
	_round_label = _label("ROUND 0", FS_SMALL, C_CREAM)
	_round_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_round_label)
	_dealer_label = _label("DEALER: -", FS_SMALL, C_CREAM)
	_dealer_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_dealer_label)
	_phase_badge = _label("", FS_SMALL, C_BRASS)
	_phase_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_phase_badge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(spacer)

	_look_hint = _label("ESC  free cursor", FS_SMALL, C_MUTED)
	_look_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_look_hint)
	_menu_button = _button("Menu", FS_SMALL)
	_menu_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_button.pressed.connect(_toggle_menu)
	title_row.add_child(_menu_button)

	_chips_row = HBoxContainer.new()
	_chips_row.add_theme_constant_override("separation", 6)
	top_box.add_child(_chips_row)

	_status_label = _label("", FS_SMALL, C_CREAM)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_box.add_child(_status_label)


func _build_log_panel(root: Control) -> void:
	# Compact corner panel: narrow, and only the last two table events.
	_log_panel = _panel(Color(0.04, 0.072, 0.088, 0.80), Color(0.72, 0.55, 0.32, 0.55), 9.0, 5.0)
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_top = 0.0
	_log_panel.anchor_right = 0.0
	_log_panel.anchor_bottom = 0.0
	_log_panel.offset_left = 12.0
	_log_panel.offset_top = 178.0
	_log_panel.offset_right = 244.0
	_log_panel.offset_bottom = 178.0
	_log_panel.grow_vertical = Control.GROW_DIRECTION_END
	_log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_log_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_log_panel.add_child(box)
	box.add_child(_label("TABLE TALK", FS_SMALL, C_BRASS))
	_log_label = _rich_text()
	_log_label.custom_minimum_size.x = 204.0
	box.add_child(_log_label)


func _build_result_panel(root: Control) -> void:
	# Top-right, under the top strip: keeps the bottom-right free for showdown
	# verdict labels and the bottom-center free for the action panel.
	_result_panel = _panel(C_PANEL, C_BRASS, 14.0, 10.0)
	_result_panel.anchor_left = 1.0
	_result_panel.anchor_top = 0.0
	_result_panel.anchor_right = 1.0
	_result_panel.anchor_bottom = 0.0
	_result_panel.offset_left = -452.0
	_result_panel.offset_top = 184.0
	_result_panel.offset_right = -14.0
	_result_panel.offset_bottom = 184.0
	_result_panel.grow_vertical = Control.GROW_DIRECTION_END
	_result_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_result_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_result_panel.add_child(box)
	_result_title = _label("ROUND RESULT", FS_SMALL, C_BRASS)
	_result_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_result_title)
	_result_body = _rich_text()
	_result_body.custom_minimum_size.x = 396.0
	box.add_child(_result_body)


func _build_action_panel(root: Control) -> void:
	_action_panel = _panel(C_PANEL, C_BORDER, 16.0, 9.0)
	_action_panel.anchor_left = 0.5
	_action_panel.anchor_top = 1.0
	_action_panel.anchor_right = 0.5
	_action_panel.anchor_bottom = 1.0
	_action_panel.offset_left = 0.0
	_action_panel.offset_top = -12.0
	_action_panel.offset_right = 0.0
	_action_panel.offset_bottom = -12.0
	_action_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_action_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_action_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	_action_panel.add_child(box)

	_hand_label = _label("", FS_SMALL, C_CREAM, true)
	_hand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hand_label)

	_offer_row = HBoxContainer.new()
	_offer_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_offer_row.add_theme_constant_override("separation", 8)
	box.add_child(_offer_row)
	_offer_hint = _label("Ask dealer to pay", FS_SMALL, C_MUTED)
	_offer_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_offer_row.add_child(_offer_hint)
	_offer_spin = SpinBox.new()
	_offer_spin.prefix = "$"
	_offer_spin.min_value = 1.0
	_offer_spin.max_value = 100000.0
	_offer_spin.step = 1000.0
	_offer_spin.value = 10000.0
	_offer_spin.custom_minimum_size.x = 164.0
	_offer_spin.get_line_edit().add_theme_font_override("font", FONT_SMALL)
	_offer_spin.get_line_edit().add_theme_font_size_override("font_size", FS_SMALL)
	_offer_spin.get_line_edit().add_theme_color_override("font_color", C_CREAM)
	_offer_spin.add_theme_font_override("font", FONT_SMALL)
	_offer_spin.add_theme_font_size_override("font_size", FS_SMALL)
	_offer_row.add_child(_offer_spin)

	_offer_presets_row = HBoxContainer.new()
	_offer_presets_row.add_theme_constant_override("separation", 4)
	_offer_row.add_child(_offer_presets_row)
	for preset in [["10%", 0.10], ["25%", 0.25], ["50%", 0.50], ["Max", 1.0]]:
		var p_btn := _button(str(preset[0]), FS_SMALL, true)
		p_btn.pressed.connect(_on_offer_preset_pressed.bind(float(preset[1])))
		_offer_presets_row.add_child(p_btn)

	_btn_request = _button("Request Deal (A)", FS_SMALL, false)
	var green_normal := _make_stylebox(_button_texture("btn_g_n", Color("1d4739"), Color("215140"), Color("4f9a7c"), Color("0f2a23"), btn_outline_color()), 6, 14.0, 9.0)
	var green_hover := _make_stylebox(_button_texture("btn_g_h", Color("2a644f"), Color("2f7059"), Color("7cc7a6"), Color("143a2e"), btn_outline_color()), 6, 14.0, 9.0)
	var green_pressed := _make_stylebox(_button_texture("btn_g_p", Color("143528"), Color("173b2d"), Color("0c2019"), Color("3d7c62"), btn_outline_color()), 6, 14.0, 9.0)
	_btn_request.add_theme_stylebox_override("normal", green_normal)
	_btn_request.add_theme_stylebox_override("hover", green_hover)
	_btn_request.add_theme_stylebox_override("pressed", green_pressed)
	_btn_request.pressed.connect(_on_request_pressed)
	_offer_row.add_child(_btn_request)

	_buttons_row = HBoxContainer.new()
	_buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons_row.add_theme_constant_override("separation", 10)
	box.add_child(_buttons_row)

	_btn_double = _add_action_button("Double (D)", _on_double_pressed, true)
	_btn_out = _add_action_button("Out (O)", _on_out_pressed, false)
	_btn_take = _add_action_button("Take Dealer (T)", _on_take_pressed, true)
	_btn_takeover_fold = _add_action_button("Fold (F)", _on_fold_pressed, false)
	_btn_challenge = _add_action_button("Challenge (C)", _on_challenge_pressed, true)
	_btn_fold = _add_action_button("Fold (F)", _on_fold_pressed, false)
	_btn_accept = _add_action_button("Accept Deal (Y)", _on_accept_pressed, true)
	_btn_accept.add_theme_stylebox_override("normal", _make_stylebox(_button_texture("btn_acc_n", Color("1d4739"), Color("215140"), Color("4f9a7c"), Color("0f2a23"), btn_outline_color()), 6, 14.0, 9.0))
	_btn_accept.add_theme_stylebox_override("hover", _make_stylebox(_button_texture("btn_acc_h", Color("2a644f"), Color("2f7059"), Color("f2cf7a"), Color("143a2e"), btn_outline_color()), 6, 14.0, 9.0))
	_btn_accept.add_theme_stylebox_override("pressed", _make_stylebox(_button_texture("btn_acc_p", Color("143528"), Color("173b2d"), Color("0c2019"), Color("3d7c62"), btn_outline_color()), 6, 14.0, 9.0))
	_btn_refuse = _add_action_button("Refuse (N)", _on_refuse_pressed, false)
	_btn_next = _add_action_button("Next Round (Enter)", _on_next_pressed, true)
	_waiting_label = _label("", FS_SMALL, C_MUTED)
	_waiting_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_waiting_label.visible = false
	_buttons_row.add_child(_waiting_label)


func btn_outline_color() -> Color:
	return Color("1b120b")


func _add_action_button(text: String, callback: Callable, highlight: bool) -> Button:
	var btn := _button(text, FS_SMALL, highlight)
	btn.pressed.connect(callback)
	_buttons_row.add_child(btn)
	return btn


func _build_menu(root: Control) -> void:
	_menu_overlay = Control.new()
	_menu_overlay.name = "MenuOverlay"
	_menu_overlay.theme = _theme
	_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_overlay.visible = false
	root.add_child(_menu_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.035, 0.05, 0.62)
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
	box.add_child(_label("MENU & SETTINGS", FS_BIG, C_BRASS, true))

	var match_row := HBoxContainer.new()
	match_row.add_theme_constant_override("separation", 10)
	box.add_child(match_row)
	var match_label := _label("New match — seats", FS_SMALL, C_CREAM)
	match_label.custom_minimum_size.x = 220.0
	match_row.add_child(match_label)
	_seat_option = OptionButton.new()
	for count in range(GameController.MIN_SEATS, GameController.MAX_SEATS + 1):
		_seat_option.add_item("%d players" % count, count)
	_seat_option.select(1)
	_seat_option.custom_minimum_size.x = 168.0
	match_row.add_child(_seat_option)
	var start_btn := _button("Start New Match", FS_SMALL)
	start_btn.pressed.connect(_on_start_new_match)
	match_row.add_child(start_btn)

	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 10)
	box.add_child(sens_row)
	var sens_label := _label("Mouse sensitivity", FS_SMALL, C_CREAM)
	sens_label.custom_minimum_size.x = 220.0
	sens_row.add_child(sens_label)
	_sens_slider = HSlider.new()
	_sens_slider.min_value = 0.2
	_sens_slider.max_value = 3.0
	_sens_slider.step = 0.05
	_sens_slider.value = 1.0
	_sens_slider.custom_minimum_size.x = 300.0
	_sens_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sens_slider.value_changed.connect(_on_setting_changed)
	sens_row.add_child(_sens_slider)

	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 10)
	box.add_child(vol_row)
	var vol_label := _label("Sound volume", FS_SMALL, C_CREAM)
	vol_label.custom_minimum_size.x = 220.0
	vol_row.add_child(vol_label)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 1.0
	_volume_slider.step = 0.05
	_volume_slider.value = 0.7
	_volume_slider.custom_minimum_size.x = 300.0
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume_slider.value_changed.connect(_on_setting_changed)
	vol_row.add_child(_volume_slider)

	_invert_check = CheckButton.new()
	_invert_check.text = "Invert Y (vertical look)"
	_invert_check.focus_mode = Control.FOCUS_NONE
	_invert_check.toggled.connect(_on_setting_changed)
	box.add_child(_invert_check)

	_reduce_check = CheckButton.new()
	_reduce_check.text = "Reduced camera motion (no pans, animations or lean-in)"
	_reduce_check.focus_mode = Control.FOCUS_NONE
	_reduce_check.toggled.connect(_on_setting_changed)
	box.add_child(_reduce_check)

	_mute_check = CheckButton.new()
	_mute_check.text = "Mute sound"
	_mute_check.focus_mode = Control.FOCUS_NONE
	_mute_check.toggled.connect(_on_setting_changed)
	box.add_child(_mute_check)

	var divider := ColorRect.new()
	divider.color = Color(0.72, 0.55, 0.32, 0.45)
	divider.custom_minimum_size = Vector2(0.0, 2.0)
	box.add_child(divider)

	box.add_child(_label("HOW TO PLAY", FS_SMALL, C_BRASS))
	var rules_text := (
		"• 20-card deck (4 each of A > K > Q > J > 10). Hands: 4 of a Kind > 3 of a Kind > Two Pairs > One Pair > High Card.\n"
		+ "• Dealer chooses Double (once/round) or Out (others may Take Dealer or Fold).\n"
		+ "• Players may Request Deal (ask the dealer to pay them to fold); refused offers must Challenge or Fold.\n"
		+ "• Showdown: winners double, losers halve (losing dealer halves once). First to $10,000,000 + a round win wins."
	)
	var rules_label := _label(rules_text, FS_SMALL, C_CREAM)
	rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_label.custom_minimum_size.x = 900.0
	box.add_child(rules_label)

	box.add_child(_label("CONTROLS", FS_SMALL, C_BRASS))
	var controls_text := (
		"Free cursor: click buttons.  Esc: look around / free cursor / close menu.\n"
		+ "Hold Right Mouse while looking: lean in.\n"
		+ "D Double   O Out   T Take Dealer   A Request Deal   C Challenge   F Fold   Y Accept   N Refuse   Enter Next"
	)
	var controls_label := _label(controls_text, FS_SMALL, C_MUTED)
	controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_label.custom_minimum_size.x = 900.0
	box.add_child(controls_label)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(close_row)
	var close_btn := _button("Close Menu", FS_SMALL)
	close_btn.pressed.connect(_toggle_menu)
	close_row.add_child(close_btn)


# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _button(text: String, size: int = FS_SMALL, small_preset: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", FONT_BIG if size >= FS_BIG else FONT_SMALL)
	button.add_theme_font_size_override("font_size", FS_BIG if size >= FS_BIG else FS_SMALL)
	if small_preset:
		var preset_margin_h: float = 8.0
		var preset_margin_v: float = 6.0
		var outline := btn_outline_color()
		button.add_theme_stylebox_override("normal", _make_stylebox(_button_texture("btn_pn", Color("143038"), Color("173840"), Color("356772"), Color("0c2026"), outline), 6, preset_margin_h, preset_margin_v))
		button.add_theme_stylebox_override("hover", _make_stylebox(_button_texture("btn_ph", Color("27525c"), Color("2d5e69"), Color("7cc0c8"), Color("122a31"), outline), 6, preset_margin_h, preset_margin_v))
		button.add_theme_stylebox_override("pressed", _make_stylebox(_button_texture("btn_pp", Color("0f252d"), Color("112a32"), Color("0a1a20"), Color("356772"), outline), 6, preset_margin_h, preset_margin_v))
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

		var border: Color = Color(0.72, 0.55, 0.32, 0.60)
		var border_width: int = 1
		if is_acting:
			border = seat.accent.lightened(0.25)
			border_width = 3
		elif is_dealer:
			border = C_BRASS
			border_width = 2
		var bg: Color = Color(0.05, 0.095, 0.11, 0.94)
		if i == GameController.HUMAN_INDEX:
			bg = Color(0.07, 0.135, 0.155, 0.96)
		if is_acting:
			bg = bg.lightened(0.06)
		if seat.eliminated:
			bg = Color(0.045, 0.055, 0.06, 0.9)

		var chip := PanelContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_stylebox_override("panel", _make_style(bg, border, border_width, 0, 8.0, 4.0))
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chips_row.add_child(chip)

		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", -2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(box)

		var name_text: String = "You" if i == GameController.HUMAN_INDEX else seat.name
		var name_color: Color = C_MUTED if seat.eliminated else seat.accent.lightened(0.35)
		box.add_child(_label(name_text, FS_SMALL, name_color))
		var money_color: Color = C_BRASS if not seat.eliminated else C_MUTED
		if active_delta > 0:
			money_color = C_GOOD
		elif active_delta < 0:
			money_color = C_BAD
		box.add_child(_label("$%s" % GameController.format_money(seat.bankroll), FS_SMALL, money_color))

		var tags: Array[String] = []
		if is_acting:
			tags.append("TURN")
		if seat.doubled:
			tags.append("DOUBLED")
		if seat.eliminated:
			tags.append("ELIMINATED")
		elif seat.folded:
			tags.append("FOLDED")
		if active_delta != 0:
			var prefix: String = "+" if active_delta > 0 else "-"
			tags.append("%s$%s" % [prefix, GameController.format_money(absi(active_delta))])
		if not tags.is_empty():
			var tag_color: Color = C_BRASS if is_acting else C_MUTED
			if active_delta > 0:
				tag_color = C_GOOD
			elif active_delta < 0:
				tag_color = C_BAD
			box.add_child(_label(" ".join(tags), FS_SMALL, tag_color))


func _esc(text: String) -> String:
	return text.replace("[", "[lb]")


func _rebuild_log() -> void:
	var c: GameController = _controller
	if _cinematic_mode:
		# Showdown view uses the scorecard column; the log would cover the mats.
		_log_panel.visible = false
		return
	if c == null or c.event_log.is_empty():
		_log_panel.visible = false
		return
	_log_panel.visible = true
	var lines: Array[String] = []
	var start: int = maxi(0, c.event_log.size() - 2)
	for i in range(start, c.event_log.size()):
		var text: String = _esc(c.event_log[i])
		if i == c.event_log.size() - 1:
			lines.append("[color=#f4ead4]%s[/color]" % text)
		else:
			lines.append("[color=#8ea3a6]%s[/color]" % text)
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


## Wide under-strip panel during normal play; narrow right-hand column while
## the showdown theatre owns the felt, so the scorecard never covers a mat.
func _apply_result_panel_layout() -> void:
	if _result_title != null:
		_result_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if _cinematic_mode:
		_result_panel.offset_left = -276.0
		_result_panel.offset_top = 158.0
		if _result_body != null:
			_result_body.custom_minimum_size.x = 200.0
	else:
		_result_panel.offset_left = -452.0
		_result_panel.offset_top = 184.0
		if _result_body != null:
			_result_body.custom_minimum_size.x = 396.0
	_result_panel.offset_right = -14.0


func _rebuild_result() -> void:
	var c: GameController = _controller
	_apply_result_panel_layout()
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
		var dealer_line: String = "[color=#f0c36a]Dealer %s[/color]  %s" % [
			_esc(dealer_name), _esc(_describe(dealer_hand))
		]
		if dealer_after != dealer_before:
			dealer_line += "   [color=#f08f7a]$%s -> $%s[/color]" % [
				GameController.format_money(dealer_before), GameController.format_money(dealer_after)
			]
		lines.append(dealer_line)

	var entries: Array = result.get("entries", [])
	if entries.is_empty():
		lines.append("[color=#a3b5b6]No challengers were revealed.[/color]")
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		var result_code: String = str(entry.get("result", "tie"))
		var color_hex: String = "#a3b5b6"
		var badge: String = "TIE"
		if result_code == "win":
			color_hex = "#93e09c"
			badge = "WIN"
		elif result_code == "lose":
			color_hex = "#f08f7a"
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
	lines.append("[color=#f0c36a]%s[/color]" % _esc(_outcome_text(c, result, outcome)))

	var eliminated: Array = result.get("eliminated", [])
	if not eliminated.is_empty():
		var names: Array[String] = []
		for idx_variant in eliminated:
			var idx: int = int(idx_variant)
			if idx >= 0 and idx < c.players.size():
				names.append(c.players[idx].name)
		if not names.is_empty():
			lines.append("[color=#f08f7a]Eliminated: %s[/color]" % _esc(", ".join(names)))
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


func get_settings() -> Dictionary:
	if _sens_slider == null:
		return {}
	return {
		"sensitivity": float(_sens_slider.value) * 0.0025,
		"invert_y": _invert_check.button_pressed,
		"reduced_motion": _reduce_check.button_pressed,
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
	# A price typed into the box must count even when the player clicks the
	# button without pressing Enter first: apply the text before reading value.
	if _offer_spin.has_method("apply"):
		_offer_spin.apply()
	_offer_spin.get_line_edit().release_focus()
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
