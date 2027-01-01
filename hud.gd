extends CanvasLayer
## Pixel-art HUD for Dealer's Call: framed top strip (round, dealer, seats,
## status), Table Talk log, round scorecard, bottom action strip with
## phase-legal choices/hotkeys, bankroll flash deltas, and menu/settings + help.
##
## Styling: bitmap pixel fonts (assets/ui), nine-slice pixel frames, beveled
## pixel buttons, brass rivets, pixel icons and square corners. The 3D pixel
## look is mandatory; there is no clean-3D toggle here.

signal settings_changed(settings: Dictionary)
signal start_game_requested(profile: Dictionary)
signal leave_to_menu_requested
signal quit_requested
signal map_changed(map_id: String)
signal character_preview_requested(character_id: String)
signal online_create_requested(profile: Dictionary)
signal online_join_requested(code: String, profile: Dictionary)
signal online_start_requested
signal online_leave_requested
signal chat_submitted(text: String)

## Playable locations shown in the main menu's location picker.
const MAP_INFO: Dictionary = {
	"terrace": {"name": "Campus Terrace", "blurb": "Daytime campus courtyard: green turf, black cafe tables, the BAR container kiosk, palms and busy students all around."},
	"observatory": {"name": "Observatory", "blurb": "After-hours card room: warm lamps, night windows, old furniture and quiet."},
}
const MAP_ORDER: Array[String] = ["terrace", "observatory"]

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
## Winning prize choices in the main menu ($1M to $100M). The default is
## $10,000,000, the classic win target.
const PRIZE_CHOICES: Array[int] = [1000000, 5000000, 10000000, 25000000, 100000000]
## How long a chat bubble stays above a player's head.
const CHAT_BUBBLE_MS := 4000

## Step tracker entries shown in the top bar (short names).
const STEP_ORDER: Array[String] = ["deal", "dealer", "deals", "showdown"]
const STEP_LABELS: Dictionary = {
	"deal": "DEAL",
	"dealer": "DEALER",
	"deals": "DEALS",
	"showdown": "SHOWDOWN",
}

var _controller: GameController = null
var _looking: bool = false
var _cinematic_mode: bool = false
var _busy: bool = false
var _busy_message: String = ""

var _ui_root: Control
var _reticle: Label
var _look_hint: Label
var _round_label: Label
var _dealer_label: Label
var _phase_badge: Label
var _status_label: Label
var _match_point_label: Label
var _step_labels: Dictionary = {}
var _step_nodes: Array[Control] = []
var _steps_row: HBoxContainer
var _title_row: HBoxContainer
var _top_box: VBoxContainer
var _chips_row: HBoxContainer
var _top_panel: PanelContainer
var _menu_button: Button
var _log_button: Button
var _log_panel: PanelContainer
var _log_label: RichTextLabel
var _log_open: bool = false
var _result_panel: PanelContainer
var _result_title: Label
var _result_headline: Label
var _result_table: VBoxContainer
var _prompt_label: Label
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
var _room_slider: HSlider
var _hud_scale_option: OptionButton
var _hud_scale: float = 1.0
var _quality_option: OptionButton
var _quality_mode: String = "auto"
var _touch_mode: bool = false
var _rotate_overlay: Control
var _chat_button: Button
var _chat_panel: PanelContainer
var _chat_edit: LineEdit
var _chat_bubble_pool: Array[Dictionary] = []
var _own_bubble_panel: PanelContainer
var _own_bubble_label: Label
var _chat_bubbles: Dictionary = {}
var _help_overlay: Control
var _win_overlay: Control
var _win_title: Label
var _win_prize_label: Label
var _win_detail_label: Label
var _win_rows: VBoxContainer

# Main menu (front screen): player name, character picker and table size.
var _gameplay_root: Control
var _main_menu_overlay: Control
var _map_buttons: Dictionary = {}
var _map_preview_label: Label
var _map_id: String = "terrace"
var _name_edit: LineEdit
var _main_seat_option: OptionButton
var _prize_option: OptionButton
var _win_target: int = GameController.WIN_TARGET
var _char_grid: GridContainer
var _char_buttons: Dictionary = {}
var _char_preview: Label
var _char_swatch: ColorRect
var _player_character: String = GameController.DEFAULT_HUMAN_CHARACTER
var _player_name: String = "Player"

# Online lobby (Play Online): create a room or join one with a room code.
var _online_overlay: Control
var _online_code_edit: LineEdit
var _online_create_btn: Button
var _online_join_btn: Button
var _online_room_label: Label
var _online_status_label: Label
var _online_players_label: Label
var _online_start_btn: Button
var _online_leave_btn: Button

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
	var vp: Viewport = get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_ui_scale):
		vp.size_changed.connect(_apply_ui_scale)
	_apply_ui_scale()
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


func is_main_menu_open() -> bool:
	return _main_menu_overlay != null and _main_menu_overlay.visible


func close_menu() -> void:
	if _help_overlay != null:
		_help_overlay.visible = false
	if is_menu_open():
		_set_menu_visible(false)


## Scales the whole HUD (100% / 125% / 150%) for small screens. The layout is
## drawn at the normal size and then scaled up, so the pixel fonts stay crisp.
func set_hud_scale(value: float) -> void:
	_hud_scale = clampf(value, 1.0, 1.5)
	if _hud_scale_option != null:
		var index: int = 0
		if _hud_scale >= 1.45:
			index = 2
		elif _hud_scale >= 1.2:
			index = 1
		_hud_scale_option.select(index)
	_apply_ui_scale()


func get_hud_scale() -> float:
	return _hud_scale


## Sets the winning prize: a round winner needs this bankroll to take the
## match. Keeps the controller and the main-menu picker in sync.
func set_win_target(value: int) -> void:
	_win_target = maxi(1, value)
	if _controller != null:
		_controller.set_win_target(_win_target)
	if _prize_option != null:
		var target_index: int = -1
		for i in range(_prize_option.item_count):
			if _prize_option.get_item_id(i) == _win_target:
				target_index = i
				break
		if target_index < 0:
			_prize_option.add_item("$%s" % GameController.format_money(_win_target), _win_target)
			target_index = _prize_option.item_count - 1
		_prize_option.select(target_index)


func get_win_target() -> int:
	return _win_target


func _on_prize_selected(index: int) -> void:
	if _prize_option == null:
		return
	set_win_target(int(_prize_option.get_item_id(index)))
	settings_changed.emit(get_settings())
	refresh()


func _apply_ui_scale() -> void:
	if _ui_root == null:
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var view_size: Vector2 = vp.get_visible_rect().size
	_ui_root.scale = Vector2(_hud_scale, _hud_scale)
	_ui_root.position = Vector2.ZERO
	_ui_root.size = view_size / _hud_scale
	_relayout_top_row()


## Keeps the round, dealer, step tracker and the Chat / Log / Menu buttons
## inside the top bar on small screens. The hint goes first, then the tracker
## moves to its own line, then the dealer label is dropped.
func _relayout_top_row() -> void:
	if _top_panel == null or _ui_root == null or _title_row == null or _steps_row == null:
		return
	var avail: float = _ui_root.size.x - 52.0
	var sep: float = float(_title_row.get_theme_constant("separation"))
	var round_w: float = _round_label.get_combined_minimum_size().x
	var dealer_w: float = _dealer_label.get_combined_minimum_size().x
	var hint_w: float = _look_hint.get_combined_minimum_size().x
	var chat_w: float = _chat_button.get_combined_minimum_size().x
	var log_w: float = _log_button.get_combined_minimum_size().x
	var menu_w: float = _menu_button.get_combined_minimum_size().x
	var steps_w: float = sep * float(maxi(0, _step_nodes.size() - 1))
	for node in _step_nodes:
		steps_w += node.get_combined_minimum_size().x
	var show_hint: bool = false
	var steps_in_title: bool = false
	var show_dealer: bool = true
	if _top_row_width(round_w, dealer_w, steps_w, hint_w, chat_w, log_w, menu_w, sep, true, true, true) <= avail:
		show_hint = true
		steps_in_title = true
	elif _top_row_width(round_w, dealer_w, steps_w, hint_w, chat_w, log_w, menu_w, sep, true, false, true) <= avail:
		steps_in_title = true
	elif _top_row_width(round_w, dealer_w, steps_w, hint_w, chat_w, log_w, menu_w, sep, false, false, true) <= avail:
		pass
	elif _top_row_width(round_w, dealer_w, steps_w, hint_w, chat_w, log_w, menu_w, sep, false, false, false) <= avail:
		show_dealer = false
	else:
		show_dealer = false
	_look_hint.visible = show_hint
	_dealer_label.visible = show_dealer
	var target: Container = _title_row if steps_in_title else _steps_row
	for node in _step_nodes:
		if node.get_parent() != target:
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			target.add_child(node)
	if steps_in_title:
		var idx: int = _dealer_label.get_index() + 1
		for node in _step_nodes:
			_title_row.move_child(node, idx)
			idx += 1
		_steps_row.visible = false
	else:
		_steps_row.visible = true


func _top_row_width(round_w: float, dealer_w: float, steps_w: float, hint_w: float, chat_w: float, log_w: float, menu_w: float, sep: float, with_steps: bool, with_hint: bool, with_dealer: bool) -> float:
	var parts: Array[float] = [round_w]
	if with_dealer:
		parts.append(dealer_w)
	if with_steps:
		parts.append(steps_w)
	parts.append(0.0)
	if with_hint:
		parts.append(hint_w)
	parts.append(chat_w)
	parts.append(log_w)
	parts.append(menu_w)
	var total: float = 0.0
	for part in parts:
		total += part
	return total + sep * float(maxi(0, parts.size() - 1))


