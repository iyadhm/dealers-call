extends Node3D
## Main scene for Dealer's Call. Renders the 3D observatory card room inside a
## fixed low-resolution SubViewport (upscaled with nearest filtering for a
## pixel look) while the HUD stays crisp at native resolution. The pixel look is
## part of the game's identity and has no clean-3D toggle. Owns presentation
## only; all rules and decisions live in GameController.

const RoomScene := preload("res://Room.tscn")
const TerraceScript := preload("res://terrace.gd")
const CardScene := preload("res://Card3D.tscn")
const DeckScript := preload("res://deck_3d.gd")
const HudScript := preload("res://hud.gd")
const ViewScript := preload("res://first_person_view.gd")
const AudioScript := preload("res://audio.gd")

const SETTINGS_PATH := "user://dealers_call_settings.cfg"
const DEFAULT_SEATS := 4
## Playable locations (maps). "terrace" is the campus courtyard; "observatory"
## is the original night card room.
const MAP_TERRACE := "terrace"
const MAP_OBSERVATORY := "observatory"
const MAP_IDS: Array[String] = ["terrace", "observatory"]
const DEFAULT_MAP := "terrace"
## Where the main-menu character preview stands, in view of the seat camera.
const PREVIEW_POSITION := Vector3(2.45, 0.0, 1.15)
## Mandatory 3D pixelation: the room renders at 1/3 resolution (426x240 at the
## 1280x720 base) and is upscaled 3x with nearest filtering. Not a setting.
const PIXEL_SHRINK := 3
## Visual layers: the room lives on layer 1 (pixel pass), cards on layer 2
## (native-resolution card pass) so card faces stay crisp and readable.
const WORLD_LAYER_MASK := 1
const CARD_LAYER_MASK := 2
const HUMAN_CARD_SCALE := 0.66
const HUMAN_CARD_SPACING := 0.52
const CARD_SCALE := 0.5
const CARD_SPACING := 0.40
const HUMAN_VIEW_POSITION := Vector3(0.0, 2.35, 4.35)
const HUMAN_VIEW_PITCH_DEG := -10.0
## Overhead showdown camera. X is shifted right so the table centers in the
## free band left of the HUD scorecard column, between the top strip and the
## bottom action panel. The dealer mat sits at z=-0.90 and every challenger
## mat shares one row at z~0.28, all of them clear of the HUD panels.
const SHOWDOWN_CAMERA_POSITION := Vector3(0.73, 4.55, -0.42)
const SHOWDOWN_CAMERA_PITCH_DEG := -89.0
const SHOWDOWN_CAMERA_FOV := 62.0
const SHOWDOWN_DEALER_POSITION := Vector3(0.0, 1.286, -0.90)
const DECK_POSITION := Vector3(-0.66, 1.276, 0.16)
const DECK_YAW := 0.16
const DEALER_MARKER_POSITION := Vector3(0.0, 1.285, 0.42)
const CARD_FACING_UP_BIAS := 0.9

const SHUFFLE_DURATION := 0.44
const DEAL_STEP_DELAY := 0.055
const DEAL_FLIGHT_DURATION := 0.20

const DEFAULT_SETTINGS: Dictionary = {
	"sensitivity": 0.0025,
	"invert_y": false,
	"reduced_motion": false,
	"sfx_volume": 0.7,
	"sfx_muted": false,
	"room_volume": AudioScript.DEFAULT_ROOM_VOLUME,
	"player_name": "Player",
	"player_character": GameController.DEFAULT_HUMAN_CHARACTER,
	"map": DEFAULT_MAP,
	"hud_scale": 1.0,
	"win_target": GameController.WIN_TARGET,
	"quality": "auto",
}

var controller: GameController
var online_session: OnlineSession = null
## Tests inject an in-memory relay here; the game always uses Supabase Relay.
var online_relay_override: Relay = null
var room: Node3D
var current_map_id: String = ""
var view: Node3D
var hud: CanvasLayer
var audio: Node
var world_container: SubViewportContainer
var world_viewport: SubViewport
var card_container: SubViewportContainer
var card_viewport: SubViewport
var card_camera: Camera3D
var cards_root: Node3D
var showdown_root: Node3D
var deck: Node3D
var dealer_marker: Node3D

var _player_cards: Array = []
var _card_resting: Array = []
var _bot_timer: Timer
var _dealer_marker_tween: Tween
var _deal_tween: Tween
var _card_flight_tweens: Array[Tween] = []
var _showdown_tween: Tween
var _settings: Dictionary = {}
var quality_level: String = "high"
var _touch_mode: bool = false
var _look_touch_id: int = -1
## Seconds the human dealer may think before the game acts for them.
var dealer_idle_timeout: float = 360.0
var _dealer_idle: float = 0.0

var _animation_epoch: int = 0
var _dealing_active: bool = false
var _showdown_active: bool = false
var _showdown_animating: bool = false
var _restore_look_after_showdown: bool = false
var _pending_round_sfx: String = ""
var _showdown_slots: Array[Dictionary] = []
var _showdown_result: Dictionary = {}


func _ready() -> void:
	_touch_mode = _detect_touch()
	_load_settings()
	_build_world_viewport()
	_build_audio_and_timer()

	controller = GameController.new()
	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind(controller)
	hud.settings_changed.connect(_on_settings_changed)
	hud.start_game_requested.connect(_on_start_game_requested)
	hud.leave_to_menu_requested.connect(_on_leave_to_main_menu)
	hud.quit_requested.connect(_on_quit_requested)
	hud.map_changed.connect(_on_map_changed)
	hud.character_preview_requested.connect(_on_character_preview_requested)
	hud.online_create_requested.connect(_on_online_create_requested)
	hud.online_join_requested.connect(_on_online_join_requested)
	hud.online_start_requested.connect(_on_online_start_requested)
	hud.online_leave_requested.connect(_on_online_leave_requested)
	hud.chat_submitted.connect(_on_chat_submitted)
	hud.apply_settings(_settings)

	_connect_controller()
	view.look_mode_changed.connect(_on_look_mode_changed)
	_apply_settings(_settings, false)
	# Start with a free, visible cursor so buttons and the Menu work at once
	# (also when the window opens unfocused from the editor). Esc grabs the
	# mouse for look mode.
	view.set_looking(false)
	# Boot shows the main menu over the chosen location; a match starts on Play.
	_load_map(str(_settings.get("map", DEFAULT_MAP)))
	hud.show_main_menu()
	_sync_main_menu_preview()


func _exit_tree() -> void:
	_kill_deal_tweens()
	_kill_showdown_tween()
	if _dealer_marker_tween != null and _dealer_marker_tween.is_valid():
		_dealer_marker_tween.kill()
		_dealer_marker_tween = null


func _process(delta: float) -> void:
	if online_session != null:
		online_session.update(delta)
	_sync_card_camera()
	_update_hud_world_overlays()
	_update_dealer_idle(delta)


## Keeps the native-resolution card pass locked to the seated/showdown camera.
func _sync_card_camera() -> void:
	if card_camera == null or view == null or view.camera == null:
		return
	var cam: Camera3D = view.camera
	card_camera.global_transform = cam.global_transform
	card_camera.fov = cam.fov
	card_camera.near = cam.near
	card_camera.far = cam.far
	card_camera.keep_aspect = cam.keep_aspect


