extends Node3D
## Low-poly pixel observatory card room. Builds the octagonal observatory shell,
## the card table, the seats, eight casual low-poly characters (Abdeen, Iyad,
## Malek, Karim, Nour, Farida, Ziad, Youssef), Kenney Furniture Kit set dressing (CC0) and warm
## practical lighting. Game logic belongs in the match controller.

const SEAT_RADIUS := 3.95
const CARD_RADIUS := 1.78
const DEALER_MARKER_RADIUS := 1.02
const ROOM_RADIUS := 8.0
const WALL_HEIGHT := 5.6
const FURNITURE_SCALE := 2.0
const FURNITURE_DIR := "res://assets/furniture/"

## Seat angles in degrees on the XZ plane. Seat 0 (the human) sits at +Z looking
## toward -Z; seats 1..n-1 go clockwise (left, across the far side, right) and
## are gathered on the far arc so every opponent (and their cards) is visible
## from the seated camera without hiding behind the HUD or leaving the frame.
const SEAT_ANGLES: Dictionary = {
	3: [90.0, 210.0, 330.0],
	4: [90.0, 212.0, 270.0, 328.0],
	5: [90.0, 210.0, 245.0, 295.0, 330.0],
}

## Warm, slightly muted palette applied over the Kenney furniture materials so
## the furniture sits in the observatory light instead of looking like toys.
const FURNITURE_TINTS: Dictionary = {
	"wood": Color("9a6540"),
	"woodDark": Color("5e3c26"),
	"carpet": Color("8f3d42"),
	"carpetDarker": Color("63282f"),
	"metal": Color("cfa75f"),
	"metalMedium": Color("57665f"),
	"metalDark": Color("303d3b"),
	"lamp": Color("ffe7a6"),
	"plant": Color("4f8a5c"),
	"fur": Color("8a6242"),
	"_defaultMat": Color("ded1b8"),
	"paint": Color("d8ccb4"),
	"white": Color("d8ccb4"),
}

## Which character sits in each bot seat by default (keys match the character
## ids in GameController.BOT_ROSTER). set_bot_characters() swaps them per match.
const DEFAULT_CHARACTER_BY_SEAT: Array[String] = ["", "abdeen", "iyad", "malek", "karim"]
## Per-character size factor for the whole figure. Abdeen is the smallest,
## Iyad a bit bigger; the other characters stay 1.0. The factor sits on a child
## node so the figure root stays free for the folded / eliminated animation.
const CHARACTER_BODY_SCALE: Dictionary = {
	"abdeen": 0.86,
	"iyad": 1.1,
}
const CHARACTER_CHAIR_SCALE: Dictionary = {
	"abdeen": 1.86,
	"iyad": 2.02,
	"malek": 2.02,
	"karim": 2.0,
	"nour": 1.92,
	"farida": 1.9,
	"ziad": 2.04,
	"youssef": 2.0,
}

var seat_markers: Array[Marker3D] = []
var card_areas: Array[Marker3D] = []
var bot_figures: Array[Node3D] = []
var reduced_motion: bool = false
## Low quality (weak phones): no shadows, fewer lamps, background Crowd hidden.
var low_quality: bool = false
var _table_spot: OmniLight3D = null
var _box_materials: Dictionary = {}
var _low_hide_nodes: Array[MeshInstance3D] = []
var _merged_nodes: Array[MeshInstance3D] = []

var _seat_count: int = 4
var _acting_index: int = -1
var _showdown_mode: bool = false
var _idle_time: float = 0.0
var _chip_stacks: Array[Node3D] = []
var _preview_character: Node3D = null
var _bot_chair_holders: Array[Node3D] = []
var _bot_character_ids: Dictionary = {}
var _furniture_materials: Dictionary = {}
var _glb_cache: Dictionary = {}
var _lamp_lights: Array[Dictionary] = []


func _ready() -> void:
	_build_room_shell()
	_build_table()
	_build_furniture()
	_build_seats()
	_build_windows()
	_build_wall_art()
	_build_decor()
	set_player_count(4)
	_merge_static_boxes()


func set_player_count(count: int) -> void:
	_seat_count = clampi(count, 3, 5)
	var angles: Array = SEAT_ANGLES[_seat_count]
	for index in range(5):
		var is_active := index < _seat_count
		var angle: float = deg_to_rad(float(angles[index])) if is_active else PI * 0.5 + float(index) * 0.35
		seat_markers[index].visible = is_active
		card_areas[index].visible = is_active
		bot_figures[index].visible = is_active and index > 0
		seat_markers[index].position = Vector3(cos(angle) * SEAT_RADIUS, 0.0, sin(angle) * SEAT_RADIUS)
		seat_markers[index].rotation.y = PI * 0.5 - angle
		card_areas[index].position = Vector3(cos(angle) * CARD_RADIUS, 1.40, sin(angle) * CARD_RADIUS)
		card_areas[index].rotation.y = PI * 0.5 - angle
		if index < _chip_stacks.size() and _chip_stacks[index] != null:
			_chip_stacks[index].visible = is_active and not _showdown_mode
			var chip_angle := angle - 0.46 if index == 0 else angle + 0.24
			var chip_radius := CARD_RADIUS + (0.24 if index == 0 else 0.14)
			_chip_stacks[index].position = Vector3(cos(chip_angle) * chip_radius, 1.276, sin(chip_angle) * chip_radius)


## Shows a character model in the room for the main menu picker (turns to face
## the player's seat camera). Pass an empty id to remove it.
func show_preview_character(character_id: String, at: Vector3 = Vector3(2.35, 0.0, 2.2), yaw_deg: float = 180.0) -> void:
	clear_preview_character()
	if character_id == "":
		return
	var node := Node3D.new()
	node.name = "PreviewCharacter"
	add_child(node)
	_build_character_by_id(node, character_id)
	node.position = at
	node.rotation.y = deg_to_rad(yaw_deg)
	_preview_character = node


func clear_preview_character() -> void:
	if _preview_character != null and is_instance_valid(_preview_character):
		_preview_character.queue_free()
	_preview_character = null


func get_seat_marker(index: int) -> Marker3D:
	return seat_markers[clampi(index, 0, seat_markers.size() - 1)]


func get_card_area(index: int) -> Marker3D:
	return card_areas[clampi(index, 0, card_areas.size() - 1)]


func get_bot_plate_world_position(index: int) -> Vector3:
	var seat: Marker3D = get_seat_marker(index)
	return seat.global_position + Vector3(0.0, 2.72, 0.0)


func get_dealer_marker_position(dealer_index: int) -> Vector3:
	var angles: Array = SEAT_ANGLES.get(_seat_count, SEAT_ANGLES[4])
	var safe_idx: int = clampi(dealer_index, 0, angles.size() - 1)
	var angle: float = deg_to_rad(float(angles[safe_idx]))
	var radius: float = 0.94 if safe_idx == 0 else DEALER_MARKER_RADIUS
	return Vector3(cos(angle) * radius, 1.280, sin(angle) * radius)


func set_showdown_mode(active: bool) -> void:
	_showdown_mode = active
	for index in range(_chip_stacks.size()):
		if _chip_stacks[index] != null:
			_chip_stacks[index].visible = (index < _seat_count) and not active


func update_seat_visuals(seats: Array, acting_index: int, _dealer_index: int) -> void:
	_acting_index = acting_index
	for index in range(mini(seats.size(), 5)):
		var seat: Variant = seats[index]
		if index < _chip_stacks.size() and _chip_stacks[index] != null:
			_update_chip_stack(_chip_stacks[index], int(seat.bankroll), bool(seat.eliminated))
		if index == 0 or index >= bot_figures.size():
			continue
		var bot: Node3D = bot_figures[index]
		if bool(seat.eliminated):
			bot.scale = Vector3(0.92, 0.85, 0.92)
		elif bool(seat.folded):
			bot.scale = Vector3(0.97, 0.95, 0.97)
		else:
			bot.scale = Vector3.ONE


func _update_chip_stack(stack_node: Node3D, bankroll: int, eliminated: bool) -> void:
	stack_node.visible = not eliminated and not _showdown_mode
	if eliminated:
		return
	var ratio: float = clampf(log(maxf(float(bankroll), 1000.0) / 1000.0) / log(10000.0), 0.15, 1.0)
	var columns: Array = stack_node.get_children()
	for i in range(columns.size()):
		var col: MeshInstance3D = columns[i] as MeshInstance3D
		if col == null:
			continue
		var col_scale: float = clampf(ratio * (1.15 - float(i) * 0.22), 0.15, 1.2)
		col.scale.y = col_scale
		col.position.y = 0.065 * col_scale


func _process(delta: float) -> void:
	# Gentle warm flicker on the practical lamps so the room feels lived in.
	for entry in _lamp_lights:
		var light: OmniLight3D = entry["light"]
		if light == null or not is_instance_valid(light):
			continue
		if reduced_motion:
			light.light_energy = float(entry["energy"])
			continue
		var seed_phase: float = float(entry["phase"])
		var flicker: float = 0.92 + 0.08 * sin(_idle_time * 5.3 + seed_phase) + 0.035 * sin(_idle_time * 11.7 + seed_phase * 2.1)
		light.light_energy = float(entry["energy"]) * flicker

	if reduced_motion:
		for index in range(1, bot_figures.size()):
			var bot: Node3D = bot_figures[index]
			if bot != null:
				bot.position = Vector3.ZERO
				bot.rotation.x = 0.0
		return
	_idle_time += delta
	for index in range(1, bot_figures.size()):
		var bot: Node3D = bot_figures[index]
		if bot == null or not bot.visible:
			continue
		var is_acting: bool = index == _acting_index
		var bob_amp: float = 0.024 if is_acting else 0.010
		var bob_speed: float = 3.2 if is_acting else 1.4
		var phase: float = _idle_time * bob_speed + float(index) * 1.35
		bot.position.y = sin(phase) * bob_amp
		var target_lean: float = -0.09 if is_acting else 0.0
		bot.rotation.x = lerpf(bot.rotation.x, target_lean, clampf(delta * 6.0, 0.0, 1.0))


# ---------------------------------------------------------------------------
# Room shell
# ---------------------------------------------------------------------------