func _update_reticle_and_hint() -> void:
	if _reticle != null:
		var can_look: bool = _looking or _touch_mode
		_reticle.visible = can_look and not _cinematic_mode and not is_main_menu_open() and not is_menu_open()
	if _look_hint != null:
		if _cinematic_mode:
			_look_hint.text = "SHOWDOWN VIEW"
		elif _touch_mode:
			_look_hint.text = "DRAG TO LOOK"
		else:
			_look_hint.text = "ESC  free cursor" if _looking else "ESC  look around"
	_relayout_top_row()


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


## Small 14x14 pixel portrait for a character picker card, built from the
## character's accent, skin, hair and top colors.
func _portrait_texture(info: Dictionary, key: String) -> ImageTexture:
	var cache_key := "portrait_" + key
	if _tex_cache.has(cache_key):
		return _tex_cache[cache_key]
	var accent := Color(str(info.get("accent", "4f9fe0")))
	var skin := Color(str(info.get("skin", "d8b28c")))
	var hair := Color(str(info.get("hair", "2a1e18")))
	var top := Color(str(info.get("top", "8a8f96")))
	var bg := accent.darkened(0.62)
	var edge := accent.darkened(0.25)
	var eye := Color("1b1416")
	var mouth := Color("7c4a3a")
	var px := 2
	var cells := 14
	var img := Image.create_empty(cells * px, cells * px, false, Image.FORMAT_RGBA8)
	img.fill(bg)
	var fill_rect := func(x0: int, y0: int, w: int, h: int, col: Color) -> void:
		for yy in range(y0, y0 + h):
			for xx in range(x0, x0 + w):
				if xx < 0 or yy < 0 or xx >= cells or yy >= cells:
					continue
				for sy in range(px):
					for sx in range(px):
						img.set_pixel(xx * px + sx, yy * px + sy, col)
	# Frame edge.
	fill_rect.call(0, 0, cells, 1, edge)
	fill_rect.call(0, cells - 1, cells, 1, edge)
	fill_rect.call(0, 0, 1, cells, edge)
	fill_rect.call(cells - 1, 0, 1, cells, edge)
	# Hair behind the head, shoulders, neck, face, hair top and fringe, eyes.
	fill_rect.call(3, 3, 8, 7, hair)
	fill_rect.call(2, 11, 10, 3, top)
	fill_rect.call(5, 10, 4, 1, skin)
	fill_rect.call(4, 5, 6, 5, skin)
	fill_rect.call(3, 2, 8, 2, hair)
	fill_rect.call(3, 4, 1, 3, hair)
	fill_rect.call(10, 4, 1, 3, hair)
	fill_rect.call(4, 4, 6, 1, hair)
	fill_rect.call(5, 6, 1, 1, eye)
	fill_rect.call(8, 6, 1, 1, eye)
	fill_rect.call(6, 8, 2, 1, mouth)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[cache_key] = tex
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
	root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.position = Vector2.ZERO
	root.size = get_viewport().get_visible_rect().size
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_ui_root = root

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
	# In-game HUD panels live in one group so the main menu can hide them all.
	_gameplay_root = Control.new()
	_gameplay_root.name = "GameplayHUD"
	_gameplay_root.theme = _theme
	_gameplay_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gameplay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_gameplay_root)
	_build_top_strip(_gameplay_root)
	_build_log_panel(_gameplay_root)
	_build_result_panel(_gameplay_root)
	_build_action_panel(_gameplay_root)
	_build_chat_ui(_gameplay_root)
	_build_main_menu(root)
	_build_online_lobby(root)
	_build_win_screen(root)
	_build_menu(root)
	_build_help(root)
	_build_rotate_overlay(root)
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

	# Speech bubbles above the other players' heads (screen space).
	_chat_bubble_pool.clear()
	for i in range(4):
		var bubble := _flat_plate(Color(0.96, 0.93, 0.85, 0.96), Color(0.45, 0.35, 0.2, 0.9), 8.0, 4.0)
		bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bubble.visible = false
		_world_markers_root.add_child(bubble)
		var bubble_lbl := _label("", FS_SMALL, Color("1c1a16"))
		bubble_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bubble.add_child(bubble_lbl)
		_chat_bubble_pool.append({"panel": bubble, "label": bubble_lbl})


func update_world_overlays(bot_markers: Array, showdown_markers: Array, chat_markers: Array = []) -> void:
	if _world_markers_root == null:
		return
	var menu_open: bool = is_menu_open() or is_main_menu_open()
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

	# Chat bubbles above the other seats' heads, kept below the top strip.
	for i in range(_chat_bubble_pool.size()):
		var b_entry: Dictionary = _chat_bubble_pool[i]
		var b_panel: PanelContainer = b_entry["panel"]
		if i >= chat_markers.size():
			b_panel.visible = false
			continue
		var c_info: Dictionary = chat_markers[i]
		var b_lbl: Label = b_entry["label"]
		var b_text: String = str(c_info["text"])
		if b_lbl.text != b_text:
			b_lbl.text = b_text
		var b_size: Vector2 = b_panel.get_combined_minimum_size()
		b_panel.size = b_size
		var c_pos: Vector2 = (c_info["screen_pos"] as Vector2) - Vector2(b_size.x * 0.5, b_size.y)
		if _top_panel != null:
			var b_top: Rect2 = _top_panel.get_global_rect()
			if Rect2(c_pos, b_size).intersects(b_top):
				c_pos.y = b_top.end.y + 4.0
		b_panel.position = c_pos
		b_panel.visible = true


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
	_top_box = top_box

	# Top row: round, dealer and the four-step tracker. The game title stays
	# on the main menu so this row has room to breathe. On narrow screens the
	# tracker moves to its own line (see _relayout_top_row).
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	top_box.add_child(title_row)
	_title_row = title_row

	_round_label = _label("ROUND 0", FS_BIG, C_BRASS, true)
	_round_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_round_label)
	_dealer_label = _label("DEALER: -", FS_SMALL, C_CREAM)
	_dealer_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_dealer_label)

	_step_labels.clear()
	_step_nodes.clear()
	for step_index in range(STEP_ORDER.size()):
		var step_key: String = STEP_ORDER[step_index]
		if step_index > 0:
			var sep := _label(">", FS_SMALL, C_MUTED)
			sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_step_nodes.append(sep)
		var step_lbl := _label(str(STEP_LABELS[step_key]), FS_SMALL, C_MUTED)
		step_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_step_nodes.append(step_lbl)
		_step_labels[step_key] = step_lbl

	var steps_row := HBoxContainer.new()
	steps_row.name = "StepsRow"
	steps_row.add_theme_constant_override("separation", 12)
	steps_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	steps_row.visible = false
	top_box.add_child(steps_row)
	_steps_row = steps_row

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(spacer)

	_look_hint = _label("ESC  free cursor", FS_SMALL, C_MUTED)
	_look_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_look_hint)
	_chat_button = _button("Chat", FS_SMALL, true)
	_chat_button.name = "ChatButton"
	_chat_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_button.pressed.connect(_toggle_chat)
	title_row.add_child(_chat_button)
	_log_button = _button("Log", FS_SMALL, true)
	_log_button.name = "LogButton"
	_log_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_log_button.pressed.connect(_toggle_log)
	title_row.add_child(_log_button)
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

	# Match point callout: shown when a seat is one win away from the target.
	_match_point_label = _label("", FS_SMALL, C_BRASS, true)
	_match_point_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_match_point_label.visible = false
	top_box.add_child(_match_point_label)


func _build_log_panel(root: Control) -> void:
	# Optional history panel, opened by the Log button in the top bar. It never
	# shows by itself, so the table stays clear. It holds the last ten events.
	_log_panel = _panel(Color(0.04, 0.072, 0.088, 0.93), Color(0.72, 0.55, 0.32, 0.75), 10.0, 6.0)
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_top = 0.0
	_log_panel.anchor_right = 0.0
	_log_panel.anchor_bottom = 0.0
	_log_panel.offset_left = 12.0
	_log_panel.offset_top = 178.0
	_log_panel.offset_right = 382.0
	_log_panel.offset_bottom = 178.0
	_log_panel.grow_vertical = Control.GROW_DIRECTION_END
	_log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_panel.visible = false
	root.add_child(_log_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_log_panel.add_child(box)
	box.add_child(_label("TABLE TALK  |  LAST 10 EVENTS", FS_SMALL, C_BRASS))
	_log_label = _rich_text()
	_log_label.custom_minimum_size.x = 344.0
	box.add_child(_log_label)


func _build_result_panel(root: Control) -> void:
	# Top-right, under the top strip: keeps the bottom-right free for showdown
	# verdict labels and the bottom-center free for the action panel. Shows a
	# short headline plus a small two-column table (seat / hand / result /
	# change) instead of a wall of text.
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
	box.add_theme_constant_override("separation", 5)
	_result_panel.add_child(box)
	_result_title = _label("ROUND RESULT", FS_SMALL, C_BRASS)
	_result_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_result_title)
	_result_headline = _label("", FS_SMALL, C_CREAM, true)
	_result_headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_headline.custom_minimum_size.x = 396.0
	box.add_child(_result_headline)
	_result_table = VBoxContainer.new()
	_result_table.name = "ResultTable"
	_result_table.add_theme_constant_override("separation", 4)
	box.add_child(_result_table)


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

	_prompt_label = _label("", FS_SMALL, C_BRASS, true)
	_prompt_label.name = "PromptLabel"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.custom_minimum_size.x = 560.0
	_prompt_label.visible = false
	box.add_child(_prompt_label)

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
	_apply_action_button_kinds()