func _update_hud_world_overlays() -> void:
	if hud == null or view == null or view.camera == null or world_viewport == null or world_container == null:
		return
	var vp_size := Vector2(world_viewport.size)
	var container_size: Vector2 = world_container.size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0 or container_size.x <= 1.0 or container_size.y <= 1.0:
		hud.update_world_overlays([], [])
		return
	var scale_xy := Vector2(container_size.x / vp_size.x, container_size.y / vp_size.y)
	var cam: Camera3D = view.camera

	var bot_markers: Array = []
	if not _showdown_active and controller != null and room != null:
		var acting: int = -1
		if not _dealing_active:
			match controller.phase:
				GameController.PHASE_DEALER_CHOICE, GameController.PHASE_OFFER_RESPONSE:
					acting = controller.dealer_index
				GameController.PHASE_OFFERS, GameController.PHASE_CHALLENGE_DECISION:
					acting = controller.current_offerer
		for i in range(1, controller.players.size()):
			var seat: GameController.Seat = controller.players[i]
			var world_pos: Vector3 = room.get_bot_plate_world_position(i)
			if cam.is_position_behind(world_pos):
				continue
			var vp_pos: Vector2 = cam.unproject_position(world_pos)
			if vp_pos.x < 0.0 or vp_pos.x > vp_size.x or vp_pos.y < 0.0 or vp_pos.y > vp_size.y:
				continue
			var tag: String = ""
			if seat.eliminated:
				tag = "ELIMINATED"
			elif i == acting:
				tag = "TURN"
			elif i == controller.dealer_index and seat.doubled:
				tag = "DEALER 2X"
			elif i == controller.dealer_index:
				tag = "DEALER"
			elif seat.folded:
				tag = "FOLDED"
			bot_markers.append({
				"screen_pos": vp_pos * scale_xy,
				"name": seat.name,
				"money": "OUT" if seat.eliminated else "$%s" % GameController.format_money(seat.bankroll),
				"tag": tag,
				"accent": seat.accent,
				"acting": i == acting and not seat.eliminated,
				"eliminated": seat.eliminated,
			})

	var showdown_markers: Array = []
	if _showdown_active and showdown_root != null and showdown_root.visible:
		for slot_info in _showdown_slots:
			var slot: Node3D = slot_info["slot"]
			if slot == null or not is_instance_valid(slot):
				continue
			var h_world: Vector3 = slot.to_global(slot_info["header_offset"])
			var v_world: Vector3 = slot.to_global(slot_info["verdict_offset"])
			if cam.is_position_behind(h_world) or cam.is_position_behind(v_world):
				continue
			var header_text: String = str(slot_info["revealed_title"]) if bool(slot_info["revealed"]) else str(slot_info["initial_title"])
			showdown_markers.append({
				"header_pos": cam.unproject_position(h_world) * scale_xy,
				"verdict_pos": cam.unproject_position(v_world) * scale_xy,
				"header_text": header_text,
				"verdict_text": str(slot_info["verdict_text"]),
				"accent": slot_info["accent"],
				"verdict_color": slot_info["verdict_color"],
				"show_verdict": bool(slot_info["verdict_stamped"]),
			})

	var chat_markers: Array = []
	if hud != null and not _showdown_active and controller != null and room != null:
		var bubbles: Dictionary = hud.get_active_bot_bubbles()
		for seat_key in bubbles.keys():
			var seat_i: int = int(seat_key)
			if seat_i < 1 or seat_i >= controller.players.size():
				continue
			var bubble_world: Vector3 = room.get_bot_plate_world_position(seat_i) + Vector3(0.0, 0.62, 0.0)
			if cam.is_position_behind(bubble_world):
				continue
			var bubble_vp: Vector2 = cam.unproject_position(bubble_world)
			if bubble_vp.x < 0.0 or bubble_vp.x > vp_size.x or bubble_vp.y < 0.0 or bubble_vp.y > vp_size.y:
				continue
			chat_markers.append({"seat": seat_i, "screen_pos": bubble_vp * scale_xy, "text": str(bubbles[seat_key])})
	chat_markers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["seat"]) < int(b["seat"]))
	hud.update_world_overlays(bot_markers, showdown_markers, chat_markers)


## Loads a playable location (map) into the pixel world viewport. Safe to call
## while a match is running: cards and dealer marker are rebuilt on the new map.
func _load_map(map_id: String) -> void:
	if not MAP_IDS.has(map_id):
		map_id = DEFAULT_MAP
	if map_id == current_map_id and room != null and is_instance_valid(room):
		return
	current_map_id = map_id
	if room != null and is_instance_valid(room):
		world_viewport.remove_child(room)
		room.queue_free()
	if map_id == MAP_TERRACE:
		room = TerraceScript.new()
	else:
		room = RoomScene.instantiate()
	room.name = "Room"
	world_viewport.add_child(room)
	world_viewport.move_child(room, 0)
	room.reduced_motion = bool(_settings.get("reduced_motion", false)) or quality_level == "low"
	if room.has_method("apply_quality"):
		room.apply_quality(quality_level == "low")
	if audio != null:
		audio.set_ambience_mode("campus" if map_id == MAP_TERRACE else "room")
	if controller != null and controller.players.size() > 0:
		_rebuild_cards()
		_update_dealer_marker(false)
		_sync_room_visuals()


func _on_map_changed(map_id: String) -> void:
	if not MAP_IDS.has(map_id):
		return
	_settings["map"] = map_id
	_save_settings()
	_load_map(map_id)
	if hud != null and hud.is_main_menu_open():
		_sync_main_menu_preview()


func _on_character_preview_requested(character_id: String) -> void:
	if hud == null or not hud.is_main_menu_open():
		return
	if room == null or view == null:
		return
	view.reset_view()
	room.show_preview_character(character_id, PREVIEW_POSITION, 180.0)


## While the main menu is open the chosen character stands in the room beside
## the menu panel, on the selected map.
func _sync_main_menu_preview() -> void:
	if hud == null or room == null or view == null:
		return
	if not hud.is_main_menu_open():
		return
	view.reset_view()
	var profile: Dictionary = hud.get_profile()
	room.show_preview_character(str(profile.get("character", "")), PREVIEW_POSITION, 180.0)


## Main menu / in-game menu Play: start a match with the chosen name,
## character, location and table size. Bots come from the other seven characters.
func _on_start_game_requested(profile: Dictionary) -> void:
	_leave_online()
	var player_name: String = str(profile.get("name", _settings.get("player_name", "Player"))).strip_edges()
	if player_name == "":
		player_name = "Player"
	var character: String = str(profile.get("character", _settings.get("player_character", GameController.DEFAULT_HUMAN_CHARACTER)))
	if not GameController.character_in_menu(character):
		character = GameController.DEFAULT_HUMAN_CHARACTER
	var seats: int = clampi(int(profile.get("seats", DEFAULT_SEATS)), GameController.MIN_SEATS, GameController.MAX_SEATS)
	var map_id: String = str(profile.get("map", _settings.get("map", DEFAULT_MAP)))
	if not MAP_IDS.has(map_id):
		map_id = DEFAULT_MAP
	var win_target_value: int = maxi(1, int(profile.get("win_target", _settings.get("win_target", GameController.WIN_TARGET))))
	_settings["player_name"] = player_name
	_settings["player_character"] = character
	_settings["map"] = map_id
	_settings["win_target"] = win_target_value
	_save_settings()
	if hud != null and hud.is_menu_open():
		hud.close_menu()
	if view != null and view.is_looking():
		view.set_looking(false)
	_load_map(map_id)
	if room != null:
		room.clear_preview_character()
	_dealer_idle = 0.0
	controller.set_win_target(win_target_value)
	controller.start_match(seats, 0, player_name, character, _pick_bot_ids(seats, character))