func _build_room_shell() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("0b1723")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("8aa6b4")
	environment.ambient_light_energy = 0.56
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.06
	world.environment = environment
	add_child(world)

	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = ROOM_RADIUS
	floor_mesh.bottom_radius = ROOM_RADIUS
	floor_mesh.height = 0.3
	floor_mesh.radial_segments = 8
	_add_mesh(self, "Octagonal floor", floor_mesh, Vector3(0.0, -0.16, 0.0), Color("332b26"))

	var ceiling_mesh := CylinderMesh.new()
	ceiling_mesh.top_radius = ROOM_RADIUS
	ceiling_mesh.bottom_radius = ROOM_RADIUS
	ceiling_mesh.height = 0.20
	ceiling_mesh.radial_segments = 8
	_add_mesh(self, "Octagonal ceiling", ceiling_mesh, Vector3(0.0, WALL_HEIGHT, 0.0), Color("1b2229"))

	var wall_width := 2.0 * ROOM_RADIUS * tan(PI / 8.0) + 0.08
	for side in range(8):
		var angle := float(side) * TAU / 8.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var wall := _add_box(
			self,
			"Wall_%d" % side,
			Vector3(wall_width, WALL_HEIGHT, 0.32),
			outward * ROOM_RADIUS + Vector3(0.0, WALL_HEIGHT * 0.5, 0.0),
			Color("22343e")
		)
		wall.rotation.y = PI * 0.5 - angle

		# Wooden wainscot, chair rail and baseboard around the whole room.
		var yaw := PI * 0.5 - angle
		var base := _add_box(
			self,
			"Baseboard_%d" % side,
			Vector3(wall_width - 0.12, 0.24, 0.16),
			outward * (ROOM_RADIUS - 0.22) + Vector3(0.0, 0.12, 0.0),
			Color("3a2819")
		)
		base.rotation.y = yaw
		var wainscot := _add_box(
			self,
			"Wainscot_%d" % side,
			Vector3(wall_width - 0.14, 1.00, 0.10),
			outward * (ROOM_RADIUS - 0.20) + Vector3(0.0, 0.72, 0.0),
			Color("4c3423")
		)
		wainscot.rotation.y = yaw
		for panel_idx in range(4):
			var along: float = (float(panel_idx) - 1.5) * (wall_width * 0.235)
			var tangent := Vector3(-outward.z, 0.0, outward.x)
			var panel := _add_box(
				self,
				"WainscotPanel_%d_%d" % [side, panel_idx],
				Vector3(wall_width * 0.205, 0.74, 0.05),
				outward * (ROOM_RADIUS - 0.24) + tangent * along + Vector3(0.0, 0.72, 0.0),
				Color("5e422c")
			)
			panel.rotation.y = yaw
		var rail := _add_box(
			self,
			"ChairRail_%d" % side,
			Vector3(wall_width - 0.08, 0.11, 0.20),
			outward * (ROOM_RADIUS - 0.24) + Vector3(0.0, 1.24, 0.0),
			Color("7a5636")
		)
		rail.rotation.y = yaw

	# Dark timber corner posts.
	for corner in range(8):
		var corner_angle := (float(corner) + 0.5) * TAU / 8.0
		var corner_dir := Vector3(cos(corner_angle), 0.0, sin(corner_angle))
		var post := _add_box(
			self,
			"CornerPost_%d" % corner,
			Vector3(0.30, WALL_HEIGHT, 0.30),
			corner_dir * (ROOM_RADIUS - 0.24) + Vector3(0.0, WALL_HEIGHT * 0.5, 0.0),
			Color("33231a")
		)
		post.rotation.y = PI * 0.5 - corner_angle

	# Ceiling rafters radiating from a central boss.
	for rafter in range(8):
		var rafter_angle := (float(rafter) + 0.5) * TAU / 8.0
		var rafter_dir := Vector3(cos(rafter_angle), 0.0, sin(rafter_angle))
		var beam := _add_box(
			self,
			"CeilingRafter_%d" % rafter,
			Vector3(0.24, 0.20, ROOM_RADIUS * 1.06),
			rafter_dir * (ROOM_RADIUS * 0.52) + Vector3(0.0, 5.42, 0.0),
			Color("2b2019")
		)
		beam.rotation.y = PI * 0.5 - rafter_angle
	var boss_mesh := CylinderMesh.new()
	boss_mesh.top_radius = 1.05
	boss_mesh.bottom_radius = 1.25
	boss_mesh.height = 0.34
	boss_mesh.radial_segments = 8
	_add_mesh(self, "Ceiling boss", boss_mesh, Vector3(0.0, 5.40, 0.0), Color("33261d"))

	# Cool night-window fill (no shadows so the sealed roof does not black it out).
	var cool_fill := DirectionalLight3D.new()
	cool_fill.name = "Cool window fill"
	cool_fill.rotation_degrees = Vector3(-32.0, -28.0, 0.0)
	cool_fill.light_color = Color("93b2dc")
	cool_fill.light_energy = 0.40
	cool_fill.shadow_enabled = false
	add_child(cool_fill)

	# Warm lamp over the card table, with pixelated shadows from the low-res shadow atlas.
	_table_spot = OmniLight3D.new()
	var table_spot: OmniLight3D = _table_spot
	table_spot.name = "Warm card table light"
	table_spot.position = Vector3(0.0, 4.55, 0.0)
	table_spot.light_color = Color("ffc674")
	table_spot.light_energy = 2.35
	table_spot.omni_range = 11.0
	table_spot.shadow_enabled = true
	table_spot.shadow_bias = 0.08
	add_child(table_spot)

	var lamp_shape := CylinderMesh.new()
	lamp_shape.top_radius = 0.80
	lamp_shape.bottom_radius = 0.38
	lamp_shape.height = 0.38
	lamp_shape.radial_segments = 8
	_add_mesh(self, "Geometric lamp shade", lamp_shape, Vector3(0.0, 5.16, 0.0), Color("b98c52"), 0.0)
	_add_mesh(self, "Lamp glow inner", lamp_shape, Vector3(0.0, 5.13, 0.0), Color("ffcf7d"), 0.8).scale = Vector3(0.86, 0.8, 0.86)
	var lamp_cap_mesh := CylinderMesh.new()
	lamp_cap_mesh.top_radius = 0.40
	lamp_cap_mesh.bottom_radius = 0.40
	lamp_cap_mesh.height = 0.08
	lamp_cap_mesh.radial_segments = 8
	_add_mesh(self, "Lamp brass ring", lamp_cap_mesh, Vector3(0.0, 4.99, 0.0), Color("e0b25c"))
	_add_box(self, "Lamp stem", Vector3(0.09, 0.50, 0.09), Vector3(0.0, 5.50, 0.0), Color("a17d4d"))


func _build_table() -> void:
	var table_base := CylinderMesh.new()
	table_base.top_radius = 2.67
	table_base.bottom_radius = 2.67
	table_base.height = 0.30
	table_base.radial_segments = 10
	_add_mesh(self, "Walnut table rim", table_base, Vector3(0.0, 1.04, 0.0), Color("6a452c"))

	# Brass trim band just under the rim so the table reads as crafted furniture.
	var trim_mesh := CylinderMesh.new()
	trim_mesh.top_radius = 2.69
	trim_mesh.bottom_radius = 2.69
	trim_mesh.height = 0.06
	trim_mesh.radial_segments = 10
	_add_mesh(self, "Table brass band", trim_mesh, Vector3(0.0, 1.09, 0.0), Color("b58d4d"))

	var felt := CylinderMesh.new()
	felt.top_radius = 2.53
	felt.bottom_radius = 2.53
	felt.height = 0.09
	felt.radial_segments = 10
	_add_mesh(self, "Emerald felt", felt, Vector3(0.0, 1.23, 0.0), Color("1f5546"))

	var underside := CylinderMesh.new()
	underside.top_radius = 2.42
	underside.bottom_radius = 1.75
	underside.height = 0.88
	underside.radial_segments = 8
	_add_mesh(self, "Octagonal table pedestal", underside, Vector3(0.0, 0.48, 0.0), Color("4a301e"))

	var foot_mesh := CylinderMesh.new()
	foot_mesh.top_radius = 1.90
	foot_mesh.bottom_radius = 2.05
	foot_mesh.height = 0.14
	foot_mesh.radial_segments = 8
	_add_mesh(self, "Table pedestal foot", foot_mesh, Vector3(0.0, 0.07, 0.0), Color("3a2517"))

	# Subtle flush center felt inlay so nothing obstructs showdown cards.
	var inlay := CylinderMesh.new()
	inlay.top_radius = 0.55
	inlay.bottom_radius = 0.55
	inlay.height = 0.004
	inlay.radial_segments = 10
	_add_mesh(self, "CenterFeltInlay", inlay, Vector3(0.0, 1.276, 0.0), Color("1a493c"))

	var card_area_root := Node3D.new()
	card_area_root.name = "CardAreas"
	add_child(card_area_root)
	for index in range(5):
		var marker := Marker3D.new()
		marker.name = "CardArea_%d" % index
		card_area_root.add_child(marker)
		card_areas.append(marker)


# ---------------------------------------------------------------------------
# Kenney furniture set dressing
# ---------------------------------------------------------------------------

