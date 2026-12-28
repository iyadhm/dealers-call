extends Node3D
## Procedural low-poly observatory cardroom. Game logic belongs in the match controller.

const SEAT_RADIUS := 4.45
const CARD_RADIUS := 1.78
const DEALER_MARKER_RADIUS := 1.02
const ROOM_RADIUS := 8.0
const WALL_HEIGHT := 5.6

## Seat angles in degrees on the XZ plane. Seat 0 (the human) sits at +Z looking
## toward -Z; seats 1..n-1 go clockwise (left, across the far side, right) and
## are gathered on the far arc so every opponent (and their cards) is visible
## from the seated camera without hiding behind the HUD or leaving the frame.
const SEAT_ANGLES: Dictionary = {
	3: [90.0, 210.0, 330.0],
	4: [90.0, 212.0, 270.0, 328.0],
	5: [90.0, 210.0, 245.0, 295.0, 330.0],
}

var seat_markers: Array[Marker3D] = []
var card_areas: Array[Marker3D] = []
var bot_figures: Array[Node3D] = []
var reduced_motion: bool = false

var _seat_count: int = 4
var _acting_index: int = -1
var _showdown_mode: bool = false
var _idle_time: float = 0.0
var _chip_stacks: Array[Node3D] = []


func _ready() -> void:
	_build_room_shell()
	_build_table()
	_build_seats()
	_build_windows()
	_build_decor()
	set_player_count(4)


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


func get_seat_marker(index: int) -> Marker3D:
	return seat_markers[clampi(index, 0, seat_markers.size() - 1)]


func get_card_area(index: int) -> Marker3D:
	return card_areas[clampi(index, 0, card_areas.size() - 1)]


func get_bot_plate_world_position(index: int) -> Vector3:
	var seat: Marker3D = get_seat_marker(index)
	return seat.global_position + Vector3(0.0, 2.66, 0.0)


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


func _build_room_shell() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("101c2a")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("91aeb2")
	environment.ambient_light_energy = 0.62
	world.environment = environment
	add_child(world)

	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = ROOM_RADIUS
	floor_mesh.bottom_radius = ROOM_RADIUS
	floor_mesh.height = 0.3
	floor_mesh.radial_segments = 8
	_add_mesh(self, "Octagonal floor", floor_mesh, Vector3(0.0, -0.16, 0.0), Color("24353b"))

	var ceiling_mesh := CylinderMesh.new()
	ceiling_mesh.top_radius = ROOM_RADIUS
	ceiling_mesh.bottom_radius = ROOM_RADIUS
	ceiling_mesh.height = 0.20
	ceiling_mesh.radial_segments = 8
	_add_mesh(self, "Octagonal ceiling", ceiling_mesh, Vector3(0.0, WALL_HEIGHT, 0.0), Color("172630"))

	var wall_width := 2.0 * ROOM_RADIUS * tan(PI / 8.0) + 0.08
	for side in range(8):
		var angle := float(side) * TAU / 8.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var wall := _add_box(
			self,
			"Wall_%d" % side,
			Vector3(wall_width, WALL_HEIGHT, 0.32),
			outward * ROOM_RADIUS + Vector3(0.0, WALL_HEIGHT * 0.5, 0.0),
			Color("19313a")
		)
		wall.rotation.y = PI * 0.5 - angle

	var lower_trim_mesh := CylinderMesh.new()
	lower_trim_mesh.top_radius = ROOM_RADIUS - 0.25
	lower_trim_mesh.bottom_radius = ROOM_RADIUS - 0.25
	lower_trim_mesh.height = 0.20
	lower_trim_mesh.radial_segments = 8
	_add_mesh(self, "Brass lower wall trim", lower_trim_mesh, Vector3(0.0, 0.22, 0.0), Color("947044"))

	var upper_trim_mesh := CylinderMesh.new()
	upper_trim_mesh.top_radius = ROOM_RADIUS - 0.20
	upper_trim_mesh.bottom_radius = ROOM_RADIUS - 0.20
	upper_trim_mesh.height = 0.12
	upper_trim_mesh.radial_segments = 8
	_add_mesh(self, "Brass upper wall trim", upper_trim_mesh, Vector3(0.0, 5.25, 0.0), Color("6e593a"))

	var cool_fill := DirectionalLight3D.new()
	cool_fill.name = "Cool window fill"
	cool_fill.rotation_degrees = Vector3(-30.0, -32.0, 0.0)
	cool_fill.light_color = Color("9ab8dc")
	cool_fill.light_energy = 0.42
	add_child(cool_fill)

	var table_spot := OmniLight3D.new()
	table_spot.name = "Warm card table light"
	table_spot.position = Vector3(0.0, 4.65, 0.0)
	table_spot.light_color = Color("ffc674")
	table_spot.light_energy = 2.2
	table_spot.omni_range = 10.5
	add_child(table_spot)

	var lamp_shape := CylinderMesh.new()
	lamp_shape.top_radius = 0.72
	lamp_shape.bottom_radius = 0.34
	lamp_shape.height = 0.34
	lamp_shape.radial_segments = 8
	_add_mesh(self, "Geometric lamp shade", lamp_shape, Vector3(0.0, 5.22, 0.0), Color("ad8550"))
	_add_box(self, "Lamp stem", Vector3(0.08, 0.50, 0.08), Vector3(0.0, 5.52, 0.0), Color("a17d4d"))


