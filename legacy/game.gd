extends Node3D

const STARTING_BANKROLL := 100000
const WIN_TARGET := 10000000
const RANK_NAMES := ["10", "Joker", "Queen", "King", "Ace"]
const HAND_NAMES := ["High card", "One pair", "Two pairs", "Three of a kind", "Four of a kind"]

var rng := RandomNumberGenerator.new()
var players: Array = []
var deck: Array[int] = []
var dealer_index := -1
var round_number := 0
var phase := ""
var status_text := ""
var last_result := ""
var revealed := false
var player_count := 4
var seat_visuals: Array[Node3D] = []
var card_visual_root: Node3D
var viewpoint: Node3D
var first_person_camera: Camera3D
var look_sensitivity := 0.0025

var player_picker: OptionButton
var status_label: Label
var players_label: Label
var hand_label: Label
var result_label: Label
var controls_label: Label
var offer_amount: SpinBox
var double_button: Button
var out_button: Button
var challenge_button: Button
var fold_button: Button
var offer_button: Button
var next_round_button: Button


func _ready() -> void:
	rng.randomize()
	_build_stage()
	_build_ui()
	_start_match(4)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		viewpoint.rotate_y(-event.relative.x * look_sensitivity)
		first_person_camera.rotation.x = clampf(
			first_person_camera.rotation.x - event.relative.y * look_sensitivity,
			deg_to_rad(-72.0),
			deg_to_rad(72.0)
		)


func _process(delta: float) -> void:
	if viewpoint == null or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var forward := -viewpoint.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := viewpoint.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var movement := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		movement += forward
	if Input.is_key_pressed(KEY_S):
		movement -= forward
	if Input.is_key_pressed(KEY_D):
		movement += right
	if Input.is_key_pressed(KEY_A):
		movement -= right
	if movement.length_squared() > 0.0:
		viewpoint.position += movement.normalized() * 3.0 * delta
		viewpoint.position.x = clampf(viewpoint.position.x, -6.0, 6.0)
		viewpoint.position.z = clampf(viewpoint.position.z, -5.5, 6.0)