func _build_furniture() -> void:
	var root := Node3D.new()
	root.name = "Furniture"
	add_child(root)

	# Large round rug uniting the table and seats.
	_place_glb(root, "rugRound", Vector3(0.0, 0.0, 0.0), 0.0, 3.35, 0.012)

	# --- Far wall: bookcases framing the north window + a lamp vignette under it.
	_place_glb(root, "bookcaseClosedWide", Vector3(-2.72, 0.0, -7.34), 0.0, FURNITURE_SCALE)
	_place_glb(root, "bookcaseOpen", Vector3(-1.62, 0.0, -7.40), 0.0, FURNITURE_SCALE)
	_place_glb(root, "bookcaseOpen", Vector3(1.62, 0.0, -7.40), 0.0, FURNITURE_SCALE)
	_place_glb(root, "bookcaseClosedWide", Vector3(2.72, 0.0, -7.34), 0.0, FURNITURE_SCALE)
	_place_glb(root, "plantSmall2", Vector3(-2.62, 0.0, -7.36), 20.0, 1.7, 1.58)
	_place_glb(root, "books", Vector3(-3.08, 0.0, -7.30), -14.0, 1.7, 1.58)
	_place_glb(root, "plantSmall1", Vector3(2.40, 0.0, -7.36), 40.0, 1.6, 1.58)
	_place_glb(root, "books", Vector3(3.05, 0.0, -7.28), 18.0, 1.8, 1.58)

	_place_glb(root, "sideTableDrawers", Vector3(0.0, 0.0, -7.22), 0.0, FURNITURE_SCALE)
	_place_glb(root, "lampRoundTable", Vector3(-0.30, 0.0, -7.22), 0.0, FURNITURE_SCALE, 0.76)
	_place_glb(root, "books", Vector3(0.16, 0.0, -7.12), 24.0, 1.9, 0.76)
	_place_glb(root, "radio", Vector3(0.36, 0.0, -7.30), -8.0, 1.7, 0.76)
	_add_lamp_light(root, Vector3(-0.30, 1.34, -7.05), Color("ffbf6a"), 1.05, 4.2, 0.4)

	# --- Far-left nook: reading chair, floor lamp, plant, side table.
	_place_glb(root, "rugRounded", Vector3(-4.45, 0.0, -4.65), 43.0, 1.6, 0.012)
	_place_glb(root, "loungeChair", Vector3(-4.35, 0.0, -4.95), 41.0, FURNITURE_SCALE)
	_place_glb(root, "lampRoundFloor", Vector3(-5.35, 0.0, -5.20), 41.0, FURNITURE_SCALE)
	_place_glb(root, "pottedPlant", Vector3(-5.95, 0.0, -4.35), 120.0, 2.25)
	_place_glb(root, "sideTable", Vector3(-3.45, 0.0, -6.10), 28.0, FURNITURE_SCALE)
	_place_glb(root, "plantSmall3", Vector3(-3.45, 0.0, -6.10), 0.0, 1.7, 0.76)
	_add_lamp_light(root, Vector3(-5.30, 1.50, -5.05), Color("ffbd66"), 1.15, 5.0, 1.7)

	# --- Far-right nook: relaxed lounge chair, floor lamp, plant, drawer table.
	_place_glb(root, "rugSquare", Vector3(4.45, 0.0, -4.65), -43.0, 1.75, 0.012)
	_place_glb(root, "loungeChairRelax", Vector3(4.30, 0.0, -4.85), -42.0, FURNITURE_SCALE)
	_place_glb(root, "lampRoundFloor", Vector3(5.35, 0.0, -5.10), -42.0, FURNITURE_SCALE)
	_place_glb(root, "pottedPlant", Vector3(5.95, 0.0, -4.30), -120.0, 2.25)
	_place_glb(root, "sideTableDrawers", Vector3(3.35, 0.0, -6.20), -30.0, FURNITURE_SCALE)
	_place_glb(root, "lampSquareTable", Vector3(3.30, 0.0, -6.24), -30.0, 1.6, 0.76)
	_place_glb(root, "books", Vector3(3.62, 0.0, -5.98), -20.0, 1.6, 0.76)
	_add_lamp_light(root, Vector3(3.30, 1.36, -6.08), Color("ffbd66"), 0.95, 4.2, 2.6)

	# --- East wall: sofa reading area with coffee table and rug.
	_place_glb(root, "rugRectangle", Vector3(5.85, 0.0, 0.75), -94.0, 1.45, 0.012)
	_place_glb(root, "loungeSofa", Vector3(6.98, 0.0, 0.75), -96.0, FURNITURE_SCALE)
	_place_glb(root, "tableCoffee", Vector3(5.45, 0.0, 0.75), -96.0, 1.9)
	_place_glb(root, "pillow", Vector3(6.92, 0.0, 0.18), -104.0, 1.8, 0.58)
	_place_glb(root, "pillowBlue", Vector3(6.92, 0.0, 1.36), -84.0, 1.8, 0.58)
	_place_glb(root, "kitchenCabinetDrawer", Vector3(7.05, 0.0, -1.35), -96.0, FURNITURE_SCALE)
	_place_glb(root, "radio", Vector3(7.05, 0.0, -1.30), -90.0, 1.7, 0.90)
	_place_glb(root, "books", Vector3(6.82, 0.0, -1.02), -80.0, 1.8, 0.90)
	_place_glb(root, "plantSmall1", Vector3(7.12, 0.0, -1.66), 30.0, 1.7, 0.90)
	_place_glb(root, "lampRoundFloor", Vector3(7.08, 0.0, 2.60), -100.0, FURNITURE_SCALE)
	_add_lamp_light(root, Vector3(7.00, 1.50, 2.58), Color("ffbd66"), 0.95, 4.6, 3.5)
	_place_glb(root, "sideTable", Vector3(6.78, 0.0, 3.35), -110.0, FURNITURE_SCALE)
	_place_glb(root, "plantSmall3", Vector3(6.78, 0.0, 3.35), 0.0, 1.7, 0.76)

	# --- West wall: writing desk, radio and books, bookcase, teddy bear, bench.
	_place_glb(root, "desk", Vector3(-6.72, 0.0, -2.55), 69.0, FURNITURE_SCALE)
	_place_glb(root, "lampSquareTable", Vector3(-6.95, 0.0, -2.95), 69.0, 1.55, 0.76)
	_place_glb(root, "radio", Vector3(-6.52, 0.0, -2.42), 72.0, 1.6, 0.76)
	_place_glb(root, "books", Vector3(-6.32, 0.0, -2.86), 70.0, 1.9, 0.76)
	_add_lamp_light(root, Vector3(-6.66, 1.30, -2.76), Color("ffbe69"), 0.95, 3.8, 4.4)
	_place_glb(root, "chair", Vector3(-5.92, 0.0, -2.12), 249.0, FURNITURE_SCALE)
	_place_glb(root, "bookcaseClosedWide", Vector3(-7.18, 0.0, 0.40), 87.0, FURNITURE_SCALE)
	_place_glb(root, "plantSmall2", Vector3(-7.18, 0.0, 0.20), 15.0, 1.7, 1.58)
	_place_glb(root, "benchCushion", Vector3(-7.02, 0.0, 1.85), 76.0, FURNITURE_SCALE)
	_place_glb(root, "bear", Vector3(-6.30, 0.0, 1.28), 64.0, 2.0)
	_place_glb(root, "books", Vector3(-6.62, 0.0, 0.86), 24.0, 2.1, 0.02)

	# --- Behind the player: coat racks, window bench with cushion, mat, plant.
	_place_glb(root, "rugDoormat", Vector3(0.0, 0.0, 6.15), 0.0, 2.6, 0.012)
	_place_glb(root, "benchCushion", Vector3(1.20, 0.0, 7.06), 180.0, FURNITURE_SCALE)
	_place_glb(root, "pillow", Vector3(1.20, 0.0, 6.94), 0.0, 1.7, 0.58)
	_place_glb(root, "coatRackStanding", Vector3(3.95, 0.0, 5.55), 145.0, FURNITURE_SCALE)
	_place_glb(root, "coatRackStanding", Vector3(-3.95, 0.0, 5.55), 215.0, FURNITURE_SCALE)
	_place_glb(root, "pottedPlant", Vector3(-2.65, 0.0, 6.95), 170.0, 2.25)
	_place_glb(root, "loungeSofaLong", Vector3(-0.15, 0.0, 7.25), 180.0, FURNITURE_SCALE)
	_place_glb(root, "pillowBlue", Vector3(-0.70, 0.0, 7.20), 170.0, 1.8, 0.58)
	_place_glb(root, "speakerSmall", Vector3(3.05, 0.0, 7.05), 160.0, 2.0)


func _place_glb(parent: Node3D, file: String, pos: Vector3, yaw_deg: float, scale_factor: float = FURNITURE_SCALE, y: float = 0.0) -> Node3D:
	if not _glb_cache.has(file):
		_glb_cache[file] = load(FURNITURE_DIR + file + ".glb")
	var packed: PackedScene = _glb_cache[file]
	if packed == null:
		return null
	var holder := Node3D.new()
	holder.name = "%s_%s" % [file, str(parent.get_child_count())]
	parent.add_child(holder)
	var model: Node3D = packed.instantiate()
	holder.add_child(model)
	# Center the model on its footprint and rest its base on the floor.
	var bounds: AABB = _model_aabb(model)
	var center: Vector3 = bounds.get_center()
	model.position -= Vector3(center.x, bounds.position.y, center.z)
	_tint_model_materials(model)
	holder.position = Vector3(pos.x, y, pos.z)
	holder.rotation.y = deg_to_rad(yaw_deg)
	holder.scale = Vector3.ONE * scale_factor
	return holder


func _model_aabb(node: Node3D) -> AABB:
	var acc: Array = [null]
	_collect_aabb(node, Transform3D.IDENTITY, acc)
	if acc[0] == null:
		return AABB(Vector3(-0.25, 0.0, -0.25), Vector3(0.5, 0.5, 0.5))
	return acc[0]


func _collect_aabb(node: Node3D, parent_xf: Transform3D, acc: Array) -> void:
	var xf: Transform3D = parent_xf * node.transform
	if node is MeshInstance3D:
		var mesh_inst: MeshInstance3D = node as MeshInstance3D
		var box: AABB = xf * mesh_inst.get_aabb()
		acc[0] = box if acc[0] == null else (acc[0] as AABB).merge(box)
	for child in node.get_children():
		if child is Node3D:
			_collect_aabb(child as Node3D, xf, acc)


func _tint_model_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_inst: MeshInstance3D = node as MeshInstance3D
		if mesh_inst.mesh != null:
			for surface in range(mesh_inst.mesh.get_surface_count()):
				var orig: Material = mesh_inst.mesh.surface_get_material(surface)
				var mat_name: String = orig.resource_name if orig != null else ""
				mesh_inst.set_surface_override_material(surface, _furniture_material(mat_name, orig))
	for child in node.get_children():
		_tint_model_materials(child)


func _furniture_material(mat_name: String, orig: Material) -> StandardMaterial3D:
	if _furniture_materials.has(mat_name):
		return _furniture_materials[mat_name]
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 0.9
	if FURNITURE_TINTS.has(mat_name):
		mat.albedo_color = FURNITURE_TINTS[mat_name]
	elif orig is StandardMaterial3D:
		mat.albedo_color = (orig as StandardMaterial3D).albedo_color
	else:
		mat.albedo_color = Color("d8ccb4")
	if mat_name.begins_with("metal"):
		mat.metallic = 0.3
		mat.roughness = 0.55
	if mat_name == "lamp":
		mat.emission_enabled = true
		mat.emission = Color("ffd27a")
		mat.emission_energy_multiplier = 1.15
	_furniture_materials[mat_name] = mat
	return mat


func _add_lamp_light(parent: Node3D, pos: Vector3, color: Color, energy: float, light_range: float, phase: float) -> void:
	var light := OmniLight3D.new()
	light.name = "LampLight_%d" % _lamp_lights.size()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	parent.add_child(light)
	_lamp_lights.append({"light": light, "energy": energy, "phase": phase})


# ---------------------------------------------------------------------------
# Seats, chairs and characters
# ---------------------------------------------------------------------------

func _build_seats() -> void:
	var seat_root := Node3D.new()
	seat_root.name = "Seats"
	add_child(seat_root)
	var chips_root := Node3D.new()
	chips_root.name = "ChipStacks"
	add_child(chips_root)
	var bot_colors := [Color("d96d54"), Color("d8a642"), Color("8f78c9"), Color("6caa73")]
	_chip_stacks.clear()

	for index in range(5):
		var seat := Marker3D.new()
		seat.name = "Seat_%d" % index
		seat_root.add_child(seat)
		seat_markers.append(seat)

		var chip_accent: Color = Color("47b9c7") if index == 0 else bot_colors[index - 1]
		_chip_stacks.append(_build_chip_stack(chips_root, index, chip_accent))

		if index == 0:
			# The camera sits in this chair; the seat is pushed slightly back.
			_add_player_chair(seat)
			var placeholder := Node3D.new()
			placeholder.name = "PlayerSeatPlaceholder"
			placeholder.visible = false
			seat.add_child(placeholder)
			bot_figures.append(placeholder)
			continue

		var bot := Node3D.new()
		bot.name = "BotFigure_%d" % index
		seat.add_child(bot)
		bot_figures.append(bot)
		_add_bot_chair(seat, index)
		_build_character(bot, index)


func _add_player_chair(seat: Marker3D) -> void:
	# Chair models face +Z; seats face local -Z toward the table, so flip them.
	var packed: PackedScene = load(FURNITURE_DIR + "chairCushion.glb")
	if packed == null:
		return
	var chair: Node3D = packed.instantiate()
	var holder := Node3D.new()
	holder.name = "PlayerChair"
	holder.position = Vector3(0.0, 0.0, 0.34)
	holder.rotation.y = PI
	holder.scale = Vector3.ONE * FURNITURE_SCALE
	seat.add_child(holder)
	holder.add_child(chair)
	var bounds: AABB = _model_aabb(chair)
	chair.position -= Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	_tint_model_materials(chair)


## Gives each bot seat a character id. Seats whose character changed are
## rebuilt; the chair size follows the character. Extra ids beyond four are
## ignored (a table has at most four bots).
func set_bot_characters(ids: Array) -> void:
	for index in range(1, 5):
		var wanted: String = str(ids[index - 1]) if index - 1 < ids.size() and str(ids[index - 1]) != "" else DEFAULT_CHARACTER_BY_SEAT[index]
		if str(_bot_character_ids.get(index, "")) == wanted:
			continue
		_bot_character_ids[index] = wanted
		if index >= bot_figures.size():
			continue
		var bot: Node3D = bot_figures[index]
		for child in bot.get_children():
			bot.remove_child(child)
			child.queue_free()
		bot.position = Vector3.ZERO
		bot.rotation.x = 0.0
		bot.scale = Vector3.ONE
		_build_character_by_id(bot, wanted)
		if index < _bot_chair_holders.size() and _bot_chair_holders[index] != null:
			_bot_chair_holders[index].scale = Vector3.ONE * float(CHARACTER_CHAIR_SCALE.get(wanted, FURNITURE_SCALE))