func btn_outline_color() -> Color:
	return Color("1b120b")


## One color, one meaning on every action button: green = make or take a
## deal, gold = main turn action, red = give up (fold / go Out), grey = pass.
func _apply_button_kind(button: Button, kind: String) -> void:
	if button == null:
		return
	var palettes: Dictionary = {
		"green": [Color("1d4739"), Color("215140"), Color("4f9a7c"), Color("0f2a23"), Color("2a644f"), Color("2f7059"), Color("7cc7a6"), Color("143a2e"), Color("143528"), Color("173b2d"), Color("0c2019"), Color("3d7c62")],
		"gold": [Color("5c4218"), Color("684b1c"), Color("d9a94e"), Color("33230c"), Color("735520"), Color("806025"), Color("f2cf7a"), Color("3f2b10"), Color("452f10"), Color("4d3513"), Color("2a1c08"), Color("b98a3a")],
		"red": [Color("5a2820"), Color("652e25"), Color("c9705c"), Color("30140f"), Color("72342a"), Color("7d3a2f"), Color("f0a08c"), Color("3d1912"), Color("441d16"), Color("4c2119"), Color("2a110c"), Color("a85a48")],
		"grey": [Color("26343a"), Color("2b3b41"), Color("5a7a80"), Color("141d20"), Color("33454c"), Color("3a4e56"), Color("8fb3b9"), Color("1b282c"), Color("1d2b30"), Color("223238"), Color("101a1d"), Color("4d6c72")],
	}
	if not palettes.has(kind):
		return
	var p: Array = palettes[kind]
	var outline := btn_outline_color()
	button.add_theme_stylebox_override("normal", _make_stylebox(_button_texture("btn_%s_n" % kind, p[0], p[1], p[2], p[3], outline), 6, 14.0, 9.0))
	button.add_theme_stylebox_override("hover", _make_stylebox(_button_texture("btn_%s_h" % kind, p[4], p[5], p[6], p[7], outline), 6, 14.0, 9.0))
	button.add_theme_stylebox_override("pressed", _make_stylebox(_button_texture("btn_%s_p" % kind, p[8], p[9], p[10], p[11], outline), 6, 14.0, 9.0))


func _apply_action_button_kinds() -> void:
	_apply_button_kind(_btn_request, "green")
	_apply_button_kind(_btn_accept, "green")
	_apply_button_kind(_btn_take, "green")
	_apply_button_kind(_btn_challenge, "gold")
	_apply_button_kind(_btn_double, "gold")
	_apply_button_kind(_btn_next, "gold")
	_apply_button_kind(_btn_out, "red")
	_apply_button_kind(_btn_fold, "red")
	_apply_button_kind(_btn_takeover_fold, "red")
	_apply_button_kind(_btn_refuse, "grey")


func _add_action_button(text: String, callback: Callable, highlight: bool) -> Button:
	var btn := _button(text, FS_SMALL, highlight)
	btn.pressed.connect(callback)
	_buttons_row.add_child(btn)
	return btn


# ---------------------------------------------------------------------------
# Main menu (front screen with profile and character picker)
# ---------------------------------------------------------------------------

func _build_main_menu(root: Control) -> void:
	_main_menu_overlay = Control.new()
	_main_menu_overlay.name = "MainMenuOverlay"
	_main_menu_overlay.theme = _theme
	_main_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_main_menu_overlay.visible = false
	root.add_child(_main_menu_overlay)

	# Light dim only: the selected map and the chosen character stay visible in
	# the 3D scene on the right side of the screen.
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.055, 0.36)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu_overlay.add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_bottom", 16)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu_overlay.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	var panel := _panel(Color(0.035, 0.065, 0.08, 0.95), C_BRASS, 26.0, 14.0)
	panel.name = "MainMenuPanel"
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.custom_minimum_size.x = 704.0
	row.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	panel.add_child(box)

	# Big game title with a drop shadow and a thin brass rule under it.
	var title := _label("DEALER'S CALL", FS_BIG, C_BRASS, true)
	title.name = "GameTitle"
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var subtitle := _label("NERVE  *  CARDS  *  MONEY", FS_SMALL, C_MUTED)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	box.add_child(_menu_divider())

	# Player name.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	box.add_child(name_row)
	var name_label := _label("YOUR NAME", FS_SMALL, C_CREAM)
	name_label.custom_minimum_size.x = 130.0
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.max_length = 14
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = _player_name
	_name_edit.custom_minimum_size.x = 300.0
	_name_edit.caret_blink = true
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.text_submitted.connect(_on_name_submitted)
	name_row.add_child(_name_edit)

	# Character picker.
	box.add_child(_label("CHOOSE YOUR CHARACTER", FS_SMALL, C_BRASS))
	_char_grid = GridContainer.new()
	_char_grid.name = "CharacterGrid"
	_char_grid.columns = 4
	_char_grid.add_theme_constant_override("h_separation", 6)
	_char_grid.add_theme_constant_override("v_separation", 6)
	box.add_child(_char_grid)
	_char_buttons.clear()
	for info in GameController.BOT_ROSTER:
		if not bool(info.get("in_menu", true)):
			continue
		var char_id: String = str(info["id"])
		var btn := _button(str(info["name"]), FS_SMALL, true)
		btn.name = "Character_%s" % char_id
		btn.custom_minimum_size.x = 148.0
		btn.icon = _portrait_texture(info, char_id)
		btn.add_theme_constant_override("icon_max_width", 26)
		btn.add_theme_constant_override("h_separation", 6)
		btn.pressed.connect(_on_character_pressed.bind(char_id))
		_char_grid.add_child(btn)
		_char_buttons[char_id] = btn

	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 8)
	box.add_child(preview_row)
	var swatch_frame := _flat_plate(Color("0a1418"), C_BORDER, 3.0, 3.0)
	preview_row.add_child(swatch_frame)
	_char_swatch = ColorRect.new()
	_char_swatch.name = "CharacterSwatch"
	_char_swatch.custom_minimum_size = Vector2(22.0, 22.0)
	_char_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch_frame.add_child(_char_swatch)
	_char_preview = _label("", FS_SMALL, C_CREAM)
	_char_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_char_preview.custom_minimum_size.x = 560.0
	preview_row.add_child(_char_preview)

	box.add_child(_menu_divider())

	# Match setup: location (swaps the 3D scene behind the menu) and table size.
	box.add_child(_label("MATCH SETUP  |  LOCATION", FS_SMALL, C_BRASS))
	var map_row := HBoxContainer.new()
	map_row.name = "MapRow"
	map_row.add_theme_constant_override("separation", 6)
	box.add_child(map_row)
	_map_buttons.clear()
	for map_key in MAP_ORDER:
		var map_btn := _button(str(MAP_INFO[map_key]["name"]), FS_SMALL, true)
		map_btn.name = "Map_%s" % map_key
		map_btn.custom_minimum_size.x = 200.0
		map_btn.pressed.connect(_on_map_pressed.bind(map_key))
		map_row.add_child(map_btn)
		_map_buttons[map_key] = map_btn
	_map_preview_label = _label("", FS_SMALL, C_MUTED)
	_map_preview_label.name = "MapBlurb"
	_map_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_preview_label.custom_minimum_size.x = 640.0
	box.add_child(_map_preview_label)

	# Winning prize: the bankroll a round winner needs to take the match.
	var prize_row := HBoxContainer.new()
	prize_row.name = "PrizeRow"
	prize_row.add_theme_constant_override("separation", 10)
	box.add_child(prize_row)
	var prize_label := _label("Winning prize", FS_SMALL, C_CREAM)
	prize_label.custom_minimum_size.x = 130.0
	prize_row.add_child(prize_label)
	_prize_option = OptionButton.new()
	_prize_option.name = "PrizeOption"
	for amount in PRIZE_CHOICES:
		_prize_option.add_item("$%s" % GameController.format_money(amount), amount)
	_prize_option.select(2)
	_prize_option.custom_minimum_size.x = 200.0
	_prize_option.item_selected.connect(_on_prize_selected)
	prize_row.add_child(_prize_option)

	box.add_child(_menu_divider())

	# Play row: table size + Play.
	var play_row := HBoxContainer.new()
	play_row.alignment = BoxContainer.ALIGNMENT_CENTER
	play_row.add_theme_constant_override("separation", 10)
	box.add_child(play_row)
	var seats_label := _label("Table size", FS_SMALL, C_CREAM)
	seats_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	play_row.add_child(seats_label)
	_main_seat_option = OptionButton.new()
	_main_seat_option.name = "SeatOption"
	for count in range(GameController.MIN_SEATS, GameController.MAX_SEATS + 1):
		_main_seat_option.add_item("%d players" % count, count)
	_main_seat_option.select(1)
	_main_seat_option.custom_minimum_size.x = 168.0
	play_row.add_child(_main_seat_option)
	var play_btn := _button("Play", FS_BIG, false)
	play_btn.name = "PlayButton"
	play_btn.pressed.connect(_on_play_pressed)
	play_row.add_child(play_btn)

	var extra_row := HBoxContainer.new()
	extra_row.alignment = BoxContainer.ALIGNMENT_CENTER
	extra_row.add_theme_constant_override("separation", 10)
	box.add_child(extra_row)
	var online_btn := _button("Play Online", FS_SMALL, true)
	online_btn.name = "PlayOnlineButton"
	online_btn.pressed.connect(_on_play_online_pressed)
	extra_row.add_child(online_btn)
	var how_btn := _button("How to Play", FS_SMALL, true)
	how_btn.name = "MainHowToPlayButton"
	how_btn.pressed.connect(_on_help_pressed)
	extra_row.add_child(how_btn)
	var options_btn := _button("Options", FS_SMALL, true)
	options_btn.name = "MainOptionsButton"
	options_btn.pressed.connect(_on_main_options_pressed)
	extra_row.add_child(options_btn)
	var quit_btn := _button("Quit", FS_SMALL, true)
	quit_btn.name = "QuitButton"
	quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	extra_row.add_child(quit_btn)

	_refresh_character_ui()