func _build_stage() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("26333c")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c6d2d5")
	environment.ambient_light_energy = 0.65
	world.environment = environment
	add_child(world)

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	key_light.light_color = Color("ffe4b8")
	key_light.light_energy = 1.35
	add_child(key_light)
	var table_light := OmniLight3D.new()
	table_light.position = Vector3(0.0, 4.6, 0.0)
	table_light.light_color = Color("ffd391")
	table_light.light_energy = 1.5
	table_light.omni_range = 9.0
	add_child(table_light)

	viewpoint = Node3D.new()
	viewpoint.name = "FirstPersonView"
	viewpoint.position = Vector3(0.0, 1.62, 5.3)
	add_child(viewpoint)
	first_person_camera = Camera3D.new()
	first_person_camera.fov = 68.0
	viewpoint.add_child(first_person_camera)
	first_person_camera.current = true

	_add_box("Floor", Vector3(24.0, 0.25, 24.0), Vector3(0.0, -0.15, 0.0), Color("34434a"))
	_add_box("Back wall", Vector3(24.0, 8.0, 0.25), Vector3(0.0, 3.8, -7.0), Color("46545a"))
	_add_box("Left wall", Vector3(0.25, 8.0, 14.0), Vector3(-8.0, 3.8, 0.0), Color("3e4b51"))

	var tabletop := CylinderMesh.new()
	tabletop.top_radius = 2.7
	tabletop.bottom_radius = 2.7
	tabletop.height = 0.3
	tabletop.radial_segments = 10
	_add_mesh("Low-poly table", tabletop, Vector3(0.0, 1.05, 0.0), Color("704630"))

	var table_trim := CylinderMesh.new()
	table_trim.top_radius = 2.73
	table_trim.bottom_radius = 2.73
	table_trim.height = 0.08
	table_trim.radial_segments = 10
	_add_mesh("Table edge", table_trim, Vector3(0.0, 0.87, 0.0), Color("40291d"))

	for x in [-1.75, 1.75]:
		for z in [-1.65, 1.65]:
			_add_box("Table leg", Vector3(0.35, 1.0, 0.35), Vector3(x, 0.38, z), Color("573721"))

	seat_visuals.clear()
	var seat_colors := [Color("47b9c7"), Color("d96d54"), Color("d8a642"), Color("8f78c9"), Color("6caa73")]
	var seat_angles := [PI * 0.5, PI * 5.0 / 6.0, PI * 1.5, PI / 6.0, PI * 7.0 / 6.0]
	for i in range(5):
		var angle: float = seat_angles[i]
		var seat_pos := Vector3(cos(angle) * 4.15, 0.65, sin(angle) * 4.15)
		var chair_color: Color = seat_colors[i]
		var seat_root := Node3D.new()
		seat_root.name = "Seat%d" % i
		add_child(seat_root)
		seat_visuals.append(seat_root)
		if i == 0:
			continue
		var seat_mesh := BoxMesh.new()
		seat_mesh.size = Vector3(1.25, 0.22, 1.1)
		_add_mesh_to(seat_root, "Chair seat %d" % i, seat_mesh, seat_pos, chair_color.darkened(0.12))
		var back_pos := seat_pos + Vector3(cos(angle) * 0.53, 0.72, sin(angle) * 0.53)
		var back_mesh := BoxMesh.new()
		back_mesh.size = Vector3(1.25, 1.15, 0.2)
		var chair_back := _add_mesh_to(seat_root, "Chair back %d" % i, back_mesh, back_pos, chair_color)
		chair_back.rotation.y = angle + PI * 0.5
		var body := _add_mesh_to(seat_root, "Pawn body %d" % i, _make_low_poly_sphere(0.38, 0.78), seat_pos + Vector3(0.0, 0.95, 0.0), chair_color)
		body.rotation.y = angle + PI
		_add_mesh_to(seat_root, "Pawn head %d" % i, _make_low_poly_sphere(0.29, 0.58), seat_pos + Vector3(0.0, 1.55, 0.0), Color("e7c5a2"))

	card_visual_root = Node3D.new()
	card_visual_root.name = "TableCards"
	add_child(card_visual_root)