func _add_bot_chair(seat: Marker3D, seat_index: int) -> void:
	var options := ["chairCushion", "chairRounded", "chair", "stoolBarSquare", "chairCushion"]
	var file: String = options[clampi(seat_index, 0, options.size() - 1)]
	var chair_file := file if file != "stoolBarSquare" else "stoolBar"
	var packed: PackedScene = load(FURNITURE_DIR + chair_file + ".glb")
	if packed == null:
		return
	var chair: Node3D = packed.instantiate()
	var holder := Node3D.new()
	holder.name = "BotChair_%d" % seat_index
	holder.rotation.y = PI
	var chair_id: String = str(_bot_character_ids.get(seat_index, DEFAULT_CHARACTER_BY_SEAT[clampi(seat_index, 0, 4)]))
	holder.scale = Vector3.ONE * float(CHARACTER_CHAIR_SCALE.get(chair_id, FURNITURE_SCALE))
	seat.add_child(holder)
	holder.add_child(chair)
	var bounds: AABB = _model_aabb(chair)
	chair.position -= Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	_tint_model_materials(chair)
	while _bot_chair_holders.size() <= seat_index:
		_bot_chair_holders.append(null)
	_bot_chair_holders[seat_index] = holder


func _build_character(parent: Node3D, seat_index: int) -> void:
	var id: String = str(_bot_character_ids.get(seat_index, DEFAULT_CHARACTER_BY_SEAT[clampi(seat_index, 0, 4)]))
	_build_character_by_id(parent, id)


func _build_character_by_id(parent: Node3D, character_id: String) -> void:
	var figure := Node3D.new()
	figure.name = "Figure"
	figure.scale = Vector3.ONE * float(CHARACTER_BODY_SCALE.get(character_id, 1.0))
	parent.add_child(figure)
	match character_id:
		"iyad":
			_build_iyad(figure)
		"malek":
			_build_malek(figure)
		"karim":
			_build_karim(figure)
		"nour":
			_build_nour(figure)
		"farida":
			_build_farida(figure)
		"ziad":
			_build_ziad(figure)
		"youssef":
			_build_youssef(figure)
		_:
			_build_abdeen(figure)


## Abdeen: jacket over a hoodie with the hood up, long dark hair brushed
## forward over the forehead, light goatee.
func _build_abdeen(p: Node3D) -> void:
	var skin := Color("c79a76")
	var skin_dark := Color("ab7f5e")
	var jacket := Color("4a4f5c")
	var jacket_dark := Color("3a3e48")
	var hoodie := Color("2f3a4a")
	var hood := Color("3b4859")
	var hood_dark := Color("2c3646")
	var hair := Color("241b17")
	var goatee := Color("5a4234")
	var jeans := Color("2c3440")
	var shirt := Color("d9d2c0")
	for side in [-1.0, 1.0]:
		_add_box(p, "Thigh", Vector3(0.22, 0.22, 0.58), Vector3(0.17 * side, 0.62, -0.10), jeans)
		_add_box_r(p, "UpperArm", Vector3(0.21, 0.50, 0.25), Vector3(0.45 * side, 1.44, 0.0), jacket, Vector3(0.0, 0.0, 7.0 * side))
		_add_box_r(p, "Forearm", Vector3(0.20, 0.42, 0.23), Vector3(0.46 * side, 1.00, -0.11), jacket_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(p, "Cuff", Vector3(0.22, 0.06, 0.25), Vector3(0.46 * side, 0.86, -0.25), hoodie)
		_add_box(p, "Hand", Vector3(0.16, 0.15, 0.16), Vector3(0.46 * side, 0.79, -0.31), skin)
		_add_box(p, "Ear", Vector3(0.05, 0.10, 0.10), Vector3(0.225 * side, 2.0, 0.0), skin_dark)
		_add_box(p, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.09 * side, 2.04, -0.20), Color("1b1a1c"))
		_add_box(p, "Brow", Vector3(0.11, 0.03, 0.03), Vector3(0.09 * side, 2.105, -0.205), hair)
		_add_box(p, "HoodSide", Vector3(0.10, 0.52, 0.54), Vector3(0.25 * side, 2.02, 0.03), hood)
		_add_box(p, "HoodRim", Vector3(0.08, 0.46, 0.10), Vector3(0.19 * side, 2.0, -0.245), hood_dark)
		_add_box_r(p, "FringeSide", Vector3(0.12, 0.20, 0.07), Vector3(0.13 * side, 2.13, -0.235), hair, Vector3(0.0, 0.0, -10.0 * side))
		_add_box(p, "SideHair", Vector3(0.07, 0.26, 0.22), Vector3(0.205 * side, 1.92, -0.07), hair)
		_add_box(p, "CollarSide", Vector3(0.12, 0.16, 0.09), Vector3(0.20 * side, 1.66, -0.15), hoodie)
		_add_box(p, "Lapel", Vector3(0.10, 0.40, 0.04), Vector3(0.19 * side, 1.45, -0.195), jacket_dark)
		_add_box(p, "Drawstring", Vector3(0.025, 0.22, 0.03), Vector3(0.05 * side, 1.50, -0.215), shirt)
	_add_box(p, "Torso", Vector3(0.62, 0.88, 0.38), Vector3(0.0, 1.30, 0.02), hoodie)
	_add_box(p, "JacketBack", Vector3(0.74, 0.90, 0.18), Vector3(0.0, 1.30, 0.14), jacket)
	_add_box(p, "JacketFrontL", Vector3(0.18, 0.88, 0.06), Vector3(-0.26, 1.30, -0.18), jacket)
	_add_box(p, "JacketFrontR", Vector3(0.18, 0.88, 0.06), Vector3(0.26, 1.30, -0.18), jacket)
	_add_box(p, "Pocket", Vector3(0.34, 0.16, 0.05), Vector3(0.0, 1.06, -0.19), hood_dark)
	_add_box(p, "Neck", Vector3(0.16, 0.14, 0.16), Vector3(0.0, 1.80, 0.0), skin_dark)
	_add_box(p, "Head", Vector3(0.38, 0.40, 0.36), Vector3(0.0, 2.02, 0.0), skin)
	_add_box(p, "HoodTop", Vector3(0.60, 0.18, 0.58), Vector3(0.0, 2.29, 0.04), hood)
	_add_box(p, "HoodBack", Vector3(0.56, 0.50, 0.14), Vector3(0.0, 2.02, 0.26), hood)
	_add_box(p, "HoodPeak", Vector3(0.30, 0.16, 0.30), Vector3(0.0, 2.34, 0.20), hood_dark)
	_add_box(p, "HoodRimTop", Vector3(0.42, 0.09, 0.11), Vector3(0.0, 2.255, -0.245), hood_dark)
	_add_box(p, "HairLine", Vector3(0.34, 0.07, 0.06), Vector3(0.0, 2.245, -0.205), hair)
	_add_box(p, "FringeMid", Vector3(0.20, 0.17, 0.07), Vector3(0.0, 2.16, -0.235), hair)
	_add_box(p, "Nose", Vector3(0.07, 0.12, 0.10), Vector3(0.0, 1.99, -0.215), skin_dark)
	_add_box(p, "Mouth", Vector3(0.11, 0.03, 0.03), Vector3(0.0, 1.905, -0.20), Color("7c4a3a"))
	_add_box(p, "Moustache", Vector3(0.18, 0.04, 0.04), Vector3(0.0, 1.94, -0.205), goatee)
	_add_box(p, "Goatee", Vector3(0.11, 0.11, 0.05), Vector3(0.0, 1.855, -0.195), goatee)
	_add_box(p, "GoateeTip", Vector3(0.06, 0.05, 0.04), Vector3(0.0, 1.79, -0.19), goatee)


## Iyad: short, tanned, tiny curls at the temples; a green jacket with the
## hood up, a dark green hoodie under it, a black cap worn UNDER the hood
## (only the brim peeks out), and black pants.
func _build_iyad(p: Node3D) -> void:
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3(0.9, 0.92, 0.9)
	p.add_child(body)
	var skin := Color("d2a987")
	var skin_dark := Color("b98f6d")
	var curls := Color("4a3324")
	var curls_hi := Color("5c4130")
	var jacket := Color("2f7a3e")
	var jacket_dark := Color("225c2f")
	var hoodie := Color("1d3b29")
	var hood := Color("2f7a3e")
	var hood_dark := Color("225c2f")
	var cap := Color("17181c")
	var cap_dark := Color("0e0f12")
	var pants := Color("17181c")
	var string_col := Color("e8e2d2")
	for side in [-1.0, 1.0]:
		_add_box(body, "Thigh", Vector3(0.22, 0.22, 0.58), Vector3(0.17 * side, 0.62, -0.10), pants)
		_add_box_r(body, "UpperArm", Vector3(0.20, 0.46, 0.24), Vector3(0.42 * side, 1.42, 0.0), jacket, Vector3(0.0, 0.0, 8.0 * side))
		_add_box_r(body, "Forearm", Vector3(0.19, 0.42, 0.22), Vector3(0.43 * side, 0.99, -0.11), jacket_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(body, "Cuff", Vector3(0.21, 0.08, 0.25), Vector3(0.43 * side, 0.85, -0.22), hoodie)
		_add_box(body, "Hand", Vector3(0.15, 0.14, 0.16), Vector3(0.43 * side, 0.79, -0.31), skin_dark)
		_add_box(body, "Ear", Vector3(0.05, 0.10, 0.10), Vector3(0.215 * side, 2.02, 0.0), skin_dark)
		_add_box(body, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.09 * side, 2.07, -0.20), Color("1b1a1c"))
		_add_box(body, "Brow", Vector3(0.11, 0.03, 0.03), Vector3(0.09 * side, 2.135, -0.205), curls)
		_add_box(body, "CurlPeek", Vector3(0.05, 0.07, 0.05), Vector3(0.16 * side, 2.13, -0.175), curls_hi)
		_add_box(body, "HoodSide", Vector3(0.10, 0.52, 0.54), Vector3(0.255 * side, 2.02, 0.03), hood)
		_add_box(body, "CollarSide", Vector3(0.12, 0.14, 0.09), Vector3(0.19 * side, 1.66, -0.15), hoodie)
		_add_box(body, "Lapel", Vector3(0.10, 0.40, 0.04), Vector3(0.19 * side, 1.46, -0.19), jacket_dark)
		_add_box(body, "Drawstring", Vector3(0.025, 0.22, 0.03), Vector3(0.05 * side, 1.50, -0.205), string_col)
	_add_box(body, "Torso", Vector3(0.58, 0.86, 0.36), Vector3(0.0, 1.28, 0.02), hoodie)
	_add_box(body, "Kangaroo", Vector3(0.34, 0.16, 0.05), Vector3(0.0, 1.06, -0.18), hood_dark)
	_add_box(body, "JacketBack", Vector3(0.70, 0.88, 0.18), Vector3(0.0, 1.28, 0.14), jacket)
	_add_box(body, "JacketFrontL", Vector3(0.17, 0.86, 0.06), Vector3(-0.24, 1.28, -0.17), jacket)
	_add_box(body, "JacketFrontR", Vector3(0.17, 0.86, 0.06), Vector3(0.24, 1.28, -0.17), jacket)
	_add_box(body, "JacketHem", Vector3(0.72, 0.08, 0.40), Vector3(0.0, 0.86, 0.02), jacket_dark)
	_add_box(body, "Neck", Vector3(0.16, 0.14, 0.16), Vector3(0.0, 1.78, 0.0), skin)
	_add_box(body, "Head", Vector3(0.38, 0.38, 0.36), Vector3(0.0, 2.05, 0.0), skin)
	_add_box(body, "Jaw", Vector3(0.31, 0.14, 0.32), Vector3(0.0, 1.88, -0.02), skin)
	_add_box(body, "Chin", Vector3(0.18, 0.08, 0.12), Vector3(0.0, 1.82, -0.13), skin)
	_add_box(body, "CheekL", Vector3(0.05, 0.10, 0.18), Vector3(-0.175, 1.98, -0.06), skin)
	_add_box(body, "CheekR", Vector3(0.05, 0.10, 0.18), Vector3(0.175, 1.98, -0.06), skin)
	_add_box(body, "Nose", Vector3(0.065, 0.12, 0.10), Vector3(0.0, 2.01, -0.215), skin_dark)
	_add_box(body, "Smile", Vector3(0.13, 0.03, 0.03), Vector3(0.0, 1.935, -0.195), Color("7c4a3a"))
	_add_box(body, "HoodTop", Vector3(0.58, 0.18, 0.56), Vector3(0.0, 2.31, 0.04), hood)
	_add_box(body, "HoodBack", Vector3(0.56, 0.50, 0.14), Vector3(0.0, 2.03, 0.25), hood)
	_add_box(body, "HoodPeak", Vector3(0.32, 0.14, 0.28), Vector3(0.0, 2.35, 0.19), hood_dark)
	_add_box(body, "HoodRimTop", Vector3(0.42, 0.09, 0.12), Vector3(0.0, 2.245, -0.245), hood_dark)
	_add_box(body, "HoodPlate", Vector3(0.44, 0.10, 0.18), Vector3(0.0, 2.27, 0.02), hood)
	# Black cap worn inside the hood: the dome hides under the hood top, and
	# the brim sticks out just below the hood rim, over the forehead.
	_add_box(body, "CapDome", Vector3(0.40, 0.10, 0.40), Vector3(0.0, 2.23, -0.01), cap)
	_add_box(body, "CapBrim", Vector3(0.36, 0.035, 0.20), Vector3(0.0, 2.17, -0.24), cap_dark)