func _menu_divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Color(0.72, 0.55, 0.32, 0.45)
	divider.custom_minimum_size = Vector2(0.0, 2.0)
	return divider


## ---------------------------------------------------------------------------
## Online lobby
## ---------------------------------------------------------------------------

func _build_online_lobby(root: Control) -> void:
	_online_overlay = Control.new()
	_online_overlay.name = "OnlineLobbyOverlay"
	_online_overlay.theme = _theme
	_online_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_online_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_online_overlay.visible = false
	root.add_child(_online_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.055, 0.64)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_online_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_online_overlay.add_child(center)

	var panel := _panel(Color(0.035, 0.065, 0.08, 0.97), C_BRASS, 26.0, 16.0)
	panel.name = "OnlineLobbyPanel"
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size.x = 620.0
	panel.add_child(box)

	var title := _label("PLAY ONLINE", FS_BIG, C_BRASS, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := _label("Create a room and share the code. Friends type the code to join. Empty seats are bots.", FS_SMALL, C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	box.add_child(_menu_divider())

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 8)
	code_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(code_row)
	_online_code_edit = LineEdit.new()
	_online_code_edit.name = "RoomCodeEdit"
	_online_code_edit.max_length = 6
	_online_code_edit.placeholder_text = "ROOM CODE"
	_online_code_edit.custom_minimum_size.x = 180.0
	_online_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_row.add_child(_online_code_edit)
	_online_create_btn = _button("Create Room", FS_SMALL, true)
	_online_create_btn.name = "CreateRoomButton"
	_online_create_btn.pressed.connect(_on_online_create_pressed)
	code_row.add_child(_online_create_btn)
	_online_join_btn = _button("Join Room", FS_SMALL, true)
	_online_join_btn.name = "JoinRoomButton"
	_online_join_btn.pressed.connect(_on_online_join_pressed)
	code_row.add_child(_online_join_btn)

	_online_room_label = _label("", FS_BIG, C_BRASS, true)
	_online_room_label.name = "RoomCodeLabel"
	_online_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_online_room_label)

	_online_status_label = _label("", FS_SMALL, C_CREAM)
	_online_status_label.name = "OnlineStatusLabel"
	_online_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_online_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_online_status_label)

	_online_players_label = _label("", FS_SMALL, C_CREAM)
	_online_players_label.name = "LobbyPlayersLabel"
	_online_players_label.custom_minimum_size.x = 560.0
	_online_players_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_online_players_label)

	var button_row := HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 10)
	box.add_child(button_row)
	_online_start_btn = _button("Start Match", FS_BIG, false)
	_online_start_btn.name = "StartOnlineMatchButton"
	_online_start_btn.pressed.connect(_on_online_start_pressed)
	button_row.add_child(_online_start_btn)
	_online_leave_btn = _button("Leave Room", FS_SMALL, true)
	_online_leave_btn.name = "LeaveOnlineButton"
	_online_leave_btn.pressed.connect(_on_online_leave_pressed)
	button_row.add_child(_online_leave_btn)


func open_online_lobby(message: String = "") -> void:
	if _online_overlay == null:
		return
	_online_overlay.visible = true
	_online_code_edit.text = ""
	_online_code_edit.visible = true
	_online_create_btn.visible = true
	_online_join_btn.visible = true
	_online_room_label.text = ""
	_online_players_label.text = ""
	_online_start_btn.visible = false
	_online_status_label.text = message if message != "" else "Create a new room, or type a room code and join."


func close_online_lobby() -> void:
	if _online_overlay != null:
		_online_overlay.visible = false


func is_online_lobby_open() -> bool:
	return _online_overlay != null and _online_overlay.visible


func update_online_lobby(info: Dictionary) -> void:
	if _online_overlay == null:
		return
	if bool(info.get("started", false)):
		_online_overlay.visible = false
		return
	_online_overlay.visible = true
	var role: String = str(info.get("role", ""))
	var players: Array = info.get("players", [])
	_online_code_edit.visible = false
	_online_create_btn.visible = false
	_online_join_btn.visible = false
	_online_room_label.text = "ROOM CODE:  %s" % str(info.get("code", ""))
	var lines: Array[String] = []
	for p_variant in players:
		var p: Dictionary = p_variant
		var label: String = str(p.get("name", "Player"))
		if bool(p.get("host", false)):
			label += "  (host)"
		elif not bool(p.get("connected", true)):
			label += "  (bot now)"
		lines.append("-  " + label)
	if lines.is_empty():
		_online_players_label.text = ""
	else:
		_online_players_label.text = "PLAYERS IN THE ROOM\n" + "\n".join(lines)
	_online_status_label.text = str(info.get("status", ""))
	_online_start_btn.visible = role == "host" and not bool(info.get("started", false))
	_online_start_btn.disabled = not bool(info.get("can_start", false))


func enter_online_game_view() -> void:
	close_online_lobby()
	_set_main_menu_visible(false)


func _on_play_online_pressed() -> void:
	if _name_edit != null:
		_on_name_submitted(_name_edit.text)
		_name_edit.release_focus()
	open_online_lobby()


func _on_online_create_pressed() -> void:
	if _name_edit != null:
		_on_name_submitted(_name_edit.text)
		_name_edit.release_focus()
	_online_status_label.text = "Creating room..."
	online_create_requested.emit(get_profile())


func _on_online_join_pressed() -> void:
	if _name_edit != null:
		_on_name_submitted(_name_edit.text)
		_name_edit.release_focus()
	var room_code: String = _online_code_edit.text.strip_edges().to_upper()
	if room_code.length() < 4:
		_online_status_label.text = "Type the room code first (for example ABCDE)."
		return
	_online_status_label.text = "Connecting to room %s..." % room_code
	online_join_requested.emit(room_code, get_profile())


func _on_online_start_pressed() -> void:
	online_start_requested.emit()


func _on_online_leave_pressed() -> void:
	online_leave_requested.emit()


func _on_map_pressed(map_id: String) -> void:
	if not MAP_INFO.has(map_id):
		return
	_map_id = map_id
	_refresh_map_ui()
	map_changed.emit(_map_id)


func _refresh_map_ui() -> void:
	for map_key in _map_buttons.keys():
		var btn: Button = _map_buttons[map_key]
		var selected: bool = str(map_key) == _map_id
		var map_name: String = str(MAP_INFO[str(map_key)]["name"])
		btn.text = ("> %s <" % map_name) if selected else map_name
		btn.add_theme_color_override("font_color", C_BRASS if selected else C_CREAM)
		btn.add_theme_color_override("font_hover_color", Color("fff6dc"))
		btn.add_theme_color_override("font_pressed_color", C_BRASS)
	if _map_preview_label != null:
		var info: Dictionary = MAP_INFO.get(_map_id, MAP_INFO["terrace"])
		_map_preview_label.text = "%s — %s" % [str(info["name"]).to_upper(), str(info["blurb"])]


func _refresh_character_ui() -> void:
	_refresh_map_ui()
	var info: Dictionary = GameController.character_info_or_default(_player_character)
	for char_id in _char_buttons.keys():
		var btn: Button = _char_buttons[char_id]
		var selected: bool = str(char_id) == _player_character
		var char_name: String = str(GameController.character_info_or_default(str(char_id))["name"])
		btn.text = ("> %s <" % char_name) if selected else char_name
		btn.add_theme_color_override("font_color", C_BRASS if selected else C_CREAM)
		btn.add_theme_color_override("font_hover_color", Color("fff6dc"))
		btn.add_theme_color_override("font_pressed_color", C_BRASS)
	if _char_swatch != null:
		_char_swatch.color = Color(str(info["accent"]))
	if _char_preview != null:
		_char_preview.text = "%s — %s" % [str(info["name"]).to_upper(), str(info["blurb"])]


func _on_character_pressed(char_id: String) -> void:
	_player_character = char_id
	_refresh_character_ui()
	if is_main_menu_open():
		character_preview_requested.emit(_player_character)


func _on_name_changed(new_text: String) -> void:
	_player_name = new_text


func _on_name_submitted(new_text: String) -> void:
	_player_name = new_text.strip_edges()
	if _player_name == "":
		_player_name = "Player"
	if _name_edit != null:
		_name_edit.text = _player_name
		_name_edit.release_focus()


func _on_play_pressed() -> void:
	# Typed name counts even without pressing Enter first.
	if _name_edit != null:
		_on_name_submitted(_name_edit.text)
		_name_edit.release_focus()
	var profile: Dictionary = get_profile()
	_set_main_menu_visible(false)
	start_game_requested.emit(profile)


func _on_main_options_pressed() -> void:
	if is_menu_open():
		_set_menu_visible(false)
	else:
		_set_menu_visible(true)


func _on_help_pressed() -> void:
	if _help_overlay != null:
		_help_overlay.visible = true
	refresh()


func _on_close_help_pressed() -> void:
	if _help_overlay != null:
		_help_overlay.visible = false
	refresh()


func show_main_menu() -> void:
	_set_main_menu_visible(true)