func _build_table() -> void:
	var table_base := CylinderMesh.new()
	table_base.top_radius = 2.67
	table_base.bottom_radius = 2.67
	table_base.height = 0.30
	table_base.radial_segments = 10
	_add_mesh(self, "Walnut table rim", table_base, Vector3(0.0, 1.04, 0.0), Color("64432e"))

	var felt := CylinderMesh.new()
	felt.top_radius = 2.53
	felt.bottom_radius = 2.53
	felt.height = 0.09
	felt.radial_segments = 10
	_add_mesh(self, "Emerald felt", felt, Vector3(0.0, 1.23, 0.0), Color("255348"))

	var underside := CylinderMesh.new()
	underside.top_radius = 2.42
	underside.bottom_radius = 1.75
	underside.height = 0.88
	underside.radial_segments = 8
	_add_mesh(self, "Octagonal table pedestal", underside, Vector3(0.0, 0.48, 0.0), Color("493020"))

	# Subtle flush center felt inlay so nothing obstructs showdown cards.
	var inlay := CylinderMesh.new()
	inlay.top_radius = 0.55
	inlay.bottom_radius = 0.55
	inlay.height = 0.004
	inlay.radial_segments = 10
	_add_mesh(self, "CenterFeltInlay", inlay, Vector3(0.0, 1.276, 0.0), Color("1f463d"))

	var card_area_root := Node3D.new()
	card_area_root.name = "CardAreas"
	add_child(card_area_root)
	for index in range(5):
		var marker := Marker3D.new()
		marker.name = "CardArea_%d" % index
		card_area_root.add_child(marker)
		card_areas.append(marker)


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
			# Keep the near-side chair empty so the camera occupies this seat.
			_add_box(seat, "Player seat", Vector3(1.35, 0.20, 1.15), Vector3(0.0, 0.64, 0.0), Color("42575a"))
			_add_box(seat, "Player chair back", Vector3(1.35, 1.1, 0.18), Vector3(0.0, 1.26, 0.54), Color("536568"))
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
		var accent: Color = bot_colors[index - 1]
		_add_box(seat, "Chair seat", Vector3(1.30, 0.20, 1.12), Vector3(0.0, 0.64, 0.0), accent.darkened(0.28))
		_add_box(seat, "Chair back", Vector3(1.30, 1.10, 0.18), Vector3(0.0, 1.26, 0.54), accent.darkened(0.06))
		_add_low_poly_figure(bot, accent)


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


func _build_windows() -> void:
	# Four simple observatory windows with a dark night sky and low-poly star marks.
	for wall_side in [0, 2, 4, 6]:
		var angle := float(wall_side) * TAU / 8.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var window := Node3D.new()
		window.name = "NightWindow_%d" % wall_side
		window.position = outward * (ROOM_RADIUS - 0.18) + Vector3(0.0, 3.25, 0.0)
		window.rotation.y = PI * 0.5 - angle
		add_child(window)
		_add_box(window, "Night sky", Vector3(2.35, 2.80, 0.08), Vector3(0.0, 0.0, 0.0), Color("0c1d35"))
		_add_box(window, "Left brass frame", Vector3(0.14, 3.02, 0.20), Vector3(-1.24, 0.0, -0.06), Color("896f48"))
		_add_box(window, "Right brass frame", Vector3(0.14, 3.02, 0.20), Vector3(1.24, 0.0, -0.06), Color("896f48"))
		_add_box(window, "Top brass frame", Vector3(2.60, 0.14, 0.20), Vector3(0.0, 1.50, -0.06), Color("896f48"))
		_add_box(window, "Bottom brass frame", Vector3(2.60, 0.14, 0.20), Vector3(0.0, -1.50, -0.06), Color("896f48"))
		_add_box(window, "Window crossbar", Vector3(2.35, 0.07, 0.16), Vector3(0.0, 0.0, -0.08), Color("725a3b"))
		var star_positions := [Vector2(-0.70, 0.84), Vector2(0.38, 0.92), Vector2(0.84, 0.22), Vector2(-0.35, -0.54), Vector2(0.61, -0.94)]
		for star_index in range(star_positions.size()):
			var star_pos: Vector2 = star_positions[star_index]
			_add_box(window, "Star_%d" % star_index, Vector3(0.08, 0.08, 0.04), Vector3(star_pos.x, star_pos.y, -0.06), Color("d9d2ae"))