## Malek: dark skin, blue hoodie with the hood down, short black hair,
## long face, black jeans.
func _build_malek(p: Node3D) -> void:
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3(1.0, 1.02, 1.0)
	p.add_child(body)
	var skin := Color("6f4a33")
	var skin_dark := Color("593a27")
	var hoodie := Color("2f5fc4")
	var hoodie_dark := Color("244da4")
	var hoodie_hi := Color("3f72d8")
	var hair := Color("1c1614")
	var jeans := Color("1e2026")
	var string_col := Color("e8e2d2")
	for side in [-1.0, 1.0]:
		_add_box(body, "Thigh", Vector3(0.22, 0.22, 0.58), Vector3(0.17 * side, 0.62, -0.10), jeans)
		_add_box_r(body, "UpperArm", Vector3(0.21, 0.50, 0.26), Vector3(0.44 * side, 1.44, 0.0), hoodie, Vector3(0.0, 0.0, 7.0 * side))
		_add_box_r(body, "Forearm", Vector3(0.20, 0.42, 0.24), Vector3(0.45 * side, 1.00, -0.11), hoodie_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(body, "Cuff", Vector3(0.22, 0.07, 0.26), Vector3(0.45 * side, 0.86, -0.25), hoodie_hi)
		_add_box(body, "Hand", Vector3(0.16, 0.15, 0.16), Vector3(0.45 * side, 0.79, -0.31), skin_dark)
		_add_box(body, "Ear", Vector3(0.05, 0.11, 0.10), Vector3(0.20 * side, 2.04, 0.0), skin_dark)
		_add_box(body, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.085 * side, 2.09, -0.19), Color("1b1a1c"))
		_add_box(body, "Brow", Vector3(0.10, 0.03, 0.03), Vector3(0.085 * side, 2.155, -0.195), hair)
		_add_box(body, "SideHair", Vector3(0.06, 0.16, 0.28), Vector3(0.20 * side, 2.16, 0.05), hair)
		_add_box(body, "HoodFold", Vector3(0.24, 0.14, 0.16), Vector3(0.20 * side, 1.76, 0.17), hoodie_hi)
		_add_box(body, "Drawstring", Vector3(0.03, 0.24, 0.03), Vector3(0.06 * side, 1.52, -0.20), string_col)
	_add_box(body, "Torso", Vector3(0.64, 0.90, 0.38), Vector3(0.0, 1.30, 0.02), hoodie)
	_add_box(body, "Kangaroo", Vector3(0.40, 0.20, 0.05), Vector3(0.0, 1.10, -0.185), hoodie_dark)
	_add_box(body, "PocketTrim", Vector3(0.42, 0.04, 0.06), Vector3(0.0, 1.21, -0.188), hoodie_hi)
	_add_box(body, "HoodBack", Vector3(0.52, 0.20, 0.20), Vector3(0.0, 1.74, 0.20), hoodie_hi)
	_add_box(body, "HoodBackLow", Vector3(0.42, 0.10, 0.10), Vector3(0.0, 1.66, 0.26), hoodie)
	_add_box(body, "Neck", Vector3(0.16, 0.14, 0.16), Vector3(0.0, 1.80, 0.0), skin)
	_add_box(body, "Head", Vector3(0.36, 0.40, 0.36), Vector3(0.0, 2.05, 0.0), skin)
	_add_box(body, "Jaw", Vector3(0.31, 0.16, 0.32), Vector3(0.0, 1.87, -0.01), skin)
	_add_box(body, "Chin", Vector3(0.18, 0.08, 0.10), Vector3(0.0, 1.80, -0.15), skin)
	_add_box(body, "Nose", Vector3(0.07, 0.14, 0.11), Vector3(0.0, 2.01, -0.215), skin_dark)
	_add_box(body, "Mouth", Vector3(0.12, 0.03, 0.03), Vector3(0.0, 1.92, -0.18), Color("6a3f33"))
	_add_box(body, "HairTop", Vector3(0.40, 0.12, 0.40), Vector3(0.0, 2.28, 0.02), hair)
	_add_box(body, "HairFront", Vector3(0.36, 0.05, 0.06), Vector3(0.0, 2.215, -0.175), hair)
	_add_box(body, "HairBack", Vector3(0.38, 0.18, 0.08), Vector3(0.0, 2.17, 0.17), hair)


## Karim: dark skin, very dark blue crewneck pullover, short straight hair with
## a clean fade, black pants.
func _build_karim(p: Node3D) -> void:
	var skin := Color("5e3d2b")
	var skin_dark := Color("4b2f20")
	var pullover := Color("14213d")
	var pullover_dark := Color("0e1729")
	var pullover_hi := Color("24395e")
	var hair := Color("1a1512")
	var pants := Color("17181c")
	var tee := Color("e8e2d2")
	for side in [-1.0, 1.0]:
		_add_box(p, "Thigh", Vector3(0.21, 0.22, 0.58), Vector3(0.17 * side, 0.62, -0.10), pants)
		_add_box_r(p, "UpperArm", Vector3(0.20, 0.50, 0.24), Vector3(0.43 * side, 1.44, 0.0), pullover, Vector3(0.0, 0.0, 7.0 * side))
		_add_box_r(p, "Forearm", Vector3(0.19, 0.42, 0.22), Vector3(0.44 * side, 1.00, -0.11), pullover_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(p, "Cuff", Vector3(0.21, 0.07, 0.24), Vector3(0.44 * side, 0.86, -0.25), pullover_hi)
		_add_box(p, "Hand", Vector3(0.16, 0.15, 0.16), Vector3(0.44 * side, 0.79, -0.31), skin_dark)
		_add_box(p, "Ear", Vector3(0.05, 0.10, 0.10), Vector3(0.20 * side, 2.05, 0.0), skin_dark)
		_add_box(p, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.09 * side, 2.08, -0.195), Color("1b1a1c"))
		_add_box(p, "Brow", Vector3(0.11, 0.04, 0.03), Vector3(0.09 * side, 2.145, -0.20), hair)
		_add_box(p, "Fade", Vector3(0.045, 0.14, 0.26), Vector3(0.195 * side, 2.13, 0.05), hair)
		_add_box(p, "TopSide", Vector3(0.06, 0.09, 0.24), Vector3(0.17 * side, 2.23, 0.03), hair)
	_add_box(p, "Torso", Vector3(0.64, 0.88, 0.38), Vector3(0.0, 1.30, 0.02), pullover)
	_add_box(p, "CollarBand", Vector3(0.28, 0.07, 0.30), Vector3(0.0, 1.745, 0.0), pullover_dark)
	_add_box(p, "TeeCollar", Vector3(0.14, 0.05, 0.06), Vector3(0.0, 1.765, -0.15), tee)
	_add_box(p, "Hem", Vector3(0.66, 0.08, 0.40), Vector3(0.0, 0.88, 0.02), pullover_dark)
	_add_box(p, "Neck", Vector3(0.16, 0.14, 0.16), Vector3(0.0, 1.82, 0.0), skin)
	_add_box(p, "Head", Vector3(0.38, 0.42, 0.38), Vector3(0.0, 2.06, 0.0), skin)
	_add_box(p, "Nose", Vector3(0.07, 0.12, 0.11), Vector3(0.0, 2.02, -0.22), skin_dark)
	_add_box(p, "Mouth", Vector3(0.11, 0.03, 0.03), Vector3(0.0, 1.93, -0.19), Color("6a3f33"))
	_add_box(p, "HairTop", Vector3(0.36, 0.10, 0.34), Vector3(0.0, 2.30, 0.02), hair)
	_add_box(p, "HairFront", Vector3(0.34, 0.07, 0.06), Vector3(0.0, 2.245, -0.165), hair)
	_add_box(p, "HairBack", Vector3(0.36, 0.18, 0.08), Vector3(0.0, 2.16, 0.17), hair)