func _set_main_menu_visible(show_menu: bool) -> void:
	if show_menu and _help_overlay != null:
		_help_overlay.visible = false
	if show_menu and _win_overlay != null:
		_win_overlay.visible = false
	if show_menu and _online_overlay != null:
		_online_overlay.visible = false
	_main_menu_overlay.visible = show_menu
	if _gameplay_root != null:
		_gameplay_root.visible = not show_menu
	if _world_markers_root != null and show_menu:
		_world_markers_root.visible = false
	if _delta_timer != null and show_menu:
		_delta_timer.stop()
	if show_menu:
		if is_menu_open():
			_set_menu_visible(false)
		if _name_edit != null and _player_name != "":
			_name_edit.text = _player_name
		_refresh_character_ui()
	_update_reticle_and_hint()
	refresh()


## What the main menu's Play button sends: clean name and chosen character.
func get_profile() -> Dictionary:
	var clean_name: String = _player_name.strip_edges()
	if clean_name == "":
		clean_name = "Player"
	var seats: int = 4
	if _main_seat_option != null:
		seats = _main_seat_option.get_selected_id()
	return {"name": clean_name, "character": _player_character, "seats": seats, "map": _map_id, "win_target": _win_target}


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
	var main_menu_btn := _button("Main Menu", FS_SMALL)
	main_menu_btn.name = "LeaveToMainMenuButton"
	main_menu_btn.pressed.connect(_on_leave_to_main_menu_pressed)
	match_row.add_child(main_menu_btn)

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

	var room_row := HBoxContainer.new()
	room_row.add_theme_constant_override("separation", 10)
	box.add_child(room_row)
	var room_label := _label("Room sound (ambience + music)", FS_SMALL, C_CREAM)
	room_label.custom_minimum_size.x = 220.0
	room_row.add_child(room_label)
	_room_slider = HSlider.new()
	_room_slider.min_value = 0.0
	_room_slider.max_value = 1.0
	_room_slider.step = 0.05
	_room_slider.value = 0.6
	_room_slider.custom_minimum_size.x = 300.0
	_room_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_room_slider.value_changed.connect(_on_setting_changed)
	room_row.add_child(_room_slider)

	var quality_row := HBoxContainer.new()
	quality_row.add_theme_constant_override("separation", 10)
	box.add_child(quality_row)
	var quality_label := _label("Graphics quality", FS_SMALL, C_CREAM)
	quality_label.custom_minimum_size.x = 220.0
	quality_row.add_child(quality_label)
	_quality_option = OptionButton.new()
	_quality_option.name = "QualityOption"
	for item in [["Auto", "auto"], ["Low (faster)", "low"], ["High", "high"]]:
		_quality_option.add_item(str(item[0]))
		_quality_option.set_item_metadata(_quality_option.item_count - 1, str(item[1]))
	_quality_option.select(0)
	_quality_option.custom_minimum_size.x = 168.0
	_quality_option.item_selected.connect(_on_quality_selected)
	quality_row.add_child(_quality_option)

	var scale_row := HBoxContainer.new()
	scale_row.add_theme_constant_override("separation", 10)
	box.add_child(scale_row)
	var scale_label := _label("HUD size", FS_SMALL, C_CREAM)
	scale_label.custom_minimum_size.x = 220.0
	scale_row.add_child(scale_label)
	_hud_scale_option = OptionButton.new()
	_hud_scale_option.name = "HudScaleOption"
	for item in [["100%", 100], ["125%", 125], ["150%", 150]]:
		_hud_scale_option.add_item(str(item[0]), int(item[1]))
	_hud_scale_option.select(0)
	_hud_scale_option.custom_minimum_size.x = 168.0
	_hud_scale_option.item_selected.connect(_on_hud_scale_selected)
	scale_row.add_child(_hud_scale_option)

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

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_END
	close_row.add_theme_constant_override("separation", 10)
	box.add_child(close_row)
	var help_btn := _button("How to Play", FS_SMALL, true)
	help_btn.name = "MenuHelpButton"
	help_btn.pressed.connect(_on_help_pressed)
	close_row.add_child(help_btn)
	var close_btn := _button("Close Menu", FS_SMALL)
	close_btn.pressed.connect(_toggle_menu)
	close_row.add_child(close_btn)


## Separate How to Play page: four short steps, the hand order and the keys.
func _build_help(root: Control) -> void:
	_help_overlay = Control.new()
	_help_overlay.name = "HelpOverlay"
	_help_overlay.theme = _theme
	_help_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_overlay.visible = false
	root.add_child(_help_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.035, 0.05, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(center)

	var panel := _panel(C_PANEL, C_BRASS, 24.0, 16.0)
	panel.name = "HelpPanel"
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 9)
	panel.add_child(box)
	var title := _label("HOW TO PLAY", FS_BIG, C_BRASS, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var steps: Array[String] = [
		"1.  Read your hand. Each player gets 4 cards. Ace beats King, King beats Queen, Queen beats Joker, Joker beats 10.",
		"2.  Dealer's call. The dealer doubles their money, or goes Out and passes the dealer role.",
		"3.  Ask, challenge, or fold. Ask the dealer to pay you to fold (3 requests per round). Or challenge the dealer's hand. Or fold.",
		"4.  Showdown. Winners double. Losers halve. First to the winning prize and a round win takes the match.",
	]
	for step_text in steps:
		var step_lbl := _label(step_text, FS_SMALL, C_CREAM)
		step_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		step_lbl.custom_minimum_size.x = 860.0
		box.add_child(step_lbl)

	box.add_child(_menu_divider())
	var hands_lbl := _label("HAND RANKS, BEST TO WORST", FS_SMALL, C_BRASS)
	box.add_child(hands_lbl)
	var ranks_lbl := _label("Four of a Kind  >  Three of a Kind  >  Two Pairs  >  One Pair  >  High Card", FS_SMALL, C_CREAM)
	box.add_child(ranks_lbl)
	var cards_lbl := _label("CARD RANKS, BEST TO WORST", FS_SMALL, C_BRASS)
	box.add_child(cards_lbl)
	box.add_child(_label("Ace  >  King  >  Queen  >  Joker  >  10", FS_SMALL, C_CREAM))

	box.add_child(_menu_divider())
	var keys_lbl := _label("Keys on a computer: D Double | O Out | T Take Dealer | A Request | C Challenge | F Fold | Y Accept | N Refuse | Enter Next. Esc looks around or frees the cursor.", FS_SMALL, C_MUTED)
	keys_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys_lbl.custom_minimum_size.x = 860.0
	box.add_child(keys_lbl)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(close_row)
	var close_help := _button("Close", FS_SMALL, false)
	close_help.name = "CloseHelpButton"
	close_help.pressed.connect(_on_close_help_pressed)
	close_row.add_child(close_help)


# ---------------------------------------------------------------------------
# Win screen (shown when a seat takes the match)
# ---------------------------------------------------------------------------

func _build_win_screen(root: Control) -> void:
	_win_overlay = Control.new()
	_win_overlay.name = "WinOverlay"
	_win_overlay.theme = _theme
	_win_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_win_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_win_overlay.visible = false
	root.add_child(_win_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.035, 0.05, 0.66)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win_overlay.add_child(center)

	var panel := _panel(C_PANEL, C_BRASS, 28.0, 20.0)
	panel.name = "WinPanel"
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var kicker := _label("MATCH OVER", FS_SMALL, C_MUTED)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(kicker)
	_win_title = _label("", FS_BIG, C_BRASS, true)
	_win_title.name = "WinTitle"
	_win_title.add_theme_font_size_override("font_size", 44)
	_win_title.add_theme_constant_override("shadow_offset_x", 3)
	_win_title.add_theme_constant_override("shadow_offset_y", 3)
	_win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_win_title.custom_minimum_size.x = 520.0
	box.add_child(_win_title)
	_win_prize_label = _label("", FS_BIG, C_CREAM, true)
	_win_prize_label.name = "WinPrize"
	_win_prize_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_win_prize_label)
	_win_detail_label = _label("", FS_SMALL, C_CREAM)
	_win_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_win_detail_label.custom_minimum_size.x = 520.0
	box.add_child(_win_detail_label)
	box.add_child(_menu_divider())
	_win_rows = VBoxContainer.new()
	_win_rows.name = "WinRows"
	_win_rows.add_theme_constant_override("separation", 5)
	_win_rows.custom_minimum_size.x = 520.0
	box.add_child(_win_rows)
	box.add_child(_menu_divider())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	box.add_child(btn_row)
	var again_btn := _button("Play Again (Enter)", FS_SMALL, false)
	again_btn.name = "WinAgainButton"
	again_btn.pressed.connect(_on_win_again_pressed)
	btn_row.add_child(again_btn)
	var menu_btn := _button("Main Menu", FS_SMALL, true)
	menu_btn.name = "WinMenuButton"
	menu_btn.pressed.connect(_on_win_menu_pressed)
	btn_row.add_child(menu_btn)