func _build_decor() -> void:
	var cabinet := Node3D.new()
	cabinet.name = "Chart cabinet"
	cabinet.position = Vector3(-6.65, 0.85, -1.6)
	add_child(cabinet)
	_add_box(cabinet, "Cabinet body", Vector3(1.50, 1.70, 0.72), Vector3.ZERO, Color("4b3529"))
	for drawer in range(3):
		_add_box(cabinet, "Drawer_%d" % drawer, Vector3(1.25, 0.36, 0.08), Vector3(0.0, -0.48 + drawer * 0.48, 0.40), Color("6b4b34"))
		_add_box(cabinet, "Drawer pull_%d" % drawer, Vector3(0.16, 0.07, 0.07), Vector3(0.0, -0.48 + drawer * 0.48, 0.46), Color("c4a264"))

	# Place the wall clock on solid wall 7 (back-right) so it sits cleanly on its wall.
	var clock_angle := 7.0 * TAU / 8.0
	var clock_outward := Vector3(cos(clock_angle), 0.0, sin(clock_angle))
	var clock := Node3D.new()
	clock.name = "Observatory clock"
	clock.position = clock_outward * (ROOM_RADIUS - 0.24) + Vector3(0.0, 3.65, 0.0)
	clock.rotation.y = atan2(-clock_outward.x, -clock_outward.z)
	add_child(clock)
	var clock_rim := CylinderMesh.new()
	clock_rim.top_radius = 0.74
	clock_rim.bottom_radius = 0.74
	clock_rim.height = 0.10
	clock_rim.radial_segments = 12
	var rim := _add_mesh(clock, "Clock rim", clock_rim, Vector3(0.0, 0.0, -0.02), Color("896f48"))
	rim.rotation.x = PI * 0.5
	var clock_face := CylinderMesh.new()
	clock_face.top_radius = 0.64
	clock_face.bottom_radius = 0.64
	clock_face.height = 0.12
	clock_face.radial_segments = 12
	var face := _add_mesh(clock, "Clock face", clock_face, Vector3.ZERO, Color("dfd5bc"))
	face.rotation.x = PI * 0.5
	_add_box(clock, "Clock hand vertical", Vector3(0.045, 0.43, 0.035), Vector3(0.0, 0.08, 0.08), Color("31261e"))
	_add_box(clock, "Clock hand horizontal", Vector3(0.32, 0.045, 0.035), Vector3(0.12, -0.06, 0.08), Color("31261e"))


func _add_low_poly_figure(parent: Node3D, accent: Color) -> void:
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.38
	torso_mesh.height = 0.92
	torso_mesh.radial_segments = 7
	torso_mesh.rings = 3
	_add_mesh(parent, "Bot torso", torso_mesh, Vector3(0.0, 1.37, 0.0), accent)

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.31
	head_mesh.height = 0.58
	head_mesh.radial_segments = 7
	head_mesh.rings = 4
	_add_mesh(parent, "Bot head", head_mesh, Vector3(0.0, 2.04, 0.0), Color("d9b99a"))

	# A small accent block gives each bot a recognizable color from the player's seat.
	_add_box(parent, "Bot shoulder accent", Vector3(0.70, 0.18, 0.40), Vector3(0.0, 1.70, -0.30), accent.lightened(0.16))
	# Dark visor on the table-facing side of the head so figures read as opponents
	# looking across the table rather than blank pawns.
	_add_box(parent, "Bot visor", Vector3(0.36, 0.085, 0.08), Vector3(0.0, 2.07, -0.27), Color("1c2a31"))


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(parent, node_name, mesh, pos, color)


func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	instance.material_override = material
	parent.add_child(instance)
	return instance