## Nour: dark skin, curly puff with a bun, gold hoops, mustard cardigan over
## a white top, jeans.
func _build_nour(p: Node3D) -> void:
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3(0.94, 0.96, 0.94)
	p.add_child(body)
	var skin := Color("6a4632")
	var skin_dark := Color("553726")
	var hair := Color("1f1815")
	var hair_hi := Color("2c221d")
	var cardigan := Color("d9a441")
	var cardigan_dark := Color("bd8a30")
	var top := Color("f0e8d6")
	var jeans := Color("3a4a63")
	var gold := Color("e8be5c")
	for side in [-1.0, 1.0]:
		_add_box(body, "Thigh", Vector3(0.23, 0.22, 0.56), Vector3(0.17 * side, 0.62, -0.10), jeans)
		_add_box_r(body, "UpperArm", Vector3(0.21, 0.48, 0.25), Vector3(0.44 * side, 1.42, 0.0), cardigan, Vector3(0.0, 0.0, 8.0 * side))
		_add_box_r(body, "Forearm", Vector3(0.20, 0.40, 0.24), Vector3(0.45 * side, 0.99, -0.10), cardigan_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(body, "Hand", Vector3(0.15, 0.14, 0.16), Vector3(0.45 * side, 0.80, -0.29), skin)
		_add_box(body, "Hoop", Vector3(0.035, 0.12, 0.05), Vector3(0.225 * side, 1.84, -0.02), gold)
		_add_box(body, "Ear", Vector3(0.05, 0.09, 0.09), Vector3(0.215 * side, 1.94, 0.0), skin_dark)
		_add_box(body, "Eye", Vector3(0.06, 0.065, 0.03), Vector3(0.09 * side, 1.97, -0.20), Color("1b1a1c"))
		_add_box(body, "Brow", Vector3(0.10, 0.03, 0.03), Vector3(0.09 * side, 2.04, -0.205), hair)
		_add_box(body, "Cheek", Vector3(0.055, 0.04, 0.02), Vector3(0.15 * side, 1.90, -0.195), Color("8a4a3e"))
		_add_box(body, "PuffSide", Vector3(0.14, 0.26, 0.30), Vector3(0.22 * side, 2.16, 0.04), hair)
		_add_box(body, "CardiganCollar", Vector3(0.16, 0.30, 0.05), Vector3(0.16 * side, 1.56, -0.185), cardigan_dark)
		_add_box(body, "Button", Vector3(0.035, 0.035, 0.03), Vector3(0.165 * side, 1.34 - 0.22 * (side + 1.0), -0.19), gold)
	_add_box(body, "Torso", Vector3(0.60, 0.82, 0.36), Vector3(0.0, 1.26, 0.02), top)
	_add_box(body, "CardiganL", Vector3(0.17, 0.86, 0.38), Vector3(-0.26, 1.26, 0.02), cardigan)
	_add_box(body, "CardiganR", Vector3(0.17, 0.86, 0.38), Vector3(0.26, 1.26, 0.02), cardigan)
	_add_box(body, "CardiganBack", Vector3(0.66, 0.86, 0.10), Vector3(0.0, 1.26, 0.17), cardigan)
	_add_box(body, "CardiganHem", Vector3(0.68, 0.08, 0.40), Vector3(0.0, 0.86, 0.02), cardigan_dark)
	_add_box(body, "Neck", Vector3(0.15, 0.12, 0.15), Vector3(0.0, 1.72, 0.0), skin)
	_add_box(body, "Head", Vector3(0.42, 0.40, 0.38), Vector3(0.0, 1.92, 0.0), skin)
	_add_box(body, "Nose", Vector3(0.07, 0.10, 0.10), Vector3(0.0, 1.90, -0.21), skin_dark)
	_add_box(body, "Smile", Vector3(0.13, 0.035, 0.03), Vector3(0.0, 1.83, -0.20), Color("8a4040"))
	_add_box(body, "HairTop", Vector3(0.46, 0.16, 0.42), Vector3(0.0, 2.14, 0.02), hair)
	_add_box(body, "HairFront", Vector3(0.36, 0.08, 0.08), Vector3(0.0, 2.20, -0.17), hair_hi)
	_add_box(body, "HairBack", Vector3(0.48, 0.28, 0.16), Vector3(0.0, 2.02, 0.17), hair)
	_add_box(body, "PuffCore", Vector3(0.36, 0.34, 0.34), Vector3(0.0, 2.40, 0.06), hair)
	_add_box(body, "PuffMid", Vector3(0.42, 0.16, 0.38), Vector3(0.0, 2.36, 0.06), hair_hi)
	_add_box(body, "PuffTop", Vector3(0.22, 0.14, 0.22), Vector3(0.0, 2.60, 0.06), hair)
	_add_box(body, "PuffTie", Vector3(0.30, 0.06, 0.26), Vector3(0.0, 2.255, 0.05), gold)


## Farida: fair skin, long straight dark hair, cream hoodie, light blue jeans.
func _build_farida(p: Node3D) -> void:
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3(0.93, 0.96, 0.93)
	p.add_child(body)
	var skin := Color("e3bd9c")
	var skin_dark := Color("c9a07e")
	var hair := Color("3a261c")
	var hair_hi := Color("4a3226")
	var hoodie := Color("efe2c8")
	var hoodie_dark := Color("d7c7a8")
	var jeans := Color("6f93b8")
	var string_col := Color("f7f2e6")
	for side in [-1.0, 1.0]:
		_add_box(body, "Thigh", Vector3(0.22, 0.22, 0.56), Vector3(0.17 * side, 0.62, -0.10), jeans)
		_add_box_r(body, "UpperArm", Vector3(0.20, 0.48, 0.24), Vector3(0.43 * side, 1.42, 0.0), hoodie, Vector3(0.0, 0.0, 8.0 * side))
		_add_box_r(body, "Forearm", Vector3(0.19, 0.40, 0.23), Vector3(0.44 * side, 0.99, -0.10), hoodie_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(body, "Hand", Vector3(0.15, 0.14, 0.16), Vector3(0.44 * side, 0.80, -0.29), skin)
		_add_box(body, "LongHairSide", Vector3(0.09, 0.60, 0.26), Vector3(0.235 * side, 1.78, 0.10), hair)
		_add_box(body, "LongHairFront", Vector3(0.10, 0.46, 0.10), Vector3(0.21 * side, 1.88, -0.12), hair)
		_add_box(body, "Ear", Vector3(0.04, 0.09, 0.09), Vector3(0.215 * side, 1.96, 0.0), skin_dark)
		_add_box(body, "Eye", Vector3(0.06, 0.065, 0.03), Vector3(0.09 * side, 1.98, -0.20), Color("1b1a1c"))
		_add_box(body, "Brow", Vector3(0.10, 0.03, 0.03), Vector3(0.09 * side, 2.05, -0.205), hair)
		_add_box(body, "Drawstring", Vector3(0.025, 0.22, 0.03), Vector3(0.055 * side, 1.50, -0.20), string_col)
	_add_box(body, "Torso", Vector3(0.58, 0.84, 0.36), Vector3(0.0, 1.26, 0.02), hoodie)
	_add_box(body, "Pocket", Vector3(0.36, 0.18, 0.05), Vector3(0.0, 1.06, -0.185), hoodie_dark)
	_add_box(body, "HoodBack", Vector3(0.50, 0.18, 0.18), Vector3(0.0, 1.70, 0.19), hoodie_dark)
	_add_box(body, "Neck", Vector3(0.14, 0.12, 0.14), Vector3(0.0, 1.72, 0.0), skin)
	_add_box(body, "Head", Vector3(0.40, 0.40, 0.36), Vector3(0.0, 1.93, 0.0), skin)
	_add_box(body, "Nose", Vector3(0.065, 0.10, 0.10), Vector3(0.0, 1.91, -0.20), skin_dark)
	_add_box(body, "Smile", Vector3(0.12, 0.035, 0.03), Vector3(0.0, 1.845, -0.19), Color("9a4a4a"))
	_add_box(body, "HairTop", Vector3(0.46, 0.18, 0.42), Vector3(0.0, 2.13, 0.04), hair)
	_add_box(body, "HairBack", Vector3(0.46, 0.60, 0.18), Vector3(0.0, 1.82, 0.20), hair)
	_add_box(body, "Fringe", Vector3(0.36, 0.12, 0.08), Vector3(0.0, 2.17, -0.185), hair_hi)
	_add_box(body, "SidePart", Vector3(0.10, 0.18, 0.08), Vector3(0.17, 2.10, -0.17), hair)


## Ziad: backward cap over messy hair, open checkered shirt over a white tee,
## khaki pants.
func _build_ziad(p: Node3D) -> void:
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3(1.0, 0.98, 1.0)
	p.add_child(body)
	var skin := Color("c8966a")
	var skin_dark := Color("ad7e55")
	var cap := Color("2f6a5a")
	var cap_dark := Color("245247")
	var shirt := Color("d9d2c0")
	var shirt_dark := Color("b9b09a")
	var check := Color("8a8270")
	var tee := Color("f6f0e2")
	var khaki := Color("b09a6c")
	var hair := Color("2a1e18")
	for side in [-1.0, 1.0]:
		_add_box(body, "Thigh", Vector3(0.23, 0.23, 0.58), Vector3(0.18 * side, 0.62, -0.10), khaki)
		_add_box_r(body, "UpperArm", Vector3(0.21, 0.48, 0.25), Vector3(0.44 * side, 1.42, 0.0), shirt, Vector3(0.0, 0.0, 8.0 * side))
		_add_box_r(body, "Forearm", Vector3(0.20, 0.42, 0.23), Vector3(0.45 * side, 0.99, -0.11), shirt_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(body, "Hand", Vector3(0.16, 0.15, 0.16), Vector3(0.45 * side, 0.79, -0.31), skin_dark)
		_add_box(body, "Ear", Vector3(0.05, 0.10, 0.10), Vector3(0.22 * side, 2.02, 0.0), skin_dark)
		_add_box(body, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.09 * side, 2.05, -0.20), Color("1b1a1c"))
		_add_box(body, "Brow", Vector3(0.11, 0.035, 0.03), Vector3(0.09 * side, 2.115, -0.205), hair)
		_add_box(body, "HairSide", Vector3(0.06, 0.18, 0.24), Vector3(0.215 * side, 2.13, 0.03), hair)
		_add_box(body, "HairFringe", Vector3(0.14, 0.09, 0.07), Vector3(0.13 * side, 2.235, -0.20), hair)
		_add_box(body, "CheckSide", Vector3(0.05, 0.20, 0.03), Vector3(0.24 * side, 1.48, -0.20), check)
		_add_box(body, "CheckLow", Vector3(0.15, 0.04, 0.03), Vector3(0.21 * side, 1.14, -0.20), check)
		_add_box(body, "ShirtSide", Vector3(0.06, 0.88, 0.38), Vector3(0.29 * side, 1.26, 0.02), shirt_dark)
	_add_box(body, "Torso", Vector3(0.58, 0.84, 0.34), Vector3(0.0, 1.26, 0.02), tee)
	_add_box(body, "ShirtFrontL", Vector3(0.19, 0.86, 0.06), Vector3(-0.21, 1.26, -0.165), shirt)
	_add_box(body, "ShirtFrontR", Vector3(0.19, 0.86, 0.06), Vector3(0.21, 1.26, -0.165), shirt)
	_add_box(body, "ShirtBack", Vector3(0.60, 0.86, 0.08), Vector3(0.0, 1.26, 0.19), shirt)
	_add_box(body, "CheckTop", Vector3(0.15, 0.04, 0.03), Vector3(-0.21, 1.58, -0.20), check)
	_add_box(body, "CheckMid", Vector3(0.15, 0.04, 0.03), Vector3(0.21, 1.36, -0.20), check)
	_add_box(body, "PocketChest", Vector3(0.10, 0.10, 0.03), Vector3(0.21, 1.48, -0.20), shirt_dark)
	_add_box(body, "Neck", Vector3(0.16, 0.14, 0.16), Vector3(0.0, 1.78, 0.0), skin)
	_add_box(body, "Head", Vector3(0.42, 0.42, 0.40), Vector3(0.0, 2.03, 0.0), skin)
	_add_box(body, "Jaw", Vector3(0.34, 0.10, 0.34), Vector3(0.0, 1.86, -0.01), skin)
	_add_box(body, "Nose", Vector3(0.08, 0.12, 0.11), Vector3(0.0, 2.0, -0.225), skin_dark)
	_add_box(body, "Smile", Vector3(0.12, 0.03, 0.03), Vector3(0.0, 1.915, -0.20), Color("7c4a3a"))
	_add_box(body, "HairTop", Vector3(0.44, 0.14, 0.42), Vector3(0.0, 2.24, 0.02), hair)
	_add_box(body, "HairBack", Vector3(0.42, 0.20, 0.10), Vector3(0.0, 2.08, 0.17), hair)
	_add_box(body, "CapDome", Vector3(0.48, 0.13, 0.26), Vector3(0.0, 2.34, 0.05), cap)
	_add_box(body, "CapTop", Vector3(0.40, 0.09, 0.20), Vector3(0.0, 2.42, 0.05), cap_dark)
	_add_box(body, "CapBrim", Vector3(0.42, 0.055, 0.26), Vector3(0.0, 2.29, 0.27), cap_dark)
	_add_box(body, "CapBand", Vector3(0.44, 0.06, 0.06), Vector3(0.0, 2.30, -0.17), cap)
	_add_box(body, "CapStrap", Vector3(0.14, 0.04, 0.04), Vector3(0.0, 2.30, -0.205), cap_dark)
	_add_box(body, "CapBuckle", Vector3(0.06, 0.05, 0.03), Vector3(0.0, 2.30, -0.225), Color("e0b25c"))


## Youssef: light olive skin, short wavy hair, thin black glasses, grey
## crewneck with a white collar showing, navy jeans.
func _build_youssef(p: Node3D) -> void:
	var skin := Color("d8b28c")
	var skin_dark := Color("bf9874")
	var hair := Color("2f2219")
	var hair_hi := Color("3e2e22")
	var sweater := Color("8a8f96")
	var sweater_dark := Color("747980")
	var collar := Color("f0e8d6")
	var jeans := Color("2f3f5c")
	var glasses := Color("1b1a1c")
	var lens := Color("cfe6ea")
	for side in [-1.0, 1.0]:
		_add_box(p, "Thigh", Vector3(0.22, 0.22, 0.58), Vector3(0.17 * side, 0.62, -0.10), jeans)
		_add_box_r(p, "UpperArm", Vector3(0.21, 0.50, 0.25), Vector3(0.44 * side, 1.44, 0.0), sweater, Vector3(0.0, 0.0, 7.0 * side))
		_add_box_r(p, "Forearm", Vector3(0.20, 0.42, 0.23), Vector3(0.45 * side, 1.00, -0.11), sweater_dark, Vector3(32.0, 0.0, 0.0))
		_add_box(p, "Hand", Vector3(0.16, 0.15, 0.16), Vector3(0.45 * side, 0.79, -0.31), skin_dark)
		_add_box(p, "Ear", Vector3(0.05, 0.10, 0.10), Vector3(0.225 * side, 2.05, 0.02), skin_dark)
		_add_box(p, "Eye", Vector3(0.055, 0.06, 0.03), Vector3(0.10 * side, 2.09, -0.20), Color("1b1a1c"))
		_add_box(p, "Brow", Vector3(0.11, 0.03, 0.03), Vector3(0.10 * side, 2.155, -0.205), hair)
		_add_box(p, "GlassesRim", Vector3(0.15, 0.12, 0.03), Vector3(0.10 * side, 2.09, -0.225), glasses)
		_add_box(p, "GlassesLens", Vector3(0.10, 0.07, 0.035), Vector3(0.10 * side, 2.09, -0.228), lens)
		_add_box(p, "GlassesArm", Vector3(0.03, 0.03, 0.16), Vector3(0.20 * side, 2.09, -0.13), glasses)
		_add_box_r(p, "CollarSide", Vector3(0.11, 0.10, 0.05), Vector3(0.085 * side, 1.70, -0.17), collar, Vector3(0.0, 0.0, 18.0 * side))
		_add_box(p, "SideHair", Vector3(0.06, 0.18, 0.26), Vector3(0.20 * side, 2.16, 0.06), hair)
	_add_box(p, "Torso", Vector3(0.64, 0.88, 0.38), Vector3(0.0, 1.30, 0.02), sweater)
	_add_box(p, "RibHem", Vector3(0.66, 0.08, 0.40), Vector3(0.0, 0.89, 0.02), sweater_dark)
	_add_box(p, "CollarBand", Vector3(0.32, 0.08, 0.30), Vector3(0.0, 1.73, 0.0), sweater_dark)
	_add_box(p, "ShirtCollar", Vector3(0.20, 0.07, 0.06), Vector3(0.0, 1.735, -0.165), collar)
	_add_box(p, "Neck", Vector3(0.15, 0.14, 0.15), Vector3(0.0, 1.80, 0.0), skin)
	_add_box(p, "Head", Vector3(0.40, 0.42, 0.38), Vector3(0.0, 2.05, 0.0), skin)
	_add_box(p, "GlassesBridge", Vector3(0.07, 0.03, 0.03), Vector3(0.0, 2.095, -0.225), glasses)
	_add_box(p, "Nose", Vector3(0.07, 0.13, 0.11), Vector3(0.0, 2.02, -0.22), skin_dark)
	_add_box(p, "Mouth", Vector3(0.11, 0.03, 0.03), Vector3(0.0, 1.93, -0.195), Color("7c4a3a"))
	_add_box(p, "HairTop", Vector3(0.44, 0.14, 0.42), Vector3(0.0, 2.29, 0.03), hair)
	_add_box(p, "WaveA", Vector3(0.20, 0.10, 0.14), Vector3(-0.10, 2.35, -0.06), hair_hi)
	_add_box(p, "WaveB", Vector3(0.18, 0.09, 0.14), Vector3(0.10, 2.35, 0.02), hair)
	_add_box(p, "WaveC", Vector3(0.18, 0.10, 0.14), Vector3(0.02, 2.34, 0.14), hair_hi)
	_add_box(p, "HairFront", Vector3(0.34, 0.07, 0.06), Vector3(0.0, 2.225, -0.175), hair)
	_add_box(p, "HairBack", Vector3(0.40, 0.20, 0.10), Vector3(0.0, 2.12, 0.17), hair)


func _build_chip_stack(parent: Node3D, index: int, accent: Color) -> Node3D:
	var stack := Node3D.new()
	stack.name = "Chips_%d" % index
	parent.add_child(stack)
	var colors: Array[Color] = [Color("d5ab5a"), accent, Color("e6dcc4")]
	var offsets: Array[Vector2] = [Vector2(-0.07, 0.0), Vector2(0.06, -0.04), Vector2(0.03, 0.06)]
	for i in range(3):
		var col_mesh := CylinderMesh.new()
		col_mesh.top_radius = 0.065
		col_mesh.bottom_radius = 0.068
		col_mesh.height = 0.13
		col_mesh.radial_segments = 8
		var col := _add_mesh(
			stack,
			"Stack_%d" % i,
			col_mesh,
			Vector3(offsets[i].x, 0.065, offsets[i].y),
			colors[i]
		)
		col.scale.y = 0.5
		col.position.y = 0.065 * 0.5
	return stack


# ---------------------------------------------------------------------------
# Windows, wall art, decor
# ---------------------------------------------------------------------------

func _build_windows() -> void:
	# Four observatory windows with a night sky, moon and chunky pixel stars.
	for wall_side in [0, 2, 4, 6]:
		var angle := float(wall_side) * TAU / 8.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var window := Node3D.new()
		window.name = "NightWindow_%d" % wall_side
		window.position = outward * (ROOM_RADIUS - 0.20) + Vector3(0.0, 3.30, 0.0)
		window.rotation.y = atan2(-outward.x, -outward.z)
		add_child(window)
		_add_box(window, "Night sky", Vector3(2.35, 2.80, 0.08), Vector3(0.0, 0.0, 0.04), Color("0c1d35"), 0.35)
		_add_box(window, "Left frame", Vector3(0.16, 3.06, 0.22), Vector3(-1.25, 0.0, -0.02), Color("6f5132"))
		_add_box(window, "Right frame", Vector3(0.16, 3.06, 0.22), Vector3(1.25, 0.0, -0.02), Color("6f5132"))
		_add_box(window, "Top frame", Vector3(2.66, 0.16, 0.22), Vector3(0.0, 1.51, -0.02), Color("6f5132"))
		_add_box(window, "Bottom frame", Vector3(2.66, 0.16, 0.22), Vector3(0.0, -1.51, -0.02), Color("6f5132"))
		_add_box(window, "Window sill", Vector3(2.86, 0.12, 0.34), Vector3(0.0, -1.63, 0.14), Color("8a6540"))
		_add_box(window, "Window crossbar", Vector3(2.35, 0.08, 0.18), Vector3(0.0, 0.0, 0.0), Color("5a4028"))
		_add_box(window, "Window mullion", Vector3(0.08, 2.80, 0.18), Vector3(0.0, 0.0, 0.0), Color("5a4028"))
		# Moon: a chunky octagon glowing pale yellow.
		var moon_mesh := CylinderMesh.new()
		moon_mesh.top_radius = 0.30
		moon_mesh.bottom_radius = 0.30
		moon_mesh.height = 0.05
		moon_mesh.radial_segments = 8
		var moon := _add_mesh(window, "Moon", moon_mesh, Vector3(0.62, 0.82, 0.09), Color("efe6b4"), 0.9)
		moon.rotation.x = PI * 0.5
		_add_box(window, "Moon bite", Vector3(0.22, 0.22, 0.05), Vector3(0.74, 0.92, 0.12), Color("0c1d35"))
		var star_positions := [Vector2(-0.76, 0.92), Vector2(-0.30, 0.72), Vector2(0.14, 1.04), Vector2(0.92, 0.28), Vector2(-0.88, 0.24), Vector2(-0.52, -0.36), Vector2(0.36, -0.50), Vector2(0.78, -0.86), Vector2(-0.14, -1.02), Vector2(0.56, 0.36)]
		for star_index in range(star_positions.size()):
			var star_pos: Vector2 = star_positions[star_index]
			var star_size: float = 0.09 if star_index % 3 != 0 else 0.12
			_add_box(window, "Star_%d" % star_index, Vector3(star_size, star_size, 0.04), Vector3(star_pos.x, star_pos.y, 0.09), Color("e4dcb2"), 0.85)
		var sh: float = 1.60
		# Decorative arch made from chunky blocks above the top frame.
		for arch_idx in range(5):
			var arch_x: float = (float(arch_idx) - 2.0) * 0.46
			var arch_y: float = sh + (0.22 if absf(arch_x) < 0.5 else 0.0)
			_add_box(window, "Arch_%d" % arch_idx, Vector3(0.54, 0.14, 0.22), Vector3(arch_x, arch_y - 0.16, -0.02), Color("6f5132"))


func _build_wall_art() -> void:
	# Framed pixel-art pictures on the walls facing the table.
	_build_picture(0, 0.65, 3.35, 0)
	_build_picture(0, 2.85, 3.05, 1)
	_build_picture(4, 0.95, 3.30, 1)
	_build_picture(4, -2.05, 3.25, 0)
	_build_picture(7, -1.70, 3.20, 2)
	_build_picture(7, 1.55, 3.40, 0)
	_build_picture(5, -1.20, 3.30, 1)

	# Kenney wall sconces flanking the west pictures.
	_place_glb(self, "lampWall", Vector3(-7.62, 0.0, -0.75), 90.0, FURNITURE_SCALE, 2.75)
	_place_glb(self, "lampWall", Vector3(-7.62, 0.0, 2.15), 90.0, FURNITURE_SCALE, 2.75)


func _build_picture(wall_side: int, tangent_offset: float, height: float, style: int) -> void:
	var angle := float(wall_side) * TAU / 8.0
	var outward := Vector3(cos(angle), 0.0, sin(angle))
	var tangent := Vector3(-outward.z, 0.0, outward.x)
	var root := Node3D.new()
	root.name = "Picture_%d_%d" % [wall_side, style]
	root.position = outward * (ROOM_RADIUS - 0.28) + tangent * tangent_offset + Vector3(0.0, height, 0.0)
	root.rotation.y = atan2(-outward.x, -outward.z)
	add_child(root)

	_add_box(root, "Frame", Vector3(1.46, 1.10, 0.09), Vector3.ZERO, Color("6f4a2c"))
	if style == 0:
		# Observatory night hill landscape.
		_add_box(root, "Canvas", Vector3(1.24, 0.88, 0.04), Vector3(0.0, 0.0, 0.05), Color("152f4f"))
		var moon_mesh := CylinderMesh.new()
		moon_mesh.top_radius = 0.13
		moon_mesh.bottom_radius = 0.13
		moon_mesh.height = 0.03
		moon_mesh.radial_segments = 8
		var moon := _add_mesh(root, "ArtMoon", moon_mesh, Vector3(0.36, 0.24, 0.08), Color("f0e4b0"), 0.6)
		moon.rotation.x = PI * 0.5
		for i in range(5):
			_add_box(root, "ArtStar_%d" % i, Vector3(0.05, 0.05, 0.03), Vector3(-0.48 + float(i) * 0.17, 0.28 - float(i % 2) * 0.14 + float(i) * 0.02, 0.08), Color("dcd4a8"))
		_add_box(root, "ArtHillA", Vector3(0.70, 0.20, 0.03), Vector3(-0.22, -0.30, 0.08), Color("1d4a44"))
		_add_box(root, "ArtHillB", Vector3(0.56, 0.26, 0.03), Vector3(0.30, -0.27, 0.08), Color("173c3a"))
		_add_box(root, "ArtTower", Vector3(0.14, 0.26, 0.03), Vector3(-0.26, -0.08, 0.08), Color("7a5636"))
		_add_box(root, "ArtDome", Vector3(0.20, 0.10, 0.03), Vector3(-0.26, 0.07, 0.08), Color("c9a25c"))
	elif style == 1:
		# Constellation chart.
		_add_box(root, "Canvas", Vector3(1.24, 0.88, 0.04), Vector3(0.0, 0.0, 0.05), Color("102640"))
		var pts := [Vector2(-0.44, 0.22), Vector2(-0.20, 0.30), Vector2(-0.02, 0.10), Vector2(0.22, 0.24), Vector2(0.42, 0.04), Vector2(0.10, -0.16), Vector2(-0.16, -0.24), Vector2(-0.42, -0.10), Vector2(0.34, -0.30)]
		for i in range(pts.size()):
			var pt: Vector2 = pts[i]
			_add_box(root, "ChartStar_%d" % i, Vector3(0.075, 0.075, 0.03), Vector3(pt.x, pt.y, 0.08), Color("f2d98a"))
		_add_box_r(root, "ChartLineA", Vector3(0.28, 0.035, 0.025), Vector3(-0.32, 0.27, 0.075), Color("7d8fa8"), Vector3(0.0, 0.0, 20.0))
		_add_box_r(root, "ChartLineB", Vector3(0.26, 0.035, 0.025), Vector3(-0.11, 0.21, 0.075), Color("7d8fa8"), Vector3(0.0, 0.0, -42.0))
		_add_box_r(root, "ChartLineC", Vector3(0.30, 0.035, 0.025), Vector3(0.10, 0.18, 0.075), Color("7d8fa8"), Vector3(0.0, 0.0, 26.0))
		_add_box_r(root, "ChartLineD", Vector3(0.28, 0.035, 0.025), Vector3(0.30, 0.12, 0.075), Color("7d8fa8"), Vector3(0.0, 0.0, -46.0))
		_add_box_r(root, "ChartLineE", Vector3(0.30, 0.035, 0.025), Vector3(-0.02, -0.04, 0.075), Color("7d8fa8"), Vector3(0.0, 0.0, -34.0))
		_add_box_r(root, "ChartCompass", Vector3(0.12, 0.12, 0.03), Vector3(0.42, -0.30, 0.08), Color("c9a25c"), Vector3(0.0, 0.0, 45.0))
	else:
		# Card-suit motif: cream diamond and crimson hearts on a deep red field.
		_add_box(root, "Canvas", Vector3(1.24, 0.88, 0.04), Vector3(0.0, 0.0, 0.05), Color("4d1f2a"))
		_add_box_r(root, "Diamond", Vector3(0.34, 0.34, 0.03), Vector3(-0.28, 0.02, 0.08), Color("f0e3c4"), Vector3(0.0, 0.0, 45.0))
		_add_box(root, "SuitA", Vector3(0.12, 0.12, 0.03), Vector3(0.24, 0.16, 0.08), Color("e0b25c"))
		_add_box_r(root, "SuitB", Vector3(0.15, 0.15, 0.03), Vector3(0.42, 0.16, 0.08), Color("e0b25c"), Vector3(0.0, 0.0, 45.0))
		_add_box(root, "SuitC", Vector3(0.15, 0.15, 0.03), Vector3(0.24, -0.20, 0.08), Color("e0b25c"))
		_add_box_r(root, "SuitD", Vector3(0.15, 0.15, 0.03), Vector3(0.42, -0.20, 0.08), Color("e0b25c"), Vector3(0.0, 0.0, 45.0))


func _build_decor() -> void:
	# Wall clock on solid wall 7 (back-right) above the wainscot.
	var clock_angle := 7.0 * TAU / 8.0
	var clock_outward := Vector3(cos(clock_angle), 0.0, sin(clock_angle))
	var clock := Node3D.new()
	clock.name = "Observatory clock"
	clock.position = clock_outward * (ROOM_RADIUS - 0.36) + Vector3(0.0, 3.75, 0.0)
	clock.rotation.y = atan2(-clock_outward.x, -clock_outward.z)
	add_child(clock)
	var clock_rim := CylinderMesh.new()
	clock_rim.top_radius = 0.74
	clock_rim.bottom_radius = 0.74
	clock_rim.height = 0.10
	clock_rim.radial_segments = 12
	var rim := _add_mesh(clock, "Clock rim", clock_rim, Vector3(0.0, 0.0, 0.0), Color("896f48"))
	rim.rotation.x = PI * 0.5
	var clock_face := CylinderMesh.new()
	clock_face.top_radius = 0.64
	clock_face.bottom_radius = 0.64
	clock_face.height = 0.12
	clock_face.radial_segments = 12
	var face := _add_mesh(clock, "Clock face", clock_face, Vector3(0.0, 0.0, 0.02), Color("dfd5bc"))
	face.rotation.x = PI * 0.5
	_add_box(clock, "Clock hand vertical", Vector3(0.05, 0.43, 0.035), Vector3(0.0, 0.08, 0.10), Color("31261e"))
	_add_box(clock, "Clock hand horizontal", Vector3(0.32, 0.05, 0.035), Vector3(0.12, -0.06, 0.10), Color("31261e"))
	_add_box(clock, "Clock pin", Vector3(0.09, 0.09, 0.04), Vector3(0.0, 0.0, 0.11), Color("a67c3a"))
	for tick in range(4):
		var tick_angle := float(tick) * PI * 0.5
		_add_box(clock, "Clock tick_%d" % tick, Vector3(0.06, 0.075, 0.03), Vector3(sin(tick_angle) * 0.48, cos(tick_angle) * 0.48, 0.09), Color("31261e"))

	# A small stack of spare chips by each seat handled in _build_chip_stack.


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color, emission: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(parent, node_name, mesh, pos, color, emission)


## Rotated box helper (Euler degrees).
func _add_box_r(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color, rot_deg: Vector3, emission: float = 0.0) -> MeshInstance3D:
	var instance := _add_box(parent, node_name, size, pos, color, emission)
	instance.rotation_degrees = rot_deg
	return instance


func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, pos: Vector3, color: Color, emission: float = 0.0) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = _shared_box_material(color, emission)
	parent.add_child(instance)
	return instance


## One shared material per color and glow, so hundreds of boxes do not each
## create their own material.
func _shared_box_material(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var key: String = "%s|%.2f" % [color.to_html(false), emission]
	if _box_materials.has(key):
		return _box_materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	_box_materials[key] = material
	return material


## Combines the static box decor into one mesh per color (one draw call per
## color instead of hundreds). Characters, chairs and chip stacks under
## "Seats", "ChipStacks" and the menu preview stay separate. Boxes under
## "CampusCrowd" are merged into their own meshes so low quality can hide them.
func _merge_static_boxes() -> void:
	var groups: Dictionary = {}
	_collect_static_boxes(self, Transform3D.IDENTITY, false, groups)
	if groups.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "MergedStatic"
	add_child(holder)
	for key in groups.keys():
		var entry: Dictionary = groups[key]
		var instances: Array = entry["instances"]
		if instances.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item in instances:
			var src: MeshInstance3D = item["node"]
			st.append_from(src.mesh, 0, item["xform"])
		var merged_mesh: Mesh = st.commit()
		var node := MeshInstance3D.new()
		node.name = "Merged_%s" % str(key).validate_node_name()
		node.mesh = merged_mesh
		node.material_override = entry["material"]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low_quality else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		holder.add_child(node)
		_merged_nodes.append(node)
		if bool(entry["low_hide"]):
			_low_hide_nodes.append(node)
			node.visible = not low_quality
		for item in instances:
			var src: MeshInstance3D = item["node"]
			if is_instance_valid(src):
				src.get_parent().remove_child(src)
				src.queue_free()


func _collect_static_boxes(node: Node, xform: Transform3D, low_hide: bool, groups: Dictionary) -> void:
	for child in node.get_children():
		var child_name: String = str(child.name)
		if child_name == "Seats" or child_name == "ChipStacks" or child_name == "PreviewCharacter" or child_name == "MergedStatic":
			continue
		var child_xform: Transform3D = xform
		if child is Node3D:
			child_xform = xform * (child as Node3D).transform
		var hide_branch: bool = low_hide or child_name == "CampusCrowd"
		if child is MeshInstance3D and child.get_child_count() == 0:
			var mi: MeshInstance3D = child as MeshInstance3D
			if mi.mesh is BoxMesh and mi.material_override is StandardMaterial3D and mi.visible:
				var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
				var glow: float = mat.emission_energy_multiplier if mat.emission_enabled else 0.0
				var key: String = "%s_%s_%s" % [mat.albedo_color.to_html(false), ("%.2f" % glow).replace(".", "_"), "low" if hide_branch else "base"]
				if not groups.has(key):
					groups[key] = {"material": mat, "instances": [], "low_hide": hide_branch}
				(groups[key]["instances"] as Array).append({"node": mi, "xform": child_xform})
				continue
		_collect_static_boxes(child, child_xform, hide_branch, groups)


## Applies a quality level to the room: low turns off the table lamp shadow,
## hides the decorative lamps and the background crowd.
func apply_quality(low: bool) -> void:
	low_quality = low
	if _table_spot != null and is_instance_valid(_table_spot):
		_table_spot.shadow_enabled = not low
	for entry in _lamp_lights:
		var light: OmniLight3D = entry["light"]
		if light != null and is_instance_valid(light):
			light.visible = not low
	for node in _low_hide_nodes:
		if node != null and is_instance_valid(node):
			node.visible = not low
	for node in _merged_nodes:
		if node != null and is_instance_valid(node):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
