extends SceneTree
## Dev utility: launches the real scene windowed, drives key states including
## mid-deal, offer phase, top-down showdown theatre, menu, and 3/5-seat tables,
## and saves screenshots so layout/camera framing can be reviewed.

const OUT_DIR := "user://screenshots"

var _main: Variant


func _initialize() -> void:
	_run.call_deferred()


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


## Sets up a showdown with `challenger_count` challengers (1..4) and lets the
## real controller resolve it, so the capture shows the true theatre layout.
func _showdown_scene(c: GameController, challenger_count: int) -> void:
	var seats: int = 5 if challenger_count == 4 else 4
	var dealer_seat: int = seats - 1
	c.start_match(seats, _find_seed(seats, dealer_seat))
	_main.skip_animations()
	_set_hand(c, dealer_seat, [4, 4, 4, 4])
	_set_hand(c, 0, [0, 1, 2, 3])
	_set_hand(c, 1, [3, 3, 2, 2])
	_set_hand(c, 2, [1, 1, 0, 4])
	if seats > 4:
		_set_hand(c, 3, [2, 2, 3, 4])
		_set_hand(c, 4, [0, 0, 4, 4])
	_main._rebuild_cards()
	_main._on_bot_timer_timeout()
	for i in range(1, seats):
		if i == dealer_seat:
			continue
		if i < challenger_count:
			c._challenge(i)
		else:
			c._fold(i)
	c._challenge(0)


func _shot(file_name: String, frames: int = 4) -> void:
	var out_dir: String = ProjectSettings.globalize_path(OUT_DIR)
	var path: String = "%s/%s" % [out_dir, file_name]
	await process_frame
	for i in range(frames):
		await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	image.save_png(path)
	print("saved ", path, " ", image.get_size())


func _run() -> void:
	var out_dir: String = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: PackedScene = load("res://main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var c: GameController = _main.controller
	var hud: Variant = _main.hud

	# 1) Initial 4-seat deal with human as dealer (settled).
	var human_seed: int = _find_seed(4, 0)
	c.start_match(4, human_seed)
	_main.skip_animations()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _shot("01_deal_human_dealer.png")

	# 1b) Mid-deal animation shot (shuffle + flying cards).
	c.start_match(4, human_seed)
	await create_timer(0.78).timeout
	await _shot("01b_dealing_in_flight.png", 2)
	_main.skip_animations()

	# 1c-1e) Seated look-around shots to review the room set dressing.
	_main.view.reset_view()
	_main.view.rotation.y = deg_to_rad(58.0)
	_main.view.camera.rotation.x = deg_to_rad(2.0)
	await _shot("01c_look_left_west.png")
	_main.view.reset_view()
	_main.view.rotation.y = deg_to_rad(-58.0)
	_main.view.camera.rotation.x = deg_to_rad(2.0)
	await _shot("01d_look_right_east.png")
	_main.view.reset_view()
	_main.view.rotation.y = deg_to_rad(150.0)
	await _shot("01e_look_behind.png")
	_main.view.reset_view()
	_main.view.camera.rotation.x = deg_to_rad(-34.0)
	await _shot("01f_look_down_table.png")
	_main.view.reset_view()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# 2) Offer phase: bot seat 3 doubles with four aces, human is first offerer.
	var dealer3_seed: int = _find_seed(4, 3)
	c.start_match(4, dealer3_seed)
	_main.skip_animations()
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	_main._rebuild_cards()
	_main._on_bot_timer_timeout()
	await _shot("02_offer_phase.png")

	# 3) Top-down Showdown Theatre (multi-challenger showdown).
	c.human_request_offer(10000)
	_main._on_bot_timer_timeout()
	if c.can_human_challenge_or_fold():
		c.human_challenge()
	_set_hand(c, 1, [3, 3, 2, 2])
	c.challengers.append(1)
	var guard: int = 0
	while c.has_pending_bot_action() and guard < 20:
		c.advance_bot_action()
		guard += 1
	await create_timer(2.4).timeout
	_main.skip_animations()
	await _shot("03_showdown_result.png")
	c.start_next_round()
	await process_frame
	await process_frame
	_main.skip_animations()
	await process_frame

	# 3b-3d) Showdown layouts with 1, 3 and 4 challengers (no HUD overlaps).
	for setup in [[1, "03b_showdown_one_challenger.png"], [3, "03c_showdown_three_challengers.png"], [4, "03d_showdown_four_challengers.png"]]:
		_showdown_scene(c, int(setup[0]))
		await create_timer(2.4).timeout
		_main.skip_animations()
		await _shot(str(setup[1]))
		c.start_next_round()
		await process_frame
		await process_frame
		_main.skip_animations()
		await process_frame

	# 4) Menu overlay.
	hud._set_menu_visible(true)
	await _shot("04_menu.png")
	hud._set_menu_visible(false)

	# 5) Five-seat table.
	c.start_match(5, 17)
	_main.skip_animations()
	await _shot("05_five_seats.png")

	# 6) Three-seat table.
	c.start_match(3, 11)
	_main.skip_animations()
	await _shot("06_three_seats.png")

	print("capture complete")
	quit(0)