func _make_low_poly_sphere(radius: float, height: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 7
	mesh.rings = 4
	return mesh


func _add_box(node_name: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(node_name, mesh, pos, color)


func _add_mesh(node_name: String, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	return _add_mesh_to(self, node_name, mesh, pos, color)


func _add_mesh_to(parent: Node3D, node_name: String, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _refresh_table_cards() -> void:
	if card_visual_root == null or players.is_empty():
		return
	for child in card_visual_root.get_children():
		child.queue_free()
	var short_names := ["10", "J", "Q", "K", "A"]
	for player_index in range(players.size()):
		var angle := PI * 0.5 + float(player_index) * TAU / float(players.size())
		var card_center := Vector3(cos(angle) * 1.63, 1.25, sin(angle) * 1.63)
		var tangent := Vector3(sin(angle), 0.0, -cos(angle))
		var hand: Array = players[player_index]["hand"]
		for card_index in range(hand.size()):
			var card_root := Node3D.new()
			card_root.position = card_center + tangent * (float(card_index) - 1.5) * 0.52
			card_root.rotation.y = PI * 0.5 - angle
			card_visual_root.add_child(card_root)
			var card_mesh := BoxMesh.new()
			card_mesh.size = Vector3(0.46, 0.055, 0.66)
			var face_up := player_index == 0 or revealed
			var card_color := Color("eee8d9") if face_up else Color("31576b")
			var card := _add_mesh_to(card_root, "Card", card_mesh, Vector3.ZERO, card_color)
			if face_up:
				var label := Label3D.new()
				label.text = str(short_names[int(hand[card_index])])
				label.font_size = 48
				label.pixel_size = 0.0025
				label.modulate = Color("2c2420")
				label.position = Vector3(0.0, 0.032, 0.0)
				label.rotation.x = -PI * 0.5
				card_root.add_child(label)


func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	canvas.add_child(root)
	var reticle := Label.new()
	reticle.text = "+"
	reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reticle.add_theme_font_size_override("font_size", 14)
	reticle.anchor_left = 0.5
	reticle.anchor_top = 0.5
	reticle.anchor_right = 0.5
	reticle.anchor_bottom = 0.5
	reticle.offset_left = -8.0
	reticle.offset_top = -8.0
	reticle.offset_right = 8.0
	reticle.offset_bottom = 8.0
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(reticle)

	var header := PanelContainer.new()
	header.position = Vector2(24.0, 24.0)
	header.custom_minimum_size = Vector2(470.0, 155.0)
	root.add_child(header)
	_style_panel(header)
	var header_box := VBoxContainer.new()
	header.add_child(header_box)

	var title := Label.new()
	title.text = "DEALER'S CALL"
	title.add_theme_font_size_override("font_size", 21)
	header_box.add_child(title)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 36.0
	header_box.add_child(status_label)

	players_label = Label.new()
	players_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	players_label.add_theme_font_size_override("font_size", 14)
	header_box.add_child(players_label)
	controls_label = Label.new()
	controls_label.text = "WASD move  •  mouse look  •  ESC toggles cursor"
	controls_label.add_theme_font_size_override("font_size", 13)
	header_box.add_child(controls_label)

	var footer := PanelContainer.new()
	footer.anchor_left = 0.0
	footer.anchor_top = 1.0
	footer.anchor_right = 0.0
	footer.anchor_bottom = 1.0
	footer.offset_left = 24.0
	footer.offset_top = -214.0
	footer.offset_right = 760.0
	footer.offset_bottom = -20.0
	root.add_child(footer)
	_style_panel(footer)
	var footer_box := VBoxContainer.new()
	footer.add_child(footer_box)

	hand_label = Label.new()
	hand_label.add_theme_font_size_override("font_size", 18)
	hand_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hand_label.custom_minimum_size.y = 32.0
	footer_box.add_child(hand_label)

	result_label = Label.new()
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_label.add_theme_font_size_override("font_size", 14)
	result_label.custom_minimum_size.y = 28.0
	footer_box.add_child(result_label)

	var match_row := HBoxContainer.new()
	footer_box.add_child(match_row)
	var player_count_label := Label.new()
	player_count_label.text = "Players"
	match_row.add_child(player_count_label)
	player_picker = OptionButton.new()
	for count in range(3, 6):
		player_picker.add_item("%d total" % count, count)
	player_picker.select(1)
	match_row.add_child(player_picker)
	var new_match_button := Button.new()
	new_match_button.text = "New match"
	new_match_button.pressed.connect(_on_new_match_pressed)
	match_row.add_child(new_match_button)

	var offer_row := HBoxContainer.new()
	footer_box.add_child(offer_row)
	var offer_label := Label.new()
	offer_label.text = "Ask dealer to pay:"
	offer_row.add_child(offer_label)
	offer_amount = SpinBox.new()
	offer_amount.min_value = 10000.0
	offer_amount.max_value = float(STARTING_BANKROLL)
	offer_amount.step = 10000.0
	offer_amount.value = 50000.0
	offer_amount.prefix = "$"
	offer_amount.custom_minimum_size.x = 125.0
	offer_row.add_child(offer_amount)
	offer_button = Button.new()
	offer_button.text = "Request deal"
	offer_button.pressed.connect(_on_offer_pressed)
	offer_row.add_child(offer_button)

	var action_row := HBoxContainer.new()
	footer_box.add_child(action_row)
	double_button = Button.new()
	double_button.text = "Double my bankroll"
	double_button.pressed.connect(_on_double_pressed)
	action_row.add_child(double_button)
	out_button = Button.new()
	out_button.text = "Out"
	out_button.pressed.connect(_on_out_pressed)
	action_row.add_child(out_button)
	challenge_button = Button.new()
	challenge_button.text = "Challenge dealer"
	challenge_button.pressed.connect(_on_challenge_pressed)
	action_row.add_child(challenge_button)
	fold_button = Button.new()
	fold_button.text = "Fold"
	fold_button.pressed.connect(_on_fold_pressed)
	action_row.add_child(fold_button)
	next_round_button = Button.new()
	next_round_button.text = "Next round"
	next_round_button.pressed.connect(_on_next_round_pressed)
	action_row.add_child(next_round_button)


func _style_panel(panel: PanelContainer) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.07, 0.075, 0.84)
	style.border_color = Color(0.55, 0.42, 0.25, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	panel.add_theme_stylebox_override("panel", style)


func _start_match(count: int) -> void:
	player_count = clampi(count, 3, 5)
	players.clear()
	for i in range(player_count):
		var player_name := "YOU" if i == 0 else "BOT %d" % i
		players.append({
			"name": player_name,
			"bankroll": STARTING_BANKROLL,
			"hand": [],
			"folded": false,
			"doubled": false,
			"human": i == 0,
		})
	for seat_index in range(seat_visuals.size()):
		seat_visuals[seat_index].visible = seat_index < player_count
	dealer_index = rng.randi_range(0, player_count - 1)
	round_number = 0
	last_result = "New match: $100,000 starting bankroll; first to $10,000,000 and a round win takes it."
	_start_round()


func _start_round() -> void:
	round_number += 1
	revealed = false
	deck.clear()
	for rank in range(5):
		for copy in range(4):
			deck.append(rank)
	deck.shuffle()
	for player in players:
		player["hand"] = []
		player["folded"] = false
		player["doubled"] = false
	for card_index in range(4):
		for player in players:
			player["hand"].append(deck.pop_back())
	_refresh_table_cards()
	status_text = "Round %d: cards are dealt." % round_number
	if dealer_index == 0:
		phase = "human_dealer_decision"
		status_text += " You're the dealer. Choose to double or go out."
	else:
		_bot_double(dealer_index)
		phase = "human_response"
		status_text += " %s is dealer and doubled their bankroll. Decide whether to request a deal, challenge, or fold." % players[dealer_index]["name"]
	_refresh_ui()


func _bot_double(index: int) -> void:
	if not players[index]["doubled"]:
		players[index]["bankroll"] *= 2
		players[index]["doubled"] = true


func _on_new_match_pressed() -> void:
	_start_match(player_picker.get_selected_id())


func _on_double_pressed() -> void:
	if phase != "human_dealer_decision" or players[0]["doubled"]:
		return
	players[0]["bankroll"] *= 2
	players[0]["doubled"] = true
	status_text = "You doubled your bankroll. Bots now decide whether to challenge."
	var challengers := _bot_challenge_list()
	_resolve_showdown(challengers)


func _on_out_pressed() -> void:
	if phase != "human_dealer_decision":
		return
	players[0]["folded"] = true
	status_text = "You went out as dealer. The next player takes the dealer role with the same cards."
	var next_dealer := _next_active_player(0)
	if next_dealer == -1:
		_end_round(dealer_index, "No active player took over the dealer role.")
		return
	dealer_index = next_dealer
	if dealer_index == 0:
		phase = "human_dealer_decision"
		_refresh_ui()
	else:
		_bot_double(dealer_index)
		status_text = "%s takes over, doubles their bankroll, and faces the remaining players." % players[dealer_index]["name"]
		_resolve_showdown(_bot_challenge_list())


func _on_offer_pressed() -> void:
	if phase != "human_response" or players[dealer_index]["human"]:
		return
	var requested := mini(int(offer_amount.value), int(players[dealer_index]["bankroll"]))
	var dealer_score: Array = _evaluate_hand(players[dealer_index]["hand"])
	var max_offer := int(float(players[dealer_index]["bankroll"]) * 0.12)
	var accepts: bool = requested <= max_offer and (int(dealer_score[0]) <= 1 or rng.randf() < 0.2)
	if accepts:
		players[dealer_index]["bankroll"] -= requested
		players[0]["bankroll"] += requested
		players[0]["folded"] = true
		status_text = "%s accepted your $%s offer and paid you. You folded; remaining bots act." % [players[dealer_index]["name"], _format_money(requested)]
		_resolve_showdown(_bot_challenge_list())
	else:
		status_text = "%s refused the $%s offer. You can still challenge or fold." % [players[dealer_index]["name"], _format_money(requested)]
		_refresh_ui()


func _on_challenge_pressed() -> void:
	if phase != "human_response":
		return
	status_text = "You challenged. All challengers reveal together."
	var challengers := _bot_challenge_list()
	if not players[0]["folded"]:
		challengers.append(0)
	_resolve_showdown(challengers)


func _on_fold_pressed() -> void:
	if phase != "human_response":
		return
	players[0]["folded"] = true
	status_text = "You folded. Remaining bots decide together."
	_resolve_showdown(_bot_challenge_list())


func _bot_challenge_list() -> Array[int]:
	var challengers: Array[int] = []
	for i in range(players.size()):
		if i == dealer_index or i == 0 or players[i]["folded"]:
			continue
		var score: Array = _evaluate_hand(players[i]["hand"])
		var chance := 0.15
		if score[0] == 1:
			chance = 0.42
		elif score[0] == 2:
			chance = 0.78
		elif score[0] >= 3:
			chance = 1.0
		if rng.randf() < chance:
			challengers.append(i)
	return challengers


func _resolve_showdown(challengers: Array[int]) -> void:
	phase = "resolving"
	if challengers.is_empty():
		_end_round(dealer_index, "Nobody challenged. The dealer wins the round and keeps their bankroll.")
		return
	revealed = true
	_refresh_table_cards()

	var dealer_score: Array = _evaluate_hand(players[dealer_index]["hand"])
	var winning_challengers: Array[int] = []
	var lines: Array[String] = []
	for challenger_index in challengers:
		var challenger_score: Array = _evaluate_hand(players[challenger_index]["hand"])
		var comparison := _compare_scores(challenger_score, dealer_score)
		var label := "%s: %s (%s)" % [players[challenger_index]["name"], _hand_name(challenger_score), _hand_text(players[challenger_index]["hand"])]
		if comparison > 0:
			players[challenger_index]["bankroll"] *= 2
			winning_challengers.append(challenger_index)
			label += " — beats dealer; bankroll doubled."
		elif comparison < 0:
			players[challenger_index]["bankroll"] = int(players[challenger_index]["bankroll"] / 2)
			label += " — loses; bankroll halved."
		else:
			label += " — tie; no bankroll change."
		lines.append(label)

	var round_winner := dealer_index
	if not winning_challengers.is_empty():
		players[dealer_index]["bankroll"] = int(players[dealer_index]["bankroll"] / 2)
		var strongest := winning_challengers[0]
		for contender in winning_challengers.slice(1):
			if _compare_scores(_evaluate_hand(players[contender]["hand"]), _evaluate_hand(players[strongest]["hand"])) > 0:
				strongest = contender
		dealer_index = strongest
		round_winner = strongest
		lines.append("Dealer loses once and halves their bankroll. %s becomes the next dealer." % players[strongest]["name"])
	else:
		lines.append("No challenger beat the dealer. %s wins the round and remains dealer." % players[dealer_index]["name"])

	_end_round(round_winner, "\n".join(lines))


func _end_round(winner_index: int, summary: String) -> void:
	phase = "round_end"
	last_result = summary
	var winner_name: String = players[winner_index]["name"]
	if int(players[winner_index]["bankroll"]) >= WIN_TARGET:
		phase = "game_over"
		status_text = "%s reached $10,000,000 and won the round — GAME OVER!" % winner_name
	else:
		status_text = "%s wins the round. Start the next round when ready." % winner_name
	_refresh_ui()


func _on_next_round_pressed() -> void:
	if phase == "round_end":
		_start_round()
	elif phase == "game_over":
		_start_match(player_count)


func _next_active_player(from_index: int) -> int:
	for distance in range(1, players.size() + 1):
		var candidate := (from_index + distance) % players.size()
		if not players[candidate]["folded"]:
			return candidate
	return -1


func _evaluate_hand(hand: Array) -> Array:
	var counts := {}
	for rank in hand:
		counts[rank] = int(counts.get(rank, 0)) + 1
	var ranks: Array = counts.keys()
	ranks.sort()
	ranks.reverse()
	var four_rank := -1
	var three_rank := -1
	var pairs: Array[int] = []
	var singles: Array[int] = []
	for rank in ranks:
		var count: int = counts[rank]
		if count == 4:
			four_rank = rank
		elif count == 3:
			three_rank = rank
		elif count == 2:
			pairs.append(rank)
		else:
			singles.append(rank)
	if four_rank >= 0:
		return [4, four_rank]
	if three_rank >= 0:
		return [3, three_rank] + singles
	if pairs.size() >= 2:
		return [2, pairs[0], pairs[1]] + singles
	if pairs.size() == 1:
		return [1, pairs[0]] + singles
	return [0] + ranks


func _compare_scores(left: Array, right: Array) -> int:
	var count: int = maxi(left.size(), right.size())
	for i in range(count):
		var left_value: int = left[i] if i < left.size() else -1
		var right_value: int = right[i] if i < right.size() else -1
		if left_value > right_value:
			return 1
		if left_value < right_value:
			return -1
	return 0


func _hand_name(score: Array) -> String:
	return HAND_NAMES[int(score[0])]


func _hand_text(hand: Array) -> String:
	var card_names: Array[String] = []
	for rank in hand:
		card_names.append(RANK_NAMES[int(rank)])
	return "[" + ", ".join(card_names) + "]"


func _format_money(value: int) -> String:
	var digits := str(value)
	var output := ""
	while digits.length() > 3:
		output = "," + digits.substr(digits.length() - 3, 3) + output
		digits = digits.substr(0, digits.length() - 3)
	return digits + output


func _refresh_ui() -> void:
	if players.is_empty():
		return
	status_label.text = "ROUND %d   •   %s" % [round_number, status_text]
	var player_lines: Array[String] = []
	for i in range(players.size()):
		var marker := " [DEALER]" if i == dealer_index else ""
		var folded_text := " [OUT]" if players[i]["folded"] else ""
		var line := "%s%s%s   $%s" % [players[i]["name"], marker, folded_text, _format_money(int(players[i]["bankroll"]))]
		if revealed:
			line += "   " + _hand_text(players[i]["hand"])
		player_lines.append(line)
	players_label.text = "\n".join(player_lines)
	hand_label.text = "YOUR HAND: %s    •    %s" % [_hand_text(players[0]["hand"]), _hand_name(_evaluate_hand(players[0]["hand"]))]
	result_label.text = last_result
	var human_is_dealer := dealer_index == 0
	double_button.visible = phase == "human_dealer_decision" and not bool(players[0]["doubled"])
	out_button.visible = phase == "human_dealer_decision"
	challenge_button.visible = phase == "human_response"
	fold_button.visible = phase == "human_response"
	offer_button.visible = phase == "human_response" and not human_is_dealer
	offer_amount.visible = phase == "human_response" and not human_is_dealer
	next_round_button.visible = phase == "round_end" or phase == "game_over"
	if phase == "game_over":
		next_round_button.text = "New match"
	else:
		next_round_button.text = "Next round"