func _pick_bot_ids(seats: int, human_character: String) -> Array[String]:
	var pool: Array[String] = []
	for id in GameController.character_ids():
		if id != human_character:
			pool.append(id)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in range(pool.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var picked: Array[String] = []
	for i in range(mini(seats - 1, pool.size())):
		picked.append(pool[i])
	return picked


func _on_leave_to_main_menu() -> void:
	_leave_online()
	if hud != null:
		hud.close_online_lobby()
	if _bot_timer != null:
		_bot_timer.stop()
	if _dealing_active or _showdown_animating:
		skip_animations()
	if view != null:
		view.set_looking(false)
	if room != null:
		room.clear_preview_character()
	if hud != null:
		hud.show_main_menu()
	_sync_main_menu_preview()


func _on_quit_requested() -> void:
	get_tree().quit()


func _connect_controller() -> void:
	controller.state_changed.connect(_on_state_changed)
	controller.cards_dealt.connect(_on_cards_dealt)
	controller.showdown_revealed.connect(_on_showdown_revealed)
	controller.round_ended.connect(_on_round_ended)
	controller.dealer_changed.connect(_on_dealer_changed)
	controller.sfx_requested.connect(_on_sfx_requested)


# ---------------------------------------------------------------------------
# Input forwarding & animation skipping
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if hud != null and hud.is_main_menu_open():
		# The front screen owns all input; a click must not skip a deal behind it.
		return
	if hud != null and hud.is_menu_open():
		if event is InputEventKey:
			var key_ev := event as InputEventKey
			if key_ev.pressed and not key_ev.echo and (key_ev.keycode == KEY_ESCAPE or key_ev.physical_keycode == KEY_ESCAPE):
				hud.close_menu()
				get_viewport().set_input_as_handled()
		return

	if _dealing_active or _showdown_animating:
		if _is_skip_input(event):
			skip_animations()
			get_viewport().set_input_as_handled()
			return

	if _touch_mode and view != null:
		if _handle_touch_look(event):
			get_viewport().set_input_as_handled()
			return
	if view != null and (event is InputEventMouseMotion or event is InputEventMouseButton):
		view.handle_pointer_event(event)


func _is_skip_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if not key_ev.pressed or key_ev.echo:
			return false
		if key_ev.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK]:
			return false
		return true
	if event is InputEventMouseButton:
		var btn_ev := event as InputEventMouseButton
		return btn_ev.pressed and btn_ev.button_index == MOUSE_BUTTON_LEFT
	return false


func is_dealing() -> bool:
	return _dealing_active


func is_showdown_active() -> bool:
	return _showdown_active


func is_showdown_animating() -> bool:
	return _showdown_animating


func skip_animations() -> void:
	if _dealing_active:
		_finish_deal_animation(_animation_epoch, true)
	if _showdown_animating:
		_finish_showdown_immediately(_animation_epoch)


# ---------------------------------------------------------------------------
# Scene construction
# ---------------------------------------------------------------------------

func _build_world_viewport() -> void:
	world_container = SubViewportContainer.new()
	world_container.name = "PixelWorld"
	world_container.stretch = true
	world_container.stretch_shrink = PIXEL_SHRINK
	world_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	world_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(world_container)
	world_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Native-resolution pass for the cards, drawn over the pixel room with a
	# transparent background. It has its own World3D that holds only the cards
	# (layer 2, unshaded) and a camera that mirrors the seated/showdown camera.
	card_container = SubViewportContainer.new()
	card_container.name = "CrispCards"
	card_container.stretch = true
	card_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_container)
	card_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	card_viewport = SubViewport.new()
	card_viewport.name = "CardViewport"
	card_viewport.transparent_bg = true
	card_viewport.own_world_3d = true
	card_viewport.handle_input_locally = false
	card_viewport.msaa_3d = Viewport.MSAA_DISABLED
	card_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	card_viewport.use_taa = false
	card_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	card_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	card_container.add_child(card_viewport)

	card_camera = Camera3D.new()
	card_camera.name = "CardCamera"
	card_camera.cull_mask = CARD_LAYER_MASK
	card_viewport.add_child(card_camera)
	card_camera.current = true

	world_viewport = SubViewport.new()
	world_viewport.name = "WorldViewport"
	world_viewport.own_world_3d = true
	world_viewport.handle_input_locally = false
	world_viewport.msaa_3d = Viewport.MSAA_DISABLED
	world_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	world_viewport.use_taa = false
	world_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	world_viewport.positional_shadow_atlas_size = 1024
	world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	world_container.add_child(world_viewport)

	# The room/map itself is added by _load_map() once audio and view exist.

	# Cards live in the native-resolution pass (same world coordinates as the
	# room: both roots sit at the origin).
	cards_root = Node3D.new()
	cards_root.name = "Cards"
	card_viewport.add_child(cards_root)

	showdown_root = Node3D.new()
	showdown_root.name = "ShowdownCards"
	showdown_root.visible = false
	card_viewport.add_child(showdown_root)

	deck = DeckScript.new()
	deck.name = "TableDeck"
	deck.position = DECK_POSITION
	deck.rotation.y = DECK_YAW
	world_viewport.add_child(deck)

	dealer_marker = _make_dealer_marker()
	world_viewport.add_child(dealer_marker)
	dealer_marker.position = DEALER_MARKER_POSITION

	view = ViewScript.new()
	view.name = "FirstPersonView"
	view.position = HUMAN_VIEW_POSITION
	view.initial_pitch_deg = HUMAN_VIEW_PITCH_DEG
	world_viewport.add_child(view)
	view.camera.cull_mask = WORLD_LAYER_MASK


func _build_audio_and_timer() -> void:
	audio = AudioScript.new()
	audio.name = "Audio"
	add_child(audio)

	_bot_timer = Timer.new()
	_bot_timer.name = "BotPacer"
	_bot_timer.one_shot = true
	_bot_timer.timeout.connect(_on_bot_timer_timeout)
	add_child(_bot_timer)


func _make_dealer_marker() -> Node3D:
	var marker := Node3D.new()
	marker.name = "DealerMarker"
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color("e0b25c")
	brass.metallic = 0.35
	brass.roughness = 0.45
	var dark_brass := StandardMaterial3D.new()
	dark_brass.albedo_color = Color("a67c3a")
	dark_brass.metallic = 0.35
	dark_brass.roughness = 0.5

	var base := MeshInstance3D.new()
	base.name = "BrassBase"
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.12
	base_mesh.bottom_radius = 0.17
	base_mesh.height = 0.05
	base_mesh.radial_segments = 8
	base.mesh = base_mesh
	base.position = Vector3(0.0, 0.025, 0.0)
	base.material_override = dark_brass
	marker.add_child(base)

	var stem := MeshInstance3D.new()
	stem.name = "BrassStem"
	var stem_mesh := BoxMesh.new()
	stem_mesh.size = Vector3(0.06, 0.11, 0.045)
	stem.mesh = stem_mesh
	stem.position = Vector3(0.0, 0.09, 0.0)
	stem.material_override = dark_brass
	marker.add_child(stem)

	var medallion := MeshInstance3D.new()
	medallion.name = "BrassMedallion"
	var medallion_mesh := CylinderMesh.new()
	medallion_mesh.top_radius = 0.145
	medallion_mesh.bottom_radius = 0.145
	medallion_mesh.height = 0.045
	medallion_mesh.radial_segments = 12
	medallion.mesh = medallion_mesh
	medallion.rotation.x = PI * 0.5
	medallion.position = Vector3(0.0, 0.215, 0.0)
	medallion.material_override = brass
	marker.add_child(medallion)

	var label := Label3D.new()
	label.name = "DealerLetter"
	label.text = "D"
	label.font_size = 64
	label.pixel_size = 0.0025
	label.modulate = Color("2a1d10")
	label.position = Vector3(0.0, 0.215, 0.025)
	marker.add_child(label)
	return marker


# ---------------------------------------------------------------------------
# Cards, dealing animation, and dealer marker
# ---------------------------------------------------------------------------

func _on_cards_dealt() -> void:
	_animation_epoch += 1
	var epoch: int = _animation_epoch
	_kill_deal_tweens()
	_kill_showdown_tween()
	_pending_round_sfx = ""
	_dealing_active = false
	_showdown_animating = false
	_bot_timer.stop()

	var returning_from_showdown: bool = _showdown_active
	if returning_from_showdown:
		_clear_showdown_display()

	if room != null and controller != null:
		room.set_player_count(controller.seat_count)
	_rebuild_cards()
	_update_dealer_marker(false)
	_sync_room_visuals()

	var reduced: bool = bool(_settings.get("reduced_motion", false))
	if returning_from_showdown:
		if reduced:
			_exit_showdown_view_immediately()
			_play_immediate_deal_sfx()
			if hud != null:
				hud.set_presentation_busy(false)
			_maybe_schedule_bot()
			return
		_dealing_active = true
		cards_root.visible = false
		if hud != null:
			hud.set_presentation_busy(true, "Returning to seat...  (Click or press any key to skip)")
		view.pan_to_seat(0.45, _on_returned_to_seat_for_deal.bind(epoch))
		return

	if reduced:
		_play_immediate_deal_sfx()
		if hud != null:
			hud.set_presentation_busy(false)
		_maybe_schedule_bot()
		return

	_begin_shuffle_and_deal(epoch)