## Shows the win screen when a seat has taken the match and the showdown
## reveal is finished. Hidden in the main menu, with the menu open, or while
## the How to Play page or a deal animation owns the screen.
func _refresh_win_screen(c: GameController) -> void:
	if _win_overlay == null or _win_title == null:
		return
	var show_win: bool = c != null and c.phase == GameController.PHASE_GAME_OVER and c.match_winner >= 0 and c.match_winner < c.players.size() and not _busy and not is_main_menu_open() and not is_menu_open() and not (_help_overlay != null and _help_overlay.visible)
	if not show_win:
		_win_overlay.visible = false
		return
	_win_overlay.visible = true
	var winner_index: int = c.match_winner
	var winner: GameController.Seat = c.players[winner_index]
	var human_won: bool = winner.human
	_win_title.text = "YOU WIN!" if human_won else "%s WINS!" % winner.name.to_upper()
	_win_title.add_theme_color_override("font_color", C_BRASS if human_won else winner.accent.lightened(0.35))
	_win_prize_label.text = "PRIZE  $%s" % GameController.format_money(c.win_target)
	_win_detail_label.text = "Final bankroll: $%s" % GameController.format_money(winner.bankroll)

	for child in _win_rows.get_children():
		_win_rows.remove_child(child)
		child.queue_free()
	var order: Array[int] = []
	for i in range(c.players.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return c.players[a].bankroll > c.players[b].bankroll)
	for idx in order:
		var seat: GameController.Seat = c.players[idx]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_text: String = seat.name
		if seat.human and seat.name.strip_edges().to_upper() != "YOU":
			name_text += " (YOU)"
		var name_lbl := _label(name_text, FS_SMALL, seat.accent.lightened(0.40) if idx == winner_index else C_CREAM)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_lbl)
		var money_lbl := _label("$%s" % GameController.format_money(seat.bankroll), FS_SMALL, C_BRASS if idx == winner_index else C_CREAM, true)
		row.add_child(money_lbl)
		if idx == winner_index:
			row.add_child(_label("WINNER", FS_SMALL, C_BRASS, true))
		_win_rows.add_child(row)


## Plain text of the win screen (title, prize, detail and every standings row).
## Used by tests and accessible tools.
func win_text() -> String:
	var parts: Array[String] = []
	if _win_title != null and _win_title.text != "":
		parts.append(_win_title.text)
	if _win_prize_label != null and _win_prize_label.text != "":
		parts.append(_win_prize_label.text)
	if _win_detail_label != null and _win_detail_label.text != "":
		parts.append(_win_detail_label.text)
	if _win_rows != null:
		for row in _win_rows.get_children():
			_collect_label_text(row, parts)
	return " ".join(parts)


func _on_win_again_pressed() -> void:
	if _controller == null or _controller.phase != GameController.PHASE_GAME_OVER:
		return
	_controller.start_next_round()


func _on_win_menu_pressed() -> void:
	if _win_overlay != null:
		_win_overlay.visible = false
	leave_to_menu_requested.emit()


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
	if _phase_badge != null:
		_phase_badge.text = _phase_callout(c)
	_status_label.text = _busy_message if (_busy and _busy_message != "") else c.status_text
	_update_match_point(c)
	_update_step_tracker(c)
	_rebuild_chips()
	_rebuild_log()
	_rebuild_result()
	_refresh_actions()
	_refresh_win_screen(c)
	_relayout_top_row()


## Four-step tracker: DEAL > DEALER > DEALS > SHOWDOWN. The current step is
## gold, the others are muted.
func _update_step_tracker(c: GameController) -> void:
	if _step_labels.is_empty() or c == null:
		return
	var current: String = "deal"
	if _busy and _cinematic_mode:
		current = "showdown"
	elif _busy:
		current = "deal"
	else:
		match c.phase:
			GameController.PHASE_DEALER_CHOICE, GameController.PHASE_TAKEOVER:
				current = "dealer"
			GameController.PHASE_OFFERS, GameController.PHASE_OFFER_RESPONSE:
				current = "deals"
			GameController.PHASE_CHALLENGE_DECISION, GameController.PHASE_ROUND_END, GameController.PHASE_GAME_OVER:
				current = "showdown"
			_:
				current = "deal"
	for key in _step_labels.keys():
		var lbl: Label = _step_labels[key]
		var active: bool = str(key) == current
		lbl.add_theme_color_override("font_color", C_BRASS if active else C_MUTED)
		lbl.add_theme_color_override("font_shadow_color", C_SHADOW if active else Color(0, 0, 0, 0))


func _toggle_log() -> void:
	_log_open = not _log_open
	_rebuild_log()


## Banner under the status line: one more win (a double) would reach the
## match target for any active seat. Hidden while dealing or in the showdown.
func _update_match_point(c: GameController) -> void:
	if _match_point_label == null:
		return
	var names: Array[String] = []
	if c != null and not _busy and not _cinematic_mode:
		for seat in c.players:
			if not seat.eliminated and GameRules.at_match_point(seat.bankroll, c.win_target):
				names.append(seat.name)
	if names.is_empty():
		_match_point_label.visible = false
		_match_point_label.text = ""
		return
	_match_point_label.text = "MATCH POINT — %s: one win takes the match!" % ", ".join(names)
	_match_point_label.visible = true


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

		var border: Color = Color(0.72, 0.55, 0.32, 0.40)
		var border_width: int = 1
		if is_acting:
			border = seat.accent.lightened(0.30)
			border_width = 4
		elif is_dealer:
			border = C_BRASS
			border_width = 2
		var bg: Color = Color(0.05, 0.095, 0.11, 0.94)
		if i == GameController.HUMAN_INDEX:
			bg = Color(0.07, 0.135, 0.155, 0.96)
		if is_acting:
			bg = bg.lightened(0.07)
		if seat.eliminated:
			bg = Color(0.045, 0.055, 0.06, 0.9)

		var chip := PanelContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_stylebox_override("panel", _make_style(bg, border, border_width, 0, 8.0, 3.0))
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chips_row.add_child(chip)

		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", -3)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(box)

		# Row 1: name (with a YOU mark) on the left, one short state tag on the right.
		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 4)
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top_row)
		var name_text: String = seat.name
		if seat.human and seat.name.strip_edges().to_upper() != "YOU":
			name_text += " (YOU)"
		var name_color: Color = C_MUTED if seat.eliminated else seat.accent.lightened(0.40)
		var name_lbl := _label(name_text, FS_SMALL, name_color)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		top_row.add_child(name_lbl)
		var tag_text: String = ""
		var tag_color: Color = C_MUTED
		if seat.eliminated:
			tag_text = "OUT"
			tag_color = C_BAD
		elif seat.folded:
			tag_text = "FOLDED"
		elif is_acting:
			tag_text = "YOUR TURN" if i == GameController.HUMAN_INDEX else "TURN"
			tag_color = C_BRASS if i == GameController.HUMAN_INDEX else seat.accent.lightened(0.35)
		elif is_dealer:
			tag_text = "DEALER"
			tag_color = C_BRASS
		if tag_text != "":
			top_row.add_child(_label(tag_text, FS_SMALL, tag_color, true))

		# Row 2: money on the left, this round's change on the right.
		var bottom_row := HBoxContainer.new()
		bottom_row.add_theme_constant_override("separation", 4)
		bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(bottom_row)
		var money_color: Color = C_BRASS if not seat.eliminated else C_MUTED
		if active_delta > 0:
			money_color = C_GOOD
		elif active_delta < 0:
			money_color = C_BAD
		var money_lbl := _label("$%s" % GameController.format_money(seat.bankroll), FS_SMALL, money_color, true)
		money_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bottom_row.add_child(money_lbl)
		if active_delta != 0:
			var prefix: String = "+" if active_delta > 0 else "-"
			bottom_row.add_child(_label("%s$%s" % [prefix, GameController.format_money(absi(active_delta))], FS_SMALL, C_GOOD if active_delta > 0 else C_BAD))


func _esc(text: String) -> String:
	return text.replace("[", "[lb]")


func _rebuild_log() -> void:
	var c: GameController = _controller
	if c == null or c.event_log.is_empty():
		_log_label.text = ""
		_log_panel.visible = false
		return
	var lines: Array[String] = []
	var start: int = maxi(0, c.event_log.size() - 10)
	for i in range(start, c.event_log.size()):
		var text: String = _esc(c.event_log[i])
		if i == c.event_log.size() - 1:
			lines.append("[color=#f4ead4]%s[/color]" % text)
		else:
			lines.append("[color=#8ea3a6]%s[/color]" % text)
	_log_label.text = "\n".join(lines)
	# The log is opened on demand from the top bar; it never covers the table
	# by itself and hides during the showdown view.
	_log_panel.visible = _log_open and not _cinematic_mode and not is_main_menu_open() and not is_menu_open()
	if _log_button != null:
		_log_button.text = "Hide Log" if _log_open else "Log"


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
	var body_width: float = 200.0 if _cinematic_mode else 396.0
	if _cinematic_mode:
		_result_panel.offset_left = -276.0
		_result_panel.offset_top = 158.0
	else:
		_result_panel.offset_left = -452.0
		_result_panel.offset_top = 184.0
	if _result_headline != null:
		_result_headline.custom_minimum_size.x = body_width
	if _result_table != null:
		_result_table.custom_minimum_size.x = body_width
	_result_panel.offset_right = -14.0


func _clear_result_table() -> void:
	for child in _result_table.get_children():
		_result_table.remove_child(child)
		child.queue_free()


func _result_seat_color(c: GameController, player_name: String) -> Color:
	for seat in c.players:
		if seat.name == player_name:
			return seat.accent.lightened(0.35)
	return C_CREAM


## One row of the result table, three short lines so it fits the narrow
## right-hand column: 1) name + word badge, 2) hand name, 3) dealer tag +
## money change. Badges use words and color, never color alone.
func _result_add_row(c: GameController, player_name: String, hand_text: String, badge: String, badge_color: Color, change_text: String, change_color: Color, tag: String = "") -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", -3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result_table.add_child(row)
	# Line 1: name on the left, result badge on the right.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_row)
	var name_lbl := _label(player_name, FS_SMALL, _result_seat_color(c, player_name), true)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_row.add_child(name_lbl)
	name_row.add_child(_label(badge, FS_SMALL, badge_color, true))
	# Line 2: the revealed hand.
	row.add_child(_label(hand_text, FS_SMALL, C_MUTED))
	# Line 3: optional DEALER tag on the left, money change on the right.
	var change_row := HBoxContainer.new()
	change_row.add_theme_constant_override("separation", 6)
	change_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(change_row)
	if tag != "":
		change_row.add_child(_label(tag, FS_SMALL, C_BRASS))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	change_row.add_child(spacer)
	change_row.add_child(_label(change_text, FS_SMALL, change_color))