func _on_returned_to_seat_for_deal(epoch: int) -> void:
	if epoch != _animation_epoch:
		return
	_showdown_active = false
	if room != null:
		room.set_showdown_mode(false)
	if dealer_marker != null:
		dealer_marker.visible = true
	if deck != null:
		deck.visible = true
	if cards_root != null:
		cards_root.visible = true
	if hud != null:
		hud.set_cinematic_mode(false)
	if _restore_look_after_showdown and view != null:
		view.set_looking(true)
	_restore_look_after_showdown = false
	_begin_shuffle_and_deal(epoch)


func _exit_showdown_view_immediately() -> void:
	_showdown_active = false
	_showdown_animating = false
	if view != null:
		view.reset_view()
	if room != null:
		room.set_showdown_mode(false)
	if dealer_marker != null:
		dealer_marker.visible = true
	if deck != null:
		deck.visible = true
	if cards_root != null:
		cards_root.visible = true
	if hud != null:
		hud.set_cinematic_mode(false)
	if _restore_look_after_showdown and view != null:
		view.set_looking(true)
	_restore_look_after_showdown = false


func _begin_shuffle_and_deal(epoch: int) -> void:
	_dealing_active = true
	_bot_timer.stop()
	if hud != null:
		hud.set_presentation_busy(true, "Shuffling & dealing...  (Click or press any key to skip)")

	# Hide cards until their flight slot begins.
	for player_index in range(_player_cards.size()):
		for card_variant in _player_cards[player_index]:
			var card: Node3D = card_variant
			card.visible = false

	if deck != null:
		deck.play_shuffle(SHUFFLE_DURATION)
	if audio != null:
		audio.play("shuffle")

	var deal_order: Array[Dictionary] = _build_deal_order()
	if deal_order.is_empty():
		_finish_deal_animation(epoch, false)
		return

	_deal_tween = create_tween()
	_deal_tween.tween_interval(SHUFFLE_DURATION + 0.04)
	for step_index in range(deal_order.size()):
		var item: Dictionary = deal_order[step_index]
		_deal_tween.tween_callback(_launch_deal_card.bind(int(item["seat"]), int(item["slot"]), epoch))
		if step_index < deal_order.size() - 1:
			_deal_tween.tween_interval(DEAL_STEP_DELAY)
	_deal_tween.tween_interval(DEAL_FLIGHT_DURATION + 0.05)
	_deal_tween.tween_callback(_finish_deal_animation.bind(epoch, false))


func _build_deal_order() -> Array[Dictionary]:
	var order: Array[Dictionary] = []
	if controller == null or controller.players.is_empty():
		return order
	var count: int = controller.players.size()
	var start: int = maxi(0, controller.dealer_index)
	for slot_index in range(GameRules.CARDS_PER_HAND):
		for offset in range(1, count + 1):
			var seat_index: int = (start + offset) % count
			if seat_index < _player_cards.size() and slot_index < _player_cards[seat_index].size():
				order.append({"seat": seat_index, "slot": slot_index})
	return order