func _signed_money(delta: int) -> String:
	if delta > 0:
		return "+$%s" % GameController.format_money(delta)
	if delta < 0:
		return "-$%s" % GameController.format_money(absi(delta))
	return "$0"


func _rebuild_result() -> void:
	var c: GameController = _controller
	_apply_result_panel_layout()
	_clear_result_table()
	if _busy or c == null or c.last_showdown.is_empty():
		_result_panel.visible = false
		return
	if c.phase != GameController.PHASE_ROUND_END and c.phase != GameController.PHASE_GAME_OVER:
		_result_panel.visible = false
		return
	_result_panel.visible = true
	var result: Dictionary = c.last_showdown
	if c.phase == GameController.PHASE_GAME_OVER and c.match_winner >= 0:
		if c.players[c.match_winner].human:
			_result_title.text = "MATCH OVER — YOU WIN"
		else:
			_result_title.text = "MATCH OVER — %s WINS" % c.players[c.match_winner].name.to_upper()
	else:
		_result_title.text = "ROUND %d RESULT" % c.round_number

	var dealer_name: String = str(result.get("dealer_name", ""))
	var dealer_hand: Array = result.get("dealer_hand", [])
	var dealer_before: int = int(result.get("dealer_bankroll_before", 0))
	var dealer_after: int = int(result.get("dealer_bankroll_after", 0))
	var outcome: String = str(result.get("outcome", ""))
	if dealer_hand.size() == GameRules.CARDS_PER_HAND:
		var dealer_delta: int = dealer_after - dealer_before
		var dealer_badge: String = "TIE"
		var dealer_color: Color = C_MUTED
		if dealer_delta > 0:
			dealer_badge = "WIN"
			dealer_color = C_GOOD
		elif dealer_delta < 0:
			dealer_badge = "LOSE"
			dealer_color = C_BAD
		_result_add_row(c, dealer_name, _describe(dealer_hand), dealer_badge, dealer_color, _signed_money(dealer_delta), dealer_color, "DEALER")

	var entries: Array = result.get("entries", [])
	if entries.is_empty():
		_result_table.add_child(_label("No challengers were revealed.", FS_SMALL, C_MUTED))
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		var result_code: String = str(entry.get("result", "tie"))
		var badge: String = "TIE"
		var badge_color: Color = C_MUTED
		if result_code == "win":
			badge = "WIN"
			badge_color = C_GOOD
		elif result_code == "lose":
			badge = "LOSE"
			badge_color = C_BAD
		var hand_cards: Array = entry.get("hand", [])
		var delta: int = int(entry.get("new_bankroll", 0)) - int(entry.get("old_bankroll", 0))
		_result_add_row(c, str(entry.get("name", "")), _describe(hand_cards), badge, badge_color, _signed_money(delta), badge_color if delta != 0 else C_MUTED)

	_result_headline.text = _outcome_text(c, result, outcome)
	var eliminated: Array = result.get("eliminated", [])
	if not eliminated.is_empty():
		var names: Array[String] = []
		for idx_variant in eliminated:
			var idx: int = int(idx_variant)
			if idx >= 0 and idx < c.players.size():
				names.append(c.players[idx].name)
		if not names.is_empty():
			_result_table.add_child(_label("Out of the match: %s" % ", ".join(names), FS_SMALL, C_BAD))


## Plain text of the result panel (headline plus every label in the table).
## Used by tests and accessible tools.
func result_text() -> String:
	var parts: Array[String] = []
	if _result_headline != null and _result_headline.text != "":
		parts.append(_result_headline.text)
	for row in _result_table.get_children():
		_collect_label_text(row, parts)
	return " ".join(parts)


func _collect_label_text(node: Node, parts: Array[String]) -> void:
	if node is Label:
		parts.append((node as Label).text)
	for child in node.get_children():
		_collect_label_text(child, parts)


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
		var requests_left: int = c.deal_requests_remaining(GameController.HUMAN_INDEX)
		if c.phase == GameController.PHASE_CHALLENGE_DECISION:
			_btn_request.text = "Change Request (A)"
			_offer_hint.text = "Change request (%d left, max $%s)" % [requests_left, GameController.format_money(max_offer)]
		else:
			_btn_request.text = "Request Deal (A)"
			_offer_hint.text = "Ask dealer to pay (max $%s, %d requests)" % [GameController.format_money(max_offer), requests_left]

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

	# One plain question line above the buttons: says what is happening and
	# what the choices mean. Hidden while the table is busy or a bot thinks.
	var prompt_text: String = ""
	if not _busy and c.players.size() > 0:
		if can_respond:
			var offerer_index: int = int(c.pending_offer.get("offerer", -1))
			var offerer_name: String = c.players[offerer_index].name if offerer_index >= 0 and offerer_index < c.players.size() else "The offerer"
			var reply_amount: int = int(c.pending_offer.get("amount", 0))
			var reply_left: int = c.deal_requests_remaining(offerer_index)
			prompt_text = "%s asks for $%s to fold. %d request%s left." % [offerer_name, GameController.format_money(reply_amount), reply_left, "" if reply_left == 1 else "s"]
		elif can_double or can_out:
			prompt_text = "Your call as dealer: double, or go Out?"
		elif can_offer and c.phase == GameController.PHASE_CHALLENGE_DECISION:
			var own_left: int = c.deal_requests_remaining(GameController.HUMAN_INDEX)
			prompt_text = "Change your request (%d left), challenge, or fold." % own_left
		elif can_offer:
			var offers_left: int = c.deal_requests_remaining(GameController.HUMAN_INDEX)
			prompt_text = "Ask for a deal, challenge, or fold. %d request%s left." % [offers_left, "" if offers_left == 1 else "s"]
		elif can_takeover:
			prompt_text = "The dealer went Out. Take the seat, or fold?"
		elif can_cf:
			prompt_text = "Challenge the dealer's hand, or fold."
		# Round-over text lives in the result headline, so the panel stays short
		# in the showdown view and never covers a mat.
	_prompt_label.text = prompt_text
	_prompt_label.visible = prompt_text != ""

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
		_waiting_label.text = "You are eliminated — watching the table."
	elif not any_action:
		_waiting_label.visible = true
		var pending: int = c.pending_bot_index()
		if c.phase == GameController.PHASE_TAKEOVER:
			_waiting_label.text = "Waiting for the other players to choose..."
		elif pending >= 0:
			_waiting_label.text = "%s is thinking..." % c.players[pending].name
		else:
			var actor: int = -1
			match c.phase:
				GameController.PHASE_DEALER_CHOICE, GameController.PHASE_OFFER_RESPONSE:
					actor = c.dealer_index
				GameController.PHASE_OFFERS, GameController.PHASE_CHALLENGE_DECISION:
					actor = c.current_offerer
			if actor >= 0 and actor < c.players.size():
				_waiting_label.text = "Waiting for %s..." % c.players[actor].name
			else:
				_waiting_label.text = ""


# ---------------------------------------------------------------------------
# Menu + settings
# ---------------------------------------------------------------------------

func _toggle_menu() -> void:
	if is_main_menu_open():
		return
	_set_menu_visible(not _menu_overlay.visible)


func _set_menu_visible(show_menu: bool) -> void:
	_menu_overlay.visible = show_menu
	if show_menu:
		_set_chat_visible(false)
	if show_menu and _controller != null and _seat_option != null:
		for i in range(_seat_option.item_count):
			if _seat_option.get_item_id(i) == _controller.seat_count:
				_seat_option.select(i)
				break
	refresh()


func _on_start_new_match() -> void:
	if _controller == null:
		return
	var seats: int = _seat_option.get_selected_id()
	_set_menu_visible(false)
	start_game_requested.emit({"name": _player_name, "character": _player_character, "seats": seats, "rematch": true})


func _on_leave_to_main_menu_pressed() -> void:
	_set_menu_visible(false)
	leave_to_menu_requested.emit()


func _on_setting_changed(_value: Variant = null) -> void:
	settings_changed.emit(get_settings())


func _on_quality_selected(index: int) -> void:
	if _quality_option == null:
		return
	_quality_mode = str(_quality_option.get_item_metadata(index))
	settings_changed.emit(get_settings())


func _select_quality_option() -> void:
	if _quality_option == null:
		return
	for i in range(_quality_option.item_count):
		if str(_quality_option.get_item_metadata(i)) == _quality_mode:
			_quality_option.select(i)
			return


func get_settings() -> Dictionary:
	if _sens_slider == null:
		return {}
	return {
		"quality": _quality_mode,
		"sensitivity": float(_sens_slider.value) * 0.0025,
		"invert_y": _invert_check.button_pressed,
		"reduced_motion": _reduce_check.button_pressed,
		"sfx_volume": float(_volume_slider.value),
		"sfx_muted": _mute_check.button_pressed,
		"room_volume": float(_room_slider.value),
		"player_name": _player_name,
		"player_character": _player_character,
		"map": _map_id,
		"hud_scale": _hud_scale,
		"win_target": _win_target,
	}