func _launch_deal_card(seat_index: int, slot_index: int, epoch: int) -> void:
	if epoch != _animation_epoch:
		return
	if seat_index >= _player_cards.size() or slot_index >= _player_cards[seat_index].size():
		return
	var card: Node3D = _player_cards[seat_index][slot_index]
	var holder: Node3D = card.get_parent() as Node3D
	if holder == null:
		return
	var rest: Dictionary = _card_resting[seat_index][slot_index]
	var end_pos: Vector3 = rest["pos"]
	var end_rot: Vector3 = rest["rot"]
	var end_scale: Vector3 = rest["scale"]

	var deck_world: Vector3 = DECK_POSITION + Vector3(0.0, 0.12, 0.0)
	if deck != null and deck.is_inside_tree():
		deck_world = deck.global_position + Vector3(0.0, 0.12, 0.0)
	var start_local: Vector3 = holder.to_local(deck_world)
	var mid_local: Vector3 = start_local.lerp(end_pos, 0.5) + Vector3(0.0, 0.16, 0.0)

	card.visible = true
	card.position = start_local
	card.rotation = Vector3(PI, 0.0, 0.0)
	card.scale = end_scale * 0.65

	if audio != null:
		audio.play("deal", 0.55)

	var flight := create_tween()
	_card_flight_tweens.append(flight)
	flight.tween_method(
		func(t: float) -> void:
			if not is_instance_valid(card):
				return
			var ab: Vector3 = start_local.lerp(mid_local, t)
			var bc: Vector3 = mid_local.lerp(end_pos, t)
			card.position = ab.lerp(bc, t),
		0.0,
		1.0,
		DEAL_FLIGHT_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	flight.parallel().tween_property(card, "scale", end_scale, DEAL_FLIGHT_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if seat_index == GameController.HUMAN_INDEX:
		flight.parallel().tween_property(card, "rotation", end_rot, DEAL_FLIGHT_DURATION * 0.95).set_delay(0.03).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _finish_deal_animation(epoch: int, skipped: bool) -> void:
	if epoch != _animation_epoch:
		return
	_kill_deal_tweens()
	if deck != null:
		deck.skip_shuffle()
	if _showdown_active:
		_clear_showdown_display()
		_exit_showdown_view_immediately()
	for seat_index in range(_player_cards.size()):
		for slot_index in range(_player_cards[seat_index].size()):
			var card: Node3D = _player_cards[seat_index][slot_index]
			var rest: Dictionary = _card_resting[seat_index][slot_index]
			card.visible = true
			card.position = rest["pos"]
			card.rotation = rest["rot"]
			card.scale = rest["scale"]
			var face_up: bool = seat_index == GameController.HUMAN_INDEX or (controller != null and controller.is_player_revealed(seat_index))
			card.set_face_up(face_up)
	_dealing_active = false
	if skipped and audio != null:
		audio.play("deal", 0.75)
	if hud != null:
		hud.set_presentation_busy(false)
	_maybe_schedule_bot()


func _kill_deal_tweens() -> void:
	if _deal_tween != null and _deal_tween.is_valid():
		_deal_tween.kill()
	_deal_tween = null
	for tw in _card_flight_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_card_flight_tweens.clear()


func _play_immediate_deal_sfx() -> void:
	if audio != null:
		audio.play("deal")


func _rebuild_cards() -> void:
	for child in cards_root.get_children():
		cards_root.remove_child(child)
		child.queue_free()
	_player_cards.clear()
	_card_resting.clear()
	if controller == null or controller.players.is_empty():
		return
	for player_index in range(controller.players.size()):
		var seat: GameController.Seat = controller.players[player_index]
		var cards_for_seat: Array = []
		var resting_for_seat: Array = []
		_player_cards.append(cards_for_seat)
		_card_resting.append(resting_for_seat)
		if seat.hand.is_empty():
			continue
		var area: Marker3D = room.get_card_area(player_index)
		var holder := Node3D.new()
		holder.name = "Hand_%d" % player_index
		cards_root.add_child(holder)
		holder.transform = _card_holder_transform(area.position)
		var display_scale: float = _hand_display_scale(player_index)
		if display_scale != 1.0:
			holder.basis = holder.basis.scaled(Vector3.ONE * display_scale)
		var is_human: bool = player_index == GameController.HUMAN_INDEX
		for card_index in range(seat.hand.size()):
			var card: Node3D = CardScene.instantiate()
			card.name = "Card_%d" % card_index
			var offset: float = float(card_index) - 1.5
			var spacing: float = HUMAN_CARD_SPACING if is_human else CARD_SPACING
			var arch_z: float = (offset * offset) * 0.03 if is_human else 0.0
			var layer_y: float = float(card_index) * 0.004 if is_human else 0.0
			var fan_yaw: float = -offset * 0.055 if is_human else 0.0
			var rest_pos := Vector3(offset * spacing, layer_y, arch_z)
			var face_up: bool = is_human or controller.is_player_revealed(player_index)
			var rest_rot := Vector3(0.0 if face_up else PI, fan_yaw, 0.0)
			var rest_scale := Vector3.ONE * (HUMAN_CARD_SCALE if is_human else CARD_SCALE)
			card.position = rest_pos
			card.rotation = rest_rot
			card.scale = rest_scale
			holder.add_child(card)
			# Each copy gets its own suit: index mod 4 keeps repeated ranks distinct in one hand.
			card.setup(seat.hand[card_index], face_up, card_index)
			cards_for_seat.append(card)
			resting_for_seat.append({"pos": rest_pos, "rot": rest_rot, "scale": rest_scale})


func _hand_display_scale(player_index: int) -> float:
	if player_index == GameController.HUMAN_INDEX or controller == null:
		return 1.0
	match controller.seat_count:
		5:
			return 0.76
		4:
			return 0.88
	return 0.9


## Builds a horizontally-level card stand at a seat's card area: the local X
## axis stays purely horizontal along the table tangent (preventing sideways
## stair-stepping on angled seats), while the stand tilts toward the camera.
func _card_holder_transform(area_position: Vector3) -> Transform3D:
	var flat := Vector3(area_position.x, 0.0, area_position.z)
	var tangent := flat.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = Vector3.RIGHT
	tangent = tangent.normalized()
	if tangent.x < 0.0:
		tangent = -tangent
	var to_camera: Vector3 = (HUMAN_VIEW_POSITION - area_position).normalized()
	var facing_raw: Vector3 = to_camera + Vector3(0.0, CARD_FACING_UP_BIAS, 0.0)
	# Remove any component parallel to tangent so the card row stays level.
	facing_raw = facing_raw - tangent * facing_raw.dot(tangent)
	if facing_raw.length_squared() < 0.0001:
		facing_raw = Vector3.UP
	var facing: Vector3 = facing_raw.normalized()
	var z_axis: Vector3 = tangent.cross(facing).normalized()
	return Transform3D(Basis(tangent, facing, z_axis), area_position)


func get_dealer_marker_target(dealer_idx: int) -> Vector3:
	if room != null and room.has_method("get_dealer_marker_position"):
		return room.get_dealer_marker_position(dealer_idx)
	return DEALER_MARKER_POSITION


func _update_dealer_marker(animated: bool) -> void:
	if dealer_marker == null or controller == null:
		return
	var target: Vector3 = get_dealer_marker_target(controller.dealer_index)
	var to_cam := Vector3(HUMAN_VIEW_POSITION.x - target.x, 0.0, HUMAN_VIEW_POSITION.z - target.z)
	var target_yaw: float = atan2(to_cam.x, to_cam.z) if to_cam.length_squared() > 0.0001 else 0.0
	if _dealer_marker_tween != null and _dealer_marker_tween.is_valid():
		_dealer_marker_tween.kill()
		_dealer_marker_tween = null
	if not animated or bool(_settings.get("reduced_motion", false)):
		dealer_marker.position = target
		dealer_marker.rotation.y = target_yaw
		dealer_marker.scale = Vector3.ONE
		return
	var start_pos: Vector3 = dealer_marker.position
	var mid_pos: Vector3 = start_pos.lerp(target, 0.5) + Vector3(0.0, 0.28, 0.0)
	_dealer_marker_tween = create_tween()
	_dealer_marker_tween.tween_method(
		func(t: float) -> void:
			if not is_instance_valid(dealer_marker):
				return
			var ab: Vector3 = start_pos.lerp(mid_pos, t)
			var bc: Vector3 = mid_pos.lerp(target, t)
			dealer_marker.position = ab.lerp(bc, t),
		0.0,
		1.0,
		0.36
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dealer_marker.scale = Vector3.ONE * 1.18
	_dealer_marker_tween.parallel().tween_property(dealer_marker, "rotation:y", target_yaw, 0.28)
	_dealer_marker_tween.parallel().tween_property(dealer_marker, "scale", Vector3.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_dealer_changed(_old_index: int, _new_index: int) -> void:
	if not _showdown_active:
		_update_dealer_marker(true)
	_sync_room_visuals()


# ---------------------------------------------------------------------------
# Showdown theatre (top-down camera + cards laid out flat on the felt)
# ---------------------------------------------------------------------------

func _on_showdown_revealed(result: Dictionary) -> void:
	var dealer: int = int(result.get("dealer_index", -1))
	var entries: Array = result.get("entries", [])
	var reduced: bool = bool(_settings.get("reduced_motion", false))

	if reduced:
		_reveal_hand(dealer)
		for entry_variant in entries:
			var entry: Dictionary = entry_variant
			_reveal_hand(int(entry.get("player_index", -1)))
		_sync_room_visuals()
		return

	# Sync card face states on the seated holders too so state stays consistent.
	_snap_hand_face_up(dealer)
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		_snap_hand_face_up(int(entry.get("player_index", -1)))

	_start_showdown_theatre(result)


func _snap_hand_face_up(player_index: int) -> void:
	if player_index < 0 or player_index >= _player_cards.size():
		return
	for card_variant in _player_cards[player_index]:
		var card: Node3D = card_variant
		card.set_face_up(true)


func _reveal_hand(player_index: int) -> void:
	if player_index < 0 or player_index >= _player_cards.size():
		return
	for card_variant in _player_cards[player_index]:
		var card: Node3D = card_variant
		if card.has_method("reveal"):
			card.reveal()


func _start_showdown_theatre(result: Dictionary) -> void:
	_animation_epoch += 1
	var epoch: int = _animation_epoch
	_kill_deal_tweens()
	_kill_showdown_tween()
	_clear_showdown_display()
	_dealing_active = false
	_showdown_active = true
	_showdown_animating = true
	_showdown_result = result
	_bot_timer.stop()

	if view != null:
		_restore_look_after_showdown = view.is_looking()
		view.set_looking(false)
		view.pan_camera(SHOWDOWN_CAMERA_POSITION, 0.0, SHOWDOWN_CAMERA_PITCH_DEG, SHOWDOWN_CAMERA_FOV, 0.65)
	if hud != null:
		hud.set_cinematic_mode(true)
		hud.set_presentation_busy(true, "SHOWDOWN — Click or press any key to skip")
	if room != null:
		room.set_showdown_mode(true)
	if cards_root != null:
		cards_root.visible = false
	if dealer_marker != null:
		dealer_marker.visible = false
	if deck != null:
		deck.visible = false

	_build_showdown_layout(result)
	_play_showdown_sequence(epoch)


func _build_showdown_layout(result: Dictionary) -> void:
	showdown_root.visible = true
	_showdown_slots.clear()

	var dealer_name: String = str(result.get("dealer_name", "Dealer"))
	var dealer_hand: Array = result.get("dealer_hand", [])
	var dealer_before: int = int(result.get("dealer_bankroll_before", 0))
	var dealer_after: int = int(result.get("dealer_bankroll_after", 0))
	var outcome: String = str(result.get("outcome", ""))

	var dealer_verdict: String = "DEALER HOLDS"
	var dealer_verdict_color: Color = Color("e8be74")
	var dealer_highlight: Color = Color("e8be74")
	if outcome == "challenger_wins":
		dealer_verdict = "DEALER LOSES  -$%s" % GameController.format_money(dealer_before - dealer_after)
		dealer_verdict_color = Color("ec8d79")
		dealer_highlight = Color("ec8d79")
	elif outcome == "pure_tie":
		dealer_verdict = "PURE TIE"
		dealer_verdict_color = Color("b7c6c9")
		dealer_highlight = Color("8ca3a8")
	elif outcome == "dealer_wins":
		dealer_verdict = "DEALER WINS ROUND"
		dealer_verdict_color = Color("93d99a")
		dealer_highlight = Color("93d99a")

	_showdown_slots.append(_create_showdown_slot(
		"DealerSlot",
		SHOWDOWN_DEALER_POSITION,
		0.52,
		0.35,
		Color("e8be74"),
		"DEALER • %s" % dealer_name,
		"DEALER • %s\n%s" % [dealer_name, GameRules.hand_name(GameRules.evaluate_hand(dealer_hand))],
		dealer_verdict,
		dealer_verdict_color,
		dealer_highlight,
		dealer_hand
	))

	var entries: Array = result.get("entries", [])
	var layout: Dictionary = _challenger_slot_layout(entries.size())
	var positions: Array = layout["positions"]
	var card_scale: float = float(layout["scale"])
	var card_spacing: float = float(layout["spacing"])

	for idx in range(entries.size()):
		var entry: Dictionary = entries[idx]
		var player_index: int = int(entry.get("player_index", -1))
		var seat_accent: Color = controller.players[player_index].accent if (controller != null and player_index >= 0 and player_index < controller.players.size()) else Color("47b9c7")
		var pname: String = str(entry.get("name", ""))
		var hand: Array = entry.get("hand", [])
		var rcode: String = str(entry.get("result", "tie"))
		var delta: int = int(entry.get("new_bankroll", 0)) - int(entry.get("old_bankroll", 0))
		var verdict: String = "TIE"
		var verdict_color: Color = Color("b7c6c9")
		var highlight_color: Color = Color("8ca3a8")
		if rcode == "win":
			verdict = "WIN  +$%s" % GameController.format_money(delta)
			verdict_color = Color("93d99a")
			highlight_color = Color("93d99a")
		elif rcode == "lose":
			verdict = "LOSE  -$%s" % GameController.format_money(absi(delta))
			verdict_color = Color("ec8d79")
			highlight_color = Color("ec8d79")

		_showdown_slots.append(_create_showdown_slot(
			"ChallengerSlot_%d" % idx,
			positions[idx],
			card_scale,
			card_spacing,
			seat_accent,
			pname,
			"%s\n%s" % [pname, GameRules.hand_name(GameRules.evaluate_hand(hand))],
			verdict,
			verdict_color,
			highlight_color,
			hand
		))


func _challenger_slot_layout(count: int) -> Dictionary:
	# All challengers share one row under the dealer mat, inside the felt circle
	# and inside the free screen band (top strip above, action panel below,
	# scorecard column on the right). Cards stay at least ~50 px wide at 720p.
	match count:
		1:
			return {"positions": [Vector3(0.0, 1.286, 0.30)], "scale": 0.52, "spacing": 0.34}
		2:
			return {"positions": [Vector3(-0.80, 1.286, 0.30), Vector3(0.80, 1.286, 0.30)], "scale": 0.48, "spacing": 0.31}
		3:
			return {
				"positions": [Vector3(-1.34, 1.286, 0.28), Vector3(0.0, 1.286, 0.28), Vector3(1.34, 1.286, 0.28)],
				"scale": 0.44,
				"spacing": 0.28,
			}
		_:
			return {
				"positions": [
					Vector3(-1.72, 1.286, 0.26),
					Vector3(-0.575, 1.286, 0.26),
					Vector3(0.575, 1.286, 0.26),
					Vector3(1.72, 1.286, 0.26),
				],
				"scale": 0.40,
				"spacing": 0.24,
			}


func _create_showdown_slot(
	node_name: String,
	pos: Vector3,
	card_scale: float,
	card_spacing: float,
	accent: Color,
	initial_title: String,
	revealed_title: String,
	verdict_text: String,
	verdict_color: Color,
	highlight_color: Color,
	hand: Array
) -> Dictionary:
	var slot := Node3D.new()
	slot.name = node_name
	slot.position = pos
	showdown_root.add_child(slot)

	var mat_width: float = card_spacing * 3.0 + 0.70 * card_scale + 0.14
	var mat_depth: float = 1.0 * card_scale + 0.12

	var border_mesh := BoxMesh.new()
	border_mesh.size = Vector3(mat_width + 0.06, 0.008, mat_depth + 0.06)
	var border_inst := _add_showdown_box(slot, "MatBorder", border_mesh, Vector3(0.0, 0.004, 0.0), accent.darkened(0.25))

	var mat_mesh := BoxMesh.new()
	mat_mesh.size = Vector3(mat_width, 0.010, mat_depth)
	_add_showdown_box(slot, "MatFelt", mat_mesh, Vector3(0.0, 0.007, 0.0), Color("16362f"))

	var header_offset := Vector3(0.0, 0.04, -mat_depth * 0.5 - 0.10)
	var verdict_offset := Vector3(0.0, 0.04, mat_depth * 0.5 + 0.10)

	var cards: Array[Node3D] = []
	var rest_positions: Array[Vector3] = []
	var stack_x: float = -1.5 * card_spacing
	for i in range(hand.size()):
		var card: Node3D = CardScene.instantiate()
		card.name = "ShowCard_%d" % i
		var target_pos := Vector3((float(i) - 1.5) * card_spacing, 0.036, 0.0)
		card.position = Vector3(stack_x, 0.036 + float(i) * 0.006, 0.0)
		card.scale = Vector3.ONE * card_scale
		slot.add_child(card)
		card.setup(int(hand[i]), false, i)
		cards.append(card)
		rest_positions.append(target_pos)

	return {
		"slot": slot,
		"border": border_inst,
		"header_offset": header_offset,
		"verdict_offset": verdict_offset,
		"accent": accent,
		"initial_title": initial_title,
		"revealed_title": revealed_title,
		"revealed": false,
		"verdict_stamped": false,
		"verdict_text": verdict_text,
		"verdict_color": verdict_color,
		"highlight_color": highlight_color,
		"cards": cards,
		"rest_positions": rest_positions,
	}


func _add_showdown_box(parent: Node3D, node_name: String, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	instance.material_override = mat
	parent.add_child(instance)
	return instance


func _play_showdown_sequence(epoch: int) -> void:
	_showdown_tween = create_tween()
	# Wait for camera pan to settle over the felt, then slide cards into slots.
	_showdown_tween.tween_interval(0.38)
	_showdown_tween.tween_callback(_slide_showdown_cards.bind(epoch))
	_showdown_tween.tween_interval(0.32)

	# Reveal dealer cards first.
	if not _showdown_slots.is_empty():
		_showdown_tween.tween_callback(_reveal_showdown_slot.bind(0, epoch, true))
		_showdown_tween.tween_interval(0.42)

	# Then reveal each challenger's cards.
	for slot_idx in range(1, _showdown_slots.size()):
		_showdown_tween.tween_callback(_reveal_showdown_slot.bind(slot_idx, epoch, false))
		_showdown_tween.tween_interval(0.34)

	# Stamp verdicts and show the scorecard panel.
	_showdown_tween.tween_interval(0.18)
	_showdown_tween.tween_callback(_stamp_showdown_verdicts.bind(epoch))


func _slide_showdown_cards(epoch: int) -> void:
	if epoch != _animation_epoch:
		return
	if audio != null:
		audio.play("slide", 0.75)
	for slot_info in _showdown_slots:
		var cards: Array = slot_info["cards"]
		var targets: Array = slot_info["rest_positions"]
		for i in range(cards.size()):
			var card: Node3D = cards[i]
			var tw := create_tween()
			_card_flight_tweens.append(tw)
			tw.tween_property(card, "position", targets[i], 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _reveal_showdown_slot(slot_idx: int, epoch: int, is_dealer: bool) -> void:
	if epoch != _animation_epoch or slot_idx >= _showdown_slots.size():
		return
	var slot_info: Dictionary = _showdown_slots[slot_idx]
	slot_info["revealed"] = true
	if audio != null:
		audio.play("reveal" if is_dealer else "deal", 0.75)
	var cards: Array = slot_info["cards"]
	for i in range(cards.size()):
		var card: Node3D = cards[i]
		var tw := create_tween()
		_card_flight_tweens.append(tw)
		if i > 0:
			tw.tween_interval(float(i) * 0.05)
		tw.tween_callback(card.reveal.bind(0.22))


func _stamp_showdown_verdicts(epoch: int) -> void:
	if epoch != _animation_epoch:
		return
	for slot_info in _showdown_slots:
		slot_info["revealed"] = true
		slot_info["verdict_stamped"] = true
		var border: MeshInstance3D = slot_info["border"]
		if border != null and border.material_override is StandardMaterial3D:
			(border.material_override as StandardMaterial3D).albedo_color = slot_info["highlight_color"]
	_showdown_animating = false
	if _pending_round_sfx != "" and audio != null:
		audio.play(_pending_round_sfx)
		_pending_round_sfx = ""
	if hud != null:
		hud.set_presentation_busy(false)
	_sync_room_visuals()


func _finish_showdown_immediately(epoch: int) -> void:
	if epoch != _animation_epoch:
		return
	_kill_showdown_tween()
	for tw in _card_flight_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_card_flight_tweens.clear()
	if view != null:
		view.pan_camera(SHOWDOWN_CAMERA_POSITION, 0.0, SHOWDOWN_CAMERA_PITCH_DEG, SHOWDOWN_CAMERA_FOV, 0.0)
	for slot_info in _showdown_slots:
		slot_info["revealed"] = true
		var cards: Array = slot_info["cards"]
		var targets: Array = slot_info["rest_positions"]
		for i in range(cards.size()):
			var card: Node3D = cards[i]
			card.position = targets[i]
			card.set_face_up(true)
	_stamp_showdown_verdicts(epoch)


func _clear_showdown_display() -> void:
	_kill_showdown_tween()
	_showdown_slots.clear()
	_showdown_result = {}
	if showdown_root != null:
		for child in showdown_root.get_children():
			showdown_root.remove_child(child)
			child.queue_free()
		showdown_root.visible = false


func _kill_showdown_tween() -> void:
	if _showdown_tween != null and _showdown_tween.is_valid():
		_showdown_tween.kill()
	_showdown_tween = null


# ---------------------------------------------------------------------------
# Round events and audio
# ---------------------------------------------------------------------------

func _on_round_ended(result: Dictionary) -> void:
	if controller == null:
		return
	var outcome: String = str(result.get("outcome", ""))
	var cue: String = "lose"
	if outcome == "pure_tie" or outcome == "no_winner":
		cue = "tie"
	elif int(result.get("round_winner", -1)) == GameController.HUMAN_INDEX:
		cue = "win"

	if _showdown_animating:
		_pending_round_sfx = cue
		return
	_update_dealer_marker(true)
	_sync_room_visuals()
	if audio != null:
		audio.play(cue)


func _on_sfx_requested(cue: String) -> void:
	# Shuffle and deal cues are synchronized by presentation animations when enabled.
	if (cue == "shuffle" or cue == "deal") and not bool(_settings.get("reduced_motion", false)):
		return
	if cue == "reveal" and _showdown_animating:
		return
	if audio != null:
		audio.play(cue)


# ---------------------------------------------------------------------------
# Bot pacing & room visuals
# ---------------------------------------------------------------------------

func _on_state_changed() -> void:
	_sync_room_visuals()
	_maybe_schedule_bot()


func _acting_bot_index() -> int:
	if controller == null or _dealing_active or _showdown_active:
		return -1
	if hud != null and hud.is_main_menu_open():
		return -1
	var acting: int = -1
	match controller.phase:
		GameController.PHASE_DEALER_CHOICE, GameController.PHASE_OFFER_RESPONSE:
			acting = controller.dealer_index
		GameController.PHASE_OFFERS, GameController.PHASE_CHALLENGE_DECISION:
			acting = controller.current_offerer
	return acting if acting > 0 else -1


func _sync_room_visuals() -> void:
	if room == null or controller == null:
		return
	if controller.players.size() > 1 and room.has_method("set_bot_characters"):
		var bot_ids: Array = []
		for i in range(1, controller.players.size()):
			bot_ids.append(controller.players[i].character_id)
		room.set_bot_characters(bot_ids)
	var acting: int = -1
	if not _dealing_active and not _showdown_active:
		match controller.phase:
			GameController.PHASE_DEALER_CHOICE, GameController.PHASE_OFFER_RESPONSE:
				acting = controller.dealer_index
			GameController.PHASE_OFFERS, GameController.PHASE_CHALLENGE_DECISION:
				acting = controller.current_offerer
	if room.has_method("update_seat_visuals"):
		room.update_seat_visuals(controller.players, acting, controller.dealer_index)
	# Turn the view gently toward the bot who is deciding.
	if view != null:
		var acting_bot: int = _acting_bot_index()
		if acting_bot > 0 and not bool(_settings.get("reduced_motion", false)):
			view.glance_at(room.get_seat_marker(acting_bot).global_position + Vector3(0.0, 1.95, 0.0))
		else:
			view.clear_glance()


func _maybe_schedule_bot() -> void:
	if controller == null or _bot_timer == null:
		return
	# Only the host runs bots. A client just draws what the host sends.
	if online_session != null and not online_session.is_host:
		_bot_timer.stop()
		return
	if _dealing_active or _showdown_animating or (hud != null and hud.is_main_menu_open()):
		_bot_timer.stop()
		return
	if not controller.has_pending_bot_action():
		_bot_timer.stop()
		return
	if _bot_timer.is_stopped():
		_bot_timer.start(_bot_delay_for_phase())


func _bot_delay_for_phase() -> float:
	if controller == null:
		return 0.7
	match controller.phase:
		GameController.PHASE_DEALER_CHOICE:
			return 1.1
		GameController.PHASE_TAKEOVER:
			return 0.8
		GameController.PHASE_OFFERS:
			return 0.85
		GameController.PHASE_OFFER_RESPONSE:
			return 0.95
		GameController.PHASE_CHALLENGE_DECISION:
			return 0.8
	return 0.7


func _on_bot_timer_timeout() -> void:
	_bot_timer.stop()
	if online_session != null and not online_session.is_host:
		return
	if _dealing_active or _showdown_animating or (hud != null and hud.is_main_menu_open()):
		return
	if controller != null and controller.has_pending_bot_action():
		controller.advance_bot_action()
	if not _dealing_active and not _showdown_animating and controller != null and controller.has_pending_bot_action() and _bot_timer.is_stopped():
		_bot_timer.start(_bot_delay_for_phase())


# ---------------------------------------------------------------------------
# Online play (host-authoritative rooms over the relay)
# ---------------------------------------------------------------------------

func _on_online_create_requested(profile: Dictionary) -> void:
	_leave_online()
	_save_online_profile(profile)
	online_session = OnlineSession.new()
	online_session.controller = controller
	online_session.lobby_updated.connect(_on_online_lobby_updated)
	online_session.game_ready.connect(_on_online_game_ready)
	online_session.connection_lost.connect(_on_online_connection_lost)
	online_session.chat_received.connect(_on_chat_received)
	var host_relay: Relay = online_relay_override if online_relay_override != null else SupabaseRelay.new()
	online_session.setup_host(host_relay, profile)
	controller.action_hook = Callable(online_session, "on_human_action")


func _on_online_join_requested(room_code: String, profile: Dictionary) -> void:
	_leave_online()
	_save_online_profile(profile)
	online_session = OnlineSession.new()
	online_session.controller = controller
	online_session.lobby_updated.connect(_on_online_lobby_updated)
	online_session.game_ready.connect(_on_online_game_ready)
	online_session.connection_lost.connect(_on_online_connection_lost)
	online_session.chat_received.connect(_on_chat_received)
	var client_relay: Relay = online_relay_override if online_relay_override != null else SupabaseRelay.new()
	online_session.setup_client(client_relay, room_code, profile)


func _save_online_profile(profile: Dictionary) -> void:
	var player_name: String = str(profile.get("name", _settings.get("player_name", "Player"))).strip_edges()
	if player_name == "":
		player_name = "Player"
	var character: String = str(profile.get("character", _settings.get("player_character", GameController.DEFAULT_HUMAN_CHARACTER)))
	if not GameController.character_in_menu(character):
		character = GameController.DEFAULT_HUMAN_CHARACTER
	var map_id_value: String = str(profile.get("map", _settings.get("map", DEFAULT_MAP)))
	if not MAP_IDS.has(map_id_value):
		map_id_value = DEFAULT_MAP
	_settings["player_name"] = player_name
	_settings["player_character"] = character
	_settings["map"] = map_id_value
	_settings["win_target"] = maxi(1, int(profile.get("win_target", _settings.get("win_target", GameController.WIN_TARGET))))
	_save_settings()


func _on_online_lobby_updated(info: Dictionary) -> void:
	if hud != null:
		hud.update_online_lobby(info)


func _on_online_start_requested() -> void:
	if online_session == null or not online_session.is_host or online_session.started:
		return
	if not online_session.connected:
		if hud != null:
			hud.open_online_lobby("Still connecting. Wait a moment and press Start Match again.")
		return
	_prepare_online_match_view({"map": online_session.map_id})
	if not online_session.host_start():
		if hud != null:
			hud.open_online_lobby("Could not start the match. Check the connection and try again.")


func _on_online_game_ready(info: Dictionary) -> void:
	_prepare_online_match_view(info)


## Switches the scene to the online table: chosen map, no preview, HUD in game.
## The controller is emptied first; the host starts the match next, and a
## client receives its first snapshot right after this returns.
func _prepare_online_match_view(info: Dictionary) -> void:
	var map_id: String = str(info.get("map", _settings.get("map", DEFAULT_MAP))).strip_edges().to_lower()
	if not MAP_IDS.has(map_id):
		map_id = DEFAULT_MAP
	_settings["map"] = map_id
	_save_settings()
	if view != null and view.is_looking():
		view.set_looking(false)
	if _dealing_active or _showdown_animating:
		skip_animations()
	controller.clear_state()
	_load_map(map_id)
	if room != null:
		room.clear_preview_character()
	if hud != null:
		hud.enter_online_game_view()


func _on_online_leave_requested() -> void:
	_leave_online()
	if hud != null:
		hud.close_online_lobby()
	if room != null:
		room.clear_preview_character()
	if hud != null:
		hud.show_main_menu()
	_sync_main_menu_preview()


func _on_online_connection_lost(reason: String) -> void:
	_leave_online()
	if room != null:
		room.clear_preview_character()
	if hud != null:
		hud.show_main_menu()
	_sync_main_menu_preview()
	if hud != null:
		hud.open_online_lobby(reason)


func _leave_online() -> void:
	if online_session != null:
		var old_session: OnlineSession = online_session
		online_session = null
		old_session.leave()
	if controller != null and controller.action_hook.is_valid():
		controller.action_hook = Callable()


# ---------------------------------------------------------------------------
# Phone support, quality levels, dealer idle timer and chat wiring
# ---------------------------------------------------------------------------

## True on phones and on touch-first browsers (the web export checks the
## browser touch support; desktop builds keep mouse and Esc controls).
func _detect_touch() -> bool:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var jb: Object = Engine.get_singleton("JavaScriptBridge")
		var result: Variant = jb.call("eval", "(navigator.maxTouchPoints||0) > 0 || ('ontouchstart' in window)", true)
		return bool(result)
	return OS.has_feature("mobile")


## Auto quality: weak phones (2 GB memory or 2 cores or less) get Low.
func _is_weak_device() -> bool:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var jb: Object = Engine.get_singleton("JavaScriptBridge")
		var result: Variant = jb.call("eval", "((navigator.deviceMemory||4) <= 2) || ((navigator.hardwareConcurrency||4) <= 2)", true)
		return bool(result)
	return false


## Resolves Auto / Low / High and applies it to the room, shadows, idle motion
## and frame cap. Low is for weak phones, High for strong phones and desktop.
func _apply_quality(mode: String, reduced: bool) -> void:
	var level: String = mode
	if level != "low" and level != "high":
		level = "low" if _is_weak_device() else "high"
	quality_level = level
	var low: bool = level == "low"
	if room != null and is_instance_valid(room) and room.has_method("apply_quality"):
		room.apply_quality(low)
	if world_viewport != null:
		world_viewport.positional_shadow_atlas_size = 0 if low else 1024
	if view != null:
		view.reduced_motion = reduced or low
		view.touch_look_enabled = _touch_mode
	if room != null and is_instance_valid(room) and "reduced_motion" in room:
		room.reduced_motion = reduced or low
	Engine.max_fps = 30 if low else 0


## Dealer idle timer: if the human dealer does not answer for
## dealer_idle_timeout seconds, the game acts for them so the round ends.
## Only the host (or a local single-player match) runs the timer.
func _update_dealer_idle(delta: float) -> void:
	if controller == null:
		return
	if _dealing_active or _showdown_animating:
		_dealer_idle = 0.0
		return
	if online_session != null and not online_session.is_host:
		_dealer_idle = 0.0
		return
	if hud != null and (hud.is_main_menu_open() or hud.is_menu_open()):
		return
	if not controller.human_dealer_pending():
		_dealer_idle = 0.0
		return
	_dealer_idle += delta
	if _dealer_idle >= dealer_idle_timeout:
		_dealer_idle = 0.0
		controller.auto_resolve_idle_dealer()


## One-finger drag on the 3D view turns the camera. Drags that start on a HUD
## button, slider or text box are left to that control. Returns true when the
## drag was used for looking.
func _handle_touch_look(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed:
			if hud != null and hud.is_touch_on_control(touch.position):
				_look_touch_id = -1
			else:
				_look_touch_id = touch.index
		elif touch.index == _look_touch_id:
			_look_touch_id = -1
		return false
	if event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _look_touch_id and drag.index >= 0:
			if _dealing_active or _showdown_animating:
				return false
			view.handle_screen_drag(drag.relative)
			return true
	return false


func _on_chat_submitted(text: String) -> void:
	if online_session != null and online_session.started:
		online_session.send_chat(text)
		return
	if hud != null:
		hud.show_chat_bubble(0, text)


func _on_chat_received(local_seat: int, text: String) -> void:
	if hud != null:
		hud.show_chat_bubble(local_seat, text)


# ---------------------------------------------------------------------------
# Settings and persistence
# ---------------------------------------------------------------------------

func _load_settings() -> void:
	_settings = DEFAULT_SETTINGS.duplicate(true)
	var config := ConfigFile.new()
	var loaded: bool = config.load(SETTINGS_PATH) == OK
	if loaded:
		for key in DEFAULT_SETTINGS.keys():
			if config.has_section_key("settings", key):
				_settings[key] = config.get_value("settings", key, DEFAULT_SETTINGS[key])
	# Phones start with a bigger HUD so text and buttons stay easy to read.
	if _touch_mode and not (loaded and config.has_section_key("settings", "hud_scale")):
		_settings["hud_scale"] = 1.25


func _save_settings() -> void:
	var config := ConfigFile.new()
	for key in _settings.keys():
		config.set_value("settings", key, _settings[key])
	config.save(SETTINGS_PATH)


func _on_settings_changed(settings: Dictionary) -> void:
	_apply_settings(settings, true)


func _apply_settings(settings: Dictionary, save: bool = true) -> void:
	for key in DEFAULT_SETTINGS.keys():
		if settings.has(key):
			_settings[key] = settings[key]
	var reduced: bool = bool(_settings.get("reduced_motion", false))
	if view != null:
		view.look_sensitivity = float(_settings.get("sensitivity", 0.0025))
		view.invert_y = bool(_settings.get("invert_y", false))
		view.reduced_motion = reduced
	if room != null:
		room.reduced_motion = reduced
	if reduced:
		skip_animations()
	if audio != null:
		audio.set_volume(float(_settings.get("sfx_volume", 0.7)))
		audio.set_muted(bool(_settings.get("sfx_muted", false)))
		audio.set_room_volume(float(_settings.get("room_volume", AudioScript.DEFAULT_ROOM_VOLUME)))
	if hud != null:
		hud.set_hud_scale(float(_settings.get("hud_scale", 1.0)))
		hud.set_touch_mode(_touch_mode)
	_apply_quality(str(_settings.get("quality", "auto")), reduced)
	if controller != null:
		controller.set_win_target(int(_settings.get("win_target", GameController.WIN_TARGET)))
	# The 3D pixelation is fixed by PIXEL_SHRINK and intentionally not a setting.
	if world_container != null:
		world_container.stretch_shrink = PIXEL_SHRINK
	if save:
		_save_settings()


func _on_look_mode_changed(looking: bool) -> void:
	if looking and hud != null and hud.is_menu_open():
		# The menu needs a free cursor: never capture the mouse while it is open.
		view.set_looking(false)
		return
	if hud != null:
		hud.set_looking(looking)