func apply_settings(settings: Dictionary) -> void:
	if _sens_slider == null:
		return
	if settings.has("sensitivity"):
		_sens_slider.set_value_no_signal(clampf(float(settings["sensitivity"]) / 0.0025, 0.2, 3.0))
	if settings.has("quality"):
		_quality_mode = str(settings["quality"])
		if _quality_mode != "low" and _quality_mode != "high":
			_quality_mode = "auto"
		_select_quality_option()
	if settings.has("invert_y"):
		_invert_check.set_pressed_no_signal(bool(settings["invert_y"]))
	if settings.has("reduced_motion"):
		_reduce_check.set_pressed_no_signal(bool(settings["reduced_motion"]))
	if settings.has("sfx_volume"):
		_volume_slider.set_value_no_signal(clampf(float(settings["sfx_volume"]), 0.0, 1.0))
	if settings.has("sfx_muted"):
		_mute_check.set_pressed_no_signal(bool(settings["sfx_muted"]))
	if settings.has("room_volume"):
		_room_slider.set_value_no_signal(clampf(float(settings["room_volume"]), 0.0, 1.0))
	if settings.has("player_name"):
		_player_name = str(settings["player_name"]).strip_edges()
		if _player_name == "":
			_player_name = "Player"
		if _name_edit != null:
			_name_edit.text = _player_name
	if settings.has("player_character"):
		var wanted: String = str(settings["player_character"])
		if GameController.character_in_menu(wanted):
			_player_character = wanted
	if settings.has("map"):
		var wanted_map: String = str(settings["map"])
		if MAP_INFO.has(wanted_map):
			_map_id = wanted_map
	if settings.has("hud_scale"):
		set_hud_scale(float(settings["hud_scale"]))
	if settings.has("win_target"):
		set_win_target(int(settings["win_target"]))
	_refresh_character_ui()


func _on_hud_scale_selected(index: int) -> void:
	if _hud_scale_option == null:
		return
	var percent: int = _hud_scale_option.get_item_id(index)
	set_hud_scale(float(percent) / 100.0)
	settings_changed.emit(get_settings())


# ---------------------------------------------------------------------------
# Phone / touch support, chat box and speech bubbles
# ---------------------------------------------------------------------------

## Touch mode swaps the Esc hints for drag hints and makes the top-bar buttons
## easier to tap with a finger.
func set_touch_mode(enabled: bool) -> void:
	_touch_mode = enabled
	for btn in [_chat_button, _log_button, _menu_button]:
		if btn != null:
			btn.custom_minimum_size = Vector2(64.0, 34.0) if enabled else Vector2.ZERO
	_update_reticle_and_hint()


func is_touch_mode() -> bool:
	return _touch_mode


## True when a screen point lands on a tappable HUD control (button, slider or
## text box). Touch look drags that start on such a point are left to the control.
func is_touch_on_control(pos: Vector2) -> bool:
	if _ui_root == null:
		return false
	return _touch_hit(_ui_root, pos)


func _touch_hit(node: Node, pos: Vector2) -> bool:
	if node is Control:
		var c: Control = node as Control
		if not c.is_visible_in_tree():
			return false
		if (c is BaseButton or c is LineEdit or c is Range) and c.get_global_rect().has_point(pos):
			return true
	for child in node.get_children():
		if _touch_hit(child, pos):
			return true
	return false


func _process(_delta: float) -> void:
	if _touch_mode and _rotate_overlay != null:
		var vp: Viewport = get_viewport()
		var vr: Vector2 = vp.get_visible_rect().size if vp != null else Vector2.ZERO
		var portrait: bool = vr.y > vr.x
		if _rotate_overlay.visible != portrait:
			_rotate_overlay.visible = portrait
	if _own_bubble_panel != null:
		var own_entry: Dictionary = _chat_bubbles.get(0, {})
		var own_active: bool = not own_entry.is_empty() and int(own_entry.get("expires", 0)) > Time.get_ticks_msec()
		if own_active and (is_menu_open() or is_main_menu_open()):
			own_active = false
		if _own_bubble_panel.visible != own_active:
			_own_bubble_panel.visible = own_active
		if own_active:
			var own_text: String = str(own_entry.get("text", ""))
			if _own_bubble_label.text != own_text:
				_own_bubble_label.text = own_text


func _build_rotate_overlay(root: Control) -> void:
	_rotate_overlay = ColorRect.new()
	_rotate_overlay.name = "RotatePhoneOverlay"
	_rotate_overlay.color = Color(0.03, 0.055, 0.07, 0.98)
	_rotate_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_rotate_overlay.visible = false
	root.add_child(_rotate_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rotate_overlay.add_child(center)
	var turn_lbl := _label("TURN YOUR PHONE SIDEWAYS", FS_BIG, C_BRASS, true)
	turn_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	center.add_child(turn_lbl)


func _build_chat_ui(root: Control) -> void:
	# Small chat box that opens from the top-bar Chat button.
	_chat_panel = _panel(C_PANEL, C_BRASS, 10.0, 8.0)
	_chat_panel.name = "ChatPanel"
	_chat_panel.anchor_left = 1.0
	_chat_panel.anchor_top = 1.0
	_chat_panel.anchor_right = 1.0
	_chat_panel.anchor_bottom = 1.0
	_chat_panel.offset_left = -420.0
	_chat_panel.offset_top = -14.0
	_chat_panel.offset_right = -14.0
	_chat_panel.offset_bottom = -14.0
	_chat_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_chat_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_chat_panel.visible = false
	root.add_child(_chat_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_chat_panel.add_child(row)
	_chat_edit = LineEdit.new()
	_chat_edit.name = "ChatEdit"
	_chat_edit.placeholder_text = "Say something..."
	_chat_edit.max_length = OnlineSession.CHAT_MAX_LEN
	_chat_edit.custom_minimum_size = Vector2(280.0, 34.0)
	_chat_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_edit.text_submitted.connect(_on_chat_submitted)
	row.add_child(_chat_edit)
	var send_btn := _button("Send", FS_SMALL, true)
	send_btn.name = "ChatSendButton"
	send_btn.pressed.connect(_on_chat_send_pressed)
	row.add_child(send_btn)

	# Your own bubble sits under the top bar, since your own figure is not drawn
	# in the first-person seat view.
	_own_bubble_panel = _flat_plate(Color(0.96, 0.93, 0.85, 0.96), Color(0.45, 0.35, 0.2, 0.9), 8.0, 4.0)
	_own_bubble_panel.name = "OwnChatBubble"
	_own_bubble_panel.anchor_left = 0.0
	_own_bubble_panel.anchor_top = 0.0
	_own_bubble_panel.anchor_right = 0.0
	_own_bubble_panel.anchor_bottom = 0.0
	_own_bubble_panel.offset_left = 14.0
	_own_bubble_panel.offset_top = 186.0
	_own_bubble_panel.offset_right = 14.0
	_own_bubble_panel.offset_bottom = 186.0
	_own_bubble_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_own_bubble_panel.grow_vertical = Control.GROW_DIRECTION_END
	_own_bubble_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_own_bubble_panel.visible = false
	root.add_child(_own_bubble_panel)
	_own_bubble_label = _label("", FS_SMALL, Color("1c1a16"))
	_own_bubble_panel.add_child(_own_bubble_label)


func _toggle_chat() -> void:
	if _chat_panel == null or is_main_menu_open():
		return
	_set_chat_visible(not _chat_panel.visible)


func _set_chat_visible(show_chat: bool) -> void:
	if _chat_panel == null:
		return
	_chat_panel.visible = show_chat
	if _chat_edit == null:
		return
	if show_chat:
		_chat_edit.text = ""
		_chat_edit.grab_focus()
	else:
		_chat_edit.release_focus()


func is_chat_open() -> bool:
	return _chat_panel != null and _chat_panel.visible


func _on_chat_send_pressed() -> void:
	_on_chat_submitted(_chat_edit.text if _chat_edit != null else "")


func _on_chat_submitted(text: String) -> void:
	_set_chat_visible(false)
	var clean: String = OnlineSession.clean_chat(text)
	if clean != "":
		chat_submitted.emit(clean)


## Shows a speech bubble for one seat (0 = you, 1.. = the other players).
func show_chat_bubble(seat: int, text: String) -> void:
	var clean: String = OnlineSession.clean_chat(text)
	if clean == "":
		return
	_chat_bubbles[seat] = {"text": clean, "expires": Time.get_ticks_msec() + CHAT_BUBBLE_MS}


## Text of the active chat bubble for a seat, or "" when there is none.
func get_chat_bubble_text(seat: int) -> String:
	var entry: Dictionary = _chat_bubbles.get(seat, {})
	if entry.is_empty() or int(entry.get("expires", 0)) <= Time.get_ticks_msec():
		_chat_bubbles.erase(seat)
		return ""
	return str(entry.get("text", ""))


## Active bubbles for the other seats: {seat: text}.
func get_active_bot_bubbles() -> Dictionary:
	var out: Dictionary = {}
	for key in _chat_bubbles.keys():
		var seat: int = int(key)
		if seat <= 0:
			continue
		var text_value: String = get_chat_bubble_text(seat)
		if text_value != "":
			out[seat] = text_value
	return out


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
	if is_main_menu_open():
		# On the front screen only text entry is active; gameplay hotkeys stay off.
		# Esc closes the How to Play page when it is open.
		if _help_overlay != null and _help_overlay.visible:
			var help_key := event as InputEventKey
			if help_key != null and (help_key.keycode == KEY_ESCAPE or help_key.physical_keycode == KEY_ESCAPE):
				_on_close_help_pressed()
				get_viewport().set_input_as_handled()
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
