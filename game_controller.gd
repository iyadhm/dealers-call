class_name GameController
extends RefCounted
## Authoritative rules engine and round state machine for Dealer's Call.
## Contains no visual nodes: presentation layers read public state and listen
## to signals. All decisions (human UI buttons and bot brains) go through here.

signal state_changed
signal cards_dealt
signal showdown_revealed(result: Dictionary)
signal round_ended(result: Dictionary)
signal game_ended(winner_index: int)
signal bankroll_changed(player_index: int, old_value: int, new_value: int, reason: String)
signal dealer_changed(old_index: int, new_index: int)
signal sfx_requested(cue: String)
signal log_added(entry: String)

const STARTING_BANKROLL := 100000
const WIN_TARGET := 10000000
const MIN_SEATS := 3
const MAX_SEATS := 5
const HUMAN_INDEX := 0
const EVENT_LOG_LIMIT := 6
## Each non-dealer may request (or change) a deal this many times per round.
## After the last request is refused, that player must challenge or fold.
const MAX_DEAL_REQUESTS := 3

# Phases of a round. Showdown resolves synchronously into ROUND_END or GAME_OVER.
const PHASE_DEALER_CHOICE := "dealer_choice"
const PHASE_TAKEOVER := "takeover"
const PHASE_OFFERS := "offers"
const PHASE_OFFER_RESPONSE := "offer_response"
const PHASE_CHALLENGE_DECISION := "challenge_decision"
const PHASE_ROUND_END := "round_end"
const PHASE_GAME_OVER := "game_over"

## Eight table characters: casual Egyptian friends. Each one can be the
## player's pick or a bot: the profile is the bot style (cautious / deal / bold)
## and the accent is the character's color for name plates and chip stacks.
## skin / hair / top are used for the small menu portrait. The first four are
## the default bot line-up for seats 1..4 in a plain start_match() call.
## "in_menu": false keeps a character off the picker for now (Nour, Ziad,
## Youssef); it still exists as a bot and its model stays in the game.
const BOT_ROSTER: Array[Dictionary] = [
	{"id": "abdeen", "name": "Abdeen", "profile": "cautious", "accent": "9a7fe0", "skin": "c79a76", "hair": "241b17", "top": "3b4859", "blurb": "Jacket over a hoodie, hood up, hair swept forward. Watches before he acts."},
	{"id": "iyad", "name": "Iyad", "profile": "deal", "accent": "e0a43c", "skin": "d2a987", "hair": "4a3324", "top": "2f7a3e", "blurb": "Green jacket with the hood up, black cap under it. Likes to talk a deal."},
	{"id": "malek", "name": "Malek", "profile": "bold", "accent": "4f9fe0", "skin": "6f4a33", "hair": "1c1614", "top": "2f5fc4", "blurb": "Blue hoodie, short hair, long face. Calm, bold calls."},
	{"id": "karim", "name": "Karim", "profile": "bold", "accent": "6cc58a", "skin": "5e3d2b", "hair": "1a1512", "top": "14213d", "blurb": "Dark blue pullover, clean fade, black pants. Bold and neat."},
	{"id": "nour", "name": "Nour", "profile": "bold", "accent": "d9689a", "skin": "6a4632", "hair": "1f1815", "top": "d9a441", "in_menu": false, "blurb": "Curly puff, gold hoops, mustard cardigan. Lively and bold."},
	{"id": "farida", "name": "Farida", "profile": "cautious", "accent": "e0785a", "skin": "e3bd9c", "hair": "3a261c", "top": "efe2c8", "blurb": "Long dark hair, cream hoodie. Careful and quiet."},
	{"id": "ziad", "name": "Ziad", "profile": "deal", "accent": "f0c36a", "skin": "c8966a", "hair": "2a1e18", "top": "d9d2c0", "in_menu": false, "blurb": "Backward cap, open checkered shirt. Always ready to deal."},
	{"id": "youssef", "name": "Youssef", "profile": "cautious", "accent": "9fb6c9", "skin": "d8b28c", "hair": "2f2219", "top": "8a8f96", "in_menu": false, "blurb": "Glasses, grey crewneck. Thinks twice before folding."},
]
const DEFAULT_HUMAN_ACCENT := "4f9fe0"
const DEFAULT_HUMAN_CHARACTER := "malek"


static func character_ids() -> Array[String]:
	var ids: Array[String] = []
	for info in BOT_ROSTER:
		ids.append(str(info["id"]))
	return ids


static func character_info(id: String) -> Dictionary:
	for info in BOT_ROSTER:
		if str(info["id"]) == id:
			return info
	return {}


static func character_info_or_default(id: String) -> Dictionary:
	var info: Dictionary = character_info(id)
	if info.is_empty():
		return BOT_ROSTER[0]
	return info


## True when the character shows on the main menu picker.
static func character_in_menu(id: String) -> bool:
	var info: Dictionary = character_info(id)
	return not info.is_empty() and bool(info.get("in_menu", true))


class Seat extends RefCounted:
	var name: String = ""
	var character_id: String = ""
	var bankroll: int = 0
	var hand: Array[int] = []
	var folded: bool = false
	var doubled: bool = false
	var deal_requests: int = 0
	var last_request_amount: int = 0
	var eliminated: bool = false
	var human: bool = false
	var profile: String = "bold"
	var accent: Color = Color(1.0, 1.0, 1.0)


var rng := RandomNumberGenerator.new()
var players: Array[Seat] = []
var seat_count: int = 4
var dealer_index: int = -1
var round_number: int = 0
var phase: String = ""
var current_offerer: int = -1
var pending_offer: Dictionary = {}
var challengers: Array[int] = []
var last_showdown: Dictionary = {}
var last_round_winner: int = -1
var match_winner: int = -1
## Winning prize: a round winner reaches this bankroll or more and takes the
## match. Chosen in the main menu and kept across rematches.
var win_target: int = WIN_TARGET
var status_text: String = ""
var human_takeover_choice: String = ""
var human_name: String = "You"
var human_character_id: String = ""
var _bot_ids: Array[String] = []
var event_log: Array[String] = []

var _offer_queue: Array[int] = []
var _takeover_candidates: Array[int] = []
var _takeover_choices: Dictionary = {}
var _old_dealer: int = -1
var _seat_configs: Array[Dictionary] = []
## Online play: the host runs the rules with third-person text and several
## human seats; clients only receive snapshots and never run bots. The hook
## intercepts the local human's actions and routes them through the session.
var third_person: bool = false
var action_hook: Callable = Callable()
var simulate_bots: bool = true
var _snap_show_key: String = ""


# ---------------------------------------------------------------------------
# Match and round setup
# ---------------------------------------------------------------------------

## Starts a fresh match. The optional profile keeps the old two-argument
## behaviour: player_name "You", default teal accent and the first four
## roster characters as bots. Pass a player_character id and bot_character_ids
## (from the main menu) to use any of the eight characters.
func start_match(seat_total: int, seed_value: int = 0, player_name: String = "You", player_character: String = "", bot_character_ids: Array[String] = []) -> void:
	third_person = false
	simulate_bots = true
	_seat_configs.clear()
	seat_count = clampi(seat_total, MIN_SEATS, MAX_SEATS)
	human_name = player_name.strip_edges()
	if human_name == "":
		human_name = "You"
	human_character_id = player_character
	_bot_ids = bot_character_ids.duplicate()
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	players.clear()
	for i in range(seat_count):
		players.append(_build_seat(i))
	dealer_index = rng.randi_range(0, seat_count - 1)
	round_number = 0
	match_winner = -1
	last_showdown = {}
	last_round_winner = -1
	current_offerer = -1
	pending_offer = {}
	challengers.clear()
	_offer_queue.clear()
	_takeover_candidates.clear()
	_takeover_choices.clear()
	human_takeover_choice = ""
	_old_dealer = -1
	event_log.clear()
	phase = ""
	status_text = "New match: $%s each. First to $%s and a round win takes it." % [
		format_money(STARTING_BANKROLL), format_money(win_target)
	]
	_log(status_text)
	sfx_requested.emit("shuffle")
	_start_round()


## Starts an online match on the host. seat_configs has one entry per seat:
## {"name": ..., "character": ..., "human": bool}. Bot seats use the
## character's own name and style; missing entries fall back to the roster.
func start_online_match(seat_total: int, seed_value: int, seat_configs: Array[Dictionary]) -> void:
	third_person = true
	simulate_bots = true
	_seat_configs = seat_configs.duplicate(true)
	seat_count = clampi(seat_total, MIN_SEATS, MAX_SEATS)
	human_name = "You"
	human_character_id = ""
	_bot_ids.clear()
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	players.clear()
	for i in range(seat_count):
		var seat := Seat.new()
		var cfg: Dictionary = seat_configs[i] if i < seat_configs.size() else {}
		var info: Dictionary = character_info(str(cfg.get("character", "")))
		if bool(cfg.get("human", false)):
			seat.human = true
			seat.profile = "human"
			var picked_name: String = str(cfg.get("name", "Player")).strip_edges()
			if picked_name == "":
				picked_name = "Player"
			seat.name = picked_name
			if not info.is_empty():
				seat.character_id = str(info["id"])
				seat.accent = Color(str(info["accent"]))
			else:
				seat.accent = Color(DEFAULT_HUMAN_ACCENT)
			if i == HUMAN_INDEX:
				human_name = seat.name
				human_character_id = seat.character_id
		else:
			if info.is_empty():
				info = BOT_ROSTER[mini(maxi(0, i - 1), 3)]
			seat.name = str(info["name"])
			seat.character_id = str(info["id"])
			seat.profile = str(info["profile"])
			seat.accent = Color(str(info["accent"]))
			_bot_ids.append(seat.character_id)
		seat.bankroll = STARTING_BANKROLL
		players.append(seat)
	dealer_index = rng.randi_range(0, seat_count - 1)
	round_number = 0
	match_winner = -1
	last_showdown = {}
	last_round_winner = -1
	current_offerer = -1
	pending_offer = {}
	challengers.clear()
	_offer_queue.clear()
	_takeover_candidates.clear()
	_takeover_choices.clear()
	human_takeover_choice = ""
	_old_dealer = -1
	event_log.clear()
	phase = ""
	status_text = "New match: $%s each. First to $%s and a round win takes it." % [
		format_money(STARTING_BANKROLL), format_money(win_target)
	]
	_log(status_text)
	sfx_requested.emit("shuffle")
	_start_round()


## Sets the winning prize (win target). The value stays for the next match
## and for rematches; nothing changes in a match that is already running.
func set_win_target(value: int) -> void:
	win_target = maxi(1, value)


func start_next_round() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("next_round", 0))
	return apply_next_round()


func apply_next_round() -> bool:
	if phase == PHASE_ROUND_END:
		_start_round()
		return true
	if phase == PHASE_GAME_OVER:
		_restart_match()
		return true
	return false


func _restart_match() -> void:
	if not _seat_configs.is_empty():
		start_online_match(seat_count, 0, _seat_configs)
		return
	start_match(seat_count, 0, human_name, human_character_id, _bot_ids)


func _build_seat(index: int) -> Seat:
	var seat := Seat.new()
	if index == HUMAN_INDEX:
		seat.name = human_name
		seat.human = true
		seat.profile = "human"
		var human_info: Dictionary = character_info(human_character_id)
		seat.character_id = human_character_id if not human_info.is_empty() else ""
		seat.accent = Color(str(human_info.get("accent", DEFAULT_HUMAN_ACCENT)))
	else:
		var info: Dictionary = {}
		if index - 1 < _bot_ids.size():
			info = character_info(_bot_ids[index - 1])
		if info.is_empty():
			# Plain start_match() keeps the classic four-character line-up.
			info = BOT_ROSTER[mini(index - 1, 3)]
		seat.name = str(info["name"])
		seat.character_id = str(info["id"])
		seat.profile = str(info["profile"])
		seat.accent = Color(str(info["accent"]))
	seat.bankroll = STARTING_BANKROLL
	return seat


func _start_round() -> void:
	round_number += 1
	for seat in players:
		seat.hand.clear()
		if seat.bankroll <= 0:
			seat.bankroll = 0
			seat.eliminated = true
		seat.folded = seat.eliminated
		seat.doubled = false
		seat.deal_requests = 0
		seat.last_request_amount = 0

	var active: Array[int] = _active_indices()
	if active.is_empty():
		# Defensive recovery; at least one seat always has points in normal play.
		_restart_match()
		return
	var previous_dealer: int = dealer_index
	if active.size() == 1:
		# Sole survivor automatically takes the dealer role.
		dealer_index = active[0]
	elif dealer_index < 0 or dealer_index >= players.size() or players[dealer_index].eliminated:
		dealer_index = _next_active_clockwise(dealer_index)
	if dealer_index != previous_dealer and previous_dealer >= 0:
		dealer_changed.emit(previous_dealer, dealer_index)

	var deck: Array[int] = GameRules.create_deck(rng)
	for card_slot in range(GameRules.CARDS_PER_HAND):
		for idx in active:
			players[idx].hand.append(deck.pop_back())

	current_offerer = -1
	pending_offer = {}
	challengers.clear()
	_offer_queue.clear()
	_takeover_candidates.clear()
	_takeover_choices.clear()
	human_takeover_choice = ""
	_old_dealer = -1
	last_showdown = {}
	last_round_winner = -1
	phase = PHASE_DEALER_CHOICE

	var round_note := "Round %d: fresh hands dealt." % round_number
	if active.size() == 1:
		round_note += " Only %s remains; they automatically take the dealer role." % players[dealer_index].name
	_log(round_note)
	cards_dealt.emit()
	sfx_requested.emit("deal")
	_set_dealer_choice_status()
	state_changed.emit()


func _set_dealer_choice_status() -> void:
	var dealer_name: String = players[dealer_index].name
	if _is_you(dealer_index):
		if players[HUMAN_INDEX].doubled:
			status_text = "Round %d. You are the dealer but already doubled this round. You can only go Out." % round_number
		else:
			status_text = "Round %d. You are the dealer. Double your bankroll (once per round) or go Out and let someone else take the role." % round_number
	else:
		status_text = "Round %d. %s is the dealer and is deciding whether to double or go out." % [round_number, dealer_name]


func _active_indices() -> Array[int]:
	var active: Array[int] = []
	for i in range(players.size()):
		if not players[i].eliminated:
			active.append(i)
	return active


func _next_active_clockwise(from_index: int) -> int:
	var count: int = players.size()
	for step in range(1, count + 1):
		var idx: int = posmod(from_index + step, count)
		if not players[idx].eliminated:
			return idx
	return -1


# ---------------------------------------------------------------------------
# Dealer choice
# ---------------------------------------------------------------------------

func can_seat_double(index: int) -> bool:
	return (
		phase == PHASE_DEALER_CHOICE
		and dealer_index == index
		and index >= 0 and index < players.size()
		and not players[index].eliminated
		and not players[index].doubled
	)


func can_seat_go_out(index: int) -> bool:
	return (
		phase == PHASE_DEALER_CHOICE
		and dealer_index == index
		and index >= 0 and index < players.size()
		and not players[index].eliminated
	)


func can_human_double() -> bool:
	return can_seat_double(HUMAN_INDEX)


func can_human_go_out() -> bool:
	return can_seat_go_out(HUMAN_INDEX)


func human_double() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("double", 0))
	return seat_double(HUMAN_INDEX)


func human_go_out() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("go_out", 0))
	return seat_go_out(HUMAN_INDEX)


func seat_double(index: int) -> bool:
	if not can_seat_double(index):
		return false
	_apply_double(index)
	if _is_you(index):
		_log("You double your bankroll to $%s." % format_money(players[index].bankroll))
	else:
		_log("%s doubles their bankroll to $%s." % [players[index].name, format_money(players[index].bankroll)])
	_begin_offers()
	return true


func seat_go_out(index: int) -> bool:
	if not can_seat_go_out(index):
		return false
	_dealer_go_out()
	return true


func _apply_double(index: int) -> void:
	var seat: Seat = players[index]
	var old_value: int = seat.bankroll
	seat.bankroll = GameRules.double_bankroll(seat.bankroll)
	seat.doubled = true
	bankroll_changed.emit(index, old_value, seat.bankroll, "double")
	sfx_requested.emit("double")


func _dealer_go_out() -> void:
	var old_dealer: int = dealer_index
	var old_seat: Seat = players[old_dealer]
	old_seat.folded = true
	if _is_you(old_dealer):
		_log("You go Out as dealer and fold for this round.")
	else:
		_log("%s goes Out as dealer and folds for this round." % old_seat.name)
	sfx_requested.emit("out")
	_old_dealer = old_dealer
	_open_takeover(old_dealer)


# ---------------------------------------------------------------------------
# Dealer takeover after Out
# ---------------------------------------------------------------------------

func _open_takeover(old_dealer: int) -> void:
	_takeover_candidates.clear()
	_takeover_choices.clear()
	human_takeover_choice = ""
	var count: int = players.size()
	for step in range(1, count):
		var idx: int = (old_dealer + step) % count
		if not players[idx].eliminated and not players[idx].folded:
			_takeover_candidates.append(idx)
	if _takeover_candidates.is_empty():
		var kept_name: String = players[dealer_index].name
		_set_no_winner_result(
			"no_winner",
			"No one is left to take the dealer role. The round ends with no winner; %s keeps the dealer seat for the next round." % kept_name
		)
		return
	phase = PHASE_TAKEOVER
	status_text = _takeover_status()
	state_changed.emit()


func _takeover_status() -> String:
	var old_name: String = players[_old_dealer].name
	if third_person:
		return "%s went Out. Remaining players are choosing whether to take the dealer role or fold." % old_name
	if can_human_takeover():
		return "%s went Out. Remaining players decide together — choose Take Dealer (same cards) or Fold." % old_name
	if human_takeover_choice != "":
		return "Decision locked. Waiting for the remaining players to choose Take Dealer or Fold."
	return "%s went Out. Remaining players are choosing whether to take the dealer role or fold." % old_name


func can_seat_takeover(index: int) -> bool:
	return (
		phase == PHASE_TAKEOVER
		and _takeover_candidates.has(index)
		and not _takeover_choices.has(index)
	)


func can_human_takeover() -> bool:
	return can_seat_takeover(HUMAN_INDEX)


func human_take_dealer() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("take_dealer", 0))
	return seat_take_dealer(HUMAN_INDEX)


func human_decline_takeover() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("decline_takeover", 0))
	return seat_decline_takeover(HUMAN_INDEX)


func seat_take_dealer(index: int) -> bool:
	if not can_seat_takeover(index):
		return false
	_commit_takeover(index, "take")
	return true


func seat_decline_takeover(index: int) -> bool:
	if not can_seat_takeover(index):
		return false
	_commit_takeover(index, "fold")
	return true


func takeover_choice_for(index: int) -> String:
	return str(_takeover_choices.get(index, ""))


func _commit_takeover(index: int, choice: String) -> void:
	_takeover_choices[index] = choice
	if _is_you(index):
		human_takeover_choice = choice
	if _takeover_choices.size() >= _takeover_candidates.size():
		_resolve_takeover()
		return
	status_text = _takeover_status()
	state_changed.emit()


func _resolve_takeover() -> void:
	var new_dealer: int = -1
	for idx in _takeover_candidates:
		if str(_takeover_choices.get(idx, "fold")) == "take":
			new_dealer = idx
			break
	var folded_names: Array[String] = []
	for idx in _takeover_candidates:
		if str(_takeover_choices.get(idx, "fold")) == "fold":
			players[idx].folded = true
			folded_names.append(players[idx].name)
	_takeover_choices.clear()
	_takeover_candidates.clear()
	human_takeover_choice = ""
	if new_dealer < 0:
		_log("Everyone passed on the dealer role.")
		_set_no_winner_result(
			"no_winner",
			"Everyone passed on the dealer role. The round ends with no winner; %s keeps the dealer seat for the next round." % players[dealer_index].name
		)
		return
	var old_dealer: int = _old_dealer if _old_dealer >= 0 else dealer_index
	dealer_index = new_dealer
	sfx_requested.emit("dealer")
	if not folded_names.is_empty():
		_log("%s fold%s." % [", ".join(folded_names), "s" if folded_names.size() == 1 else ""])
	_log("%s takes the dealer role with the same cards." % players[new_dealer].name)
	dealer_changed.emit(old_dealer, new_dealer)
	phase = PHASE_DEALER_CHOICE
	_set_dealer_choice_status()
	state_changed.emit()


# ---------------------------------------------------------------------------
# Offers phase
# ---------------------------------------------------------------------------

func _begin_offers() -> void:
	_offer_queue.clear()
	current_offerer = -1
	pending_offer = {}
	var count: int = players.size()
	for step in range(1, count):
		var idx: int = (dealer_index + step) % count
		if idx == dealer_index:
			continue
		var seat: Seat = players[idx]
		if not seat.eliminated and not seat.folded:
			_offer_queue.append(idx)
	if _offer_queue.is_empty():
		_resolve_showdown()
		return
	_advance_offerer()


func _advance_offerer() -> void:
	pending_offer = {}
	current_offerer = -1
	while not _offer_queue.is_empty():
		var next_index: int = _offer_queue.pop_front()
		if next_index == dealer_index:
			continue
		var seat: Seat = players[next_index]
		if seat.eliminated or seat.folded:
			continue
		current_offerer = next_index
		phase = PHASE_OFFERS
		if _is_you(next_index):
			status_text = "Your turn. Request a deal from %s, or challenge or fold." % players[dealer_index].name
		else:
			status_text = "%s is deciding whether to ask %s for a deal, challenge, or fold." % [
				seat.name, players[dealer_index].name
			]
		state_changed.emit()
		return
	_resolve_showdown()


## Requests still open this round for a seat (human or bot).
func deal_requests_remaining(index: int) -> int:
	if index < 0 or index >= players.size():
		return 0
	return maxi(0, MAX_DEAL_REQUESTS - players[index].deal_requests)


## True when the human may make a new request, or change a refused one while
## requests remain. After MAX_DEAL_REQUESTS the human must challenge or fold.
func can_seat_offer(index: int) -> bool:
	if players.is_empty() or index < 0 or index >= players.size() or current_offerer != index:
		return false
	if phase == PHASE_OFFERS:
		return true
	if phase == PHASE_CHALLENGE_DECISION:
		return players[index].deal_requests < MAX_DEAL_REQUESTS
	return false


func can_human_offer() -> bool:
	return can_seat_offer(HUMAN_INDEX)


func max_human_offer() -> int:
	if dealer_index < 0 or dealer_index >= players.size():
		return 0
	return maxi(0, players[dealer_index].bankroll)


func human_request_offer(amount: int) -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("request_offer", amount))
	return seat_request_offer(HUMAN_INDEX, amount)


func seat_request_offer(index: int, amount: int) -> bool:
	if not can_seat_offer(index):
		return false
	if dealer_index < 0 or dealer_index >= players.size() or players[dealer_index].bankroll <= 0:
		return false
	_request_offer(index, amount)
	return true


func _request_offer(offerer_index: int, amount: int) -> void:
	var dealer_seat: Seat = players[dealer_index]
	var offerer_seat: Seat = players[offerer_index]
	var safe_amount: int = clampi(amount, 1, maxi(1, dealer_seat.bankroll))
	offerer_seat.deal_requests += 1
	offerer_seat.last_request_amount = safe_amount
	pending_offer = {"offerer": offerer_index, "amount": safe_amount}
	phase = PHASE_OFFER_RESPONSE
	var offerer_name: String = offerer_seat.name
	var request_note: String = "request %d of %d" % [offerer_seat.deal_requests, MAX_DEAL_REQUESTS]
	if _is_you(offerer_index):
		_log("You ask %s for $%s to fold (%s)." % [dealer_seat.name, format_money(safe_amount), request_note])
		status_text = "You ask %s for $%s to fold (%s). They are considering." % [dealer_seat.name, format_money(safe_amount), request_note]
	elif _is_you(dealer_index):
		_log("%s asks you for $%s to fold (%s)." % [offerer_name, format_money(safe_amount), request_note])
		status_text = "%s asks you for $%s to fold (%s). Accept the deal or refuse." % [offerer_name, format_money(safe_amount), request_note]
	else:
		_log("%s asks %s for $%s to fold (%s)." % [offerer_name, dealer_seat.name, format_money(safe_amount), request_note])
		status_text = "%s asks %s for $%s to fold (%s). %s is considering." % [
			offerer_name, dealer_seat.name, format_money(safe_amount), request_note, dealer_seat.name
		]
	sfx_requested.emit("offer")
	state_changed.emit()


func can_seat_respond_offer(index: int) -> bool:
	return phase == PHASE_OFFER_RESPONSE and dealer_index == index and not pending_offer.is_empty()


func can_human_respond_offer() -> bool:
	return can_seat_respond_offer(HUMAN_INDEX)


func human_respond_offer(accept: bool) -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("respond_offer", 1 if accept else 0))
	return seat_respond_offer(HUMAN_INDEX, accept)


func seat_respond_offer(index: int, accept: bool) -> bool:
	if not can_seat_respond_offer(index):
		return false
	_respond_to_offer(accept)
	return true


func _respond_to_offer(accept: bool) -> void:
	if pending_offer.is_empty():
		return
	var offerer: int = int(pending_offer["offerer"])
	var amount: int = int(pending_offer["amount"])
	var dealer_seat: Seat = players[dealer_index]
	var offerer_seat: Seat = players[offerer]
	if accept and GameRules.can_pay_offer(dealer_seat.bankroll, amount):
		var dealer_old: int = dealer_seat.bankroll
		dealer_seat.bankroll -= amount
		bankroll_changed.emit(dealer_index, dealer_old, dealer_seat.bankroll, "offer_paid")
		var offerer_old: int = offerer_seat.bankroll
		offerer_seat.bankroll += amount
		bankroll_changed.emit(offerer, offerer_old, offerer_seat.bankroll, "offer_received")
		offerer_seat.folded = true
		pending_offer = {}
		sfx_requested.emit("accept")
		if _is_you(dealer_index):
			_log("You accept %s's offer: you pay $%s and %s folds." % [offerer_seat.name, format_money(amount), offerer_seat.name])
		else:
			_log("%s accepts %s's offer: $%s changes hands and %s folds." % [dealer_seat.name, offerer_seat.name, format_money(amount), offerer_seat.name])
		if dealer_seat.bankroll <= 0:
			_handle_dealer_bankrupt()
			return
		_advance_offerer()
		return

	# Refused, or the dealer can no longer cover the amount at payment time.
	# The offerer may change the price while requests remain; otherwise it
	# must challenge or fold.
	pending_offer = {}
	phase = PHASE_CHALLENGE_DECISION
	var offerer_remaining: int = deal_requests_remaining(offerer)
	sfx_requested.emit("refuse")
	if accept:
		_log("%s can no longer cover $%s; the offer is off." % [dealer_seat.name, format_money(amount)])
		status_text = "%s can no longer cover $%s, so the offer is off. %s %s." % [
			dealer_seat.name, format_money(amount), offerer_seat.name, _challenge_decision_tail(offerer_remaining)
		]
	elif _is_you(dealer_index):
		_log("You refuse %s's offer." % offerer_seat.name)
		status_text = "You refuse %s's offer. They %s." % [offerer_seat.name, _challenge_decision_tail(offerer_remaining)]
	elif _is_you(offerer):
		_log("%s refuses your $%s offer." % [dealer_seat.name, format_money(amount)])
		status_text = "%s refuses your $%s offer. You %s." % [dealer_seat.name, format_money(amount), _challenge_decision_tail(offerer_remaining)]
	else:
		_log("%s refuses %s's $%s offer." % [dealer_seat.name, offerer_seat.name, format_money(amount)])
		status_text = "%s refuses %s's $%s offer. %s %s." % [
			dealer_seat.name, offerer_seat.name, format_money(amount), offerer_seat.name, _challenge_decision_tail(offerer_remaining)
		]
	state_changed.emit()


func _challenge_decision_tail(offerer_remaining: int) -> String:
	if offerer_remaining > 0:
		return "can change the request (%d left), challenge, or fold" % offerer_remaining
	return "must now challenge or fold"


func _handle_dealer_bankrupt() -> void:
	var old_dealer: int = dealer_index
	var old_seat: Seat = players[old_dealer]
	old_seat.bankroll = 0
	old_seat.eliminated = true
	old_seat.folded = true
	sfx_requested.emit("eliminate")
	_log("%s paid out their last points and is eliminated." % old_seat.name)
	_old_dealer = old_dealer
	_open_takeover(old_dealer)


# ---------------------------------------------------------------------------
# Challenge commitment and folding
# ---------------------------------------------------------------------------

func can_seat_challenge_or_fold(index: int) -> bool:
	if phase == PHASE_OFFERS or phase == PHASE_CHALLENGE_DECISION:
		return current_offerer == index
	return false


func can_human_challenge_or_fold() -> bool:
	return can_seat_challenge_or_fold(HUMAN_INDEX)


func human_challenge() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("challenge", 0))
	return seat_challenge(HUMAN_INDEX)


func human_fold() -> bool:
	if action_hook.is_valid():
		return bool(action_hook.call("fold", 0))
	return seat_fold(HUMAN_INDEX)


func seat_challenge(index: int) -> bool:
	if not can_seat_challenge_or_fold(index):
		return false
	_challenge(index)
	return true


func seat_fold(index: int) -> bool:
	if not can_seat_challenge_or_fold(index):
		return false
	_fold(index)
	return true


func _challenge(index: int) -> void:
	if not challengers.has(index):
		challengers.append(index)
	if _is_you(index):
		_log("You lock in your decision.")
	else:
		_log("%s locks in a decision." % players[index].name)
	_advance_offerer()


func _fold(index: int) -> void:
	var seat: Seat = players[index]
	seat.folded = true
	if _is_you(index):
		_log("You fold.")
	else:
		_log("%s folds." % seat.name)
	sfx_requested.emit("fold")
	_advance_offerer()


# ---------------------------------------------------------------------------
# Showdown and round results
# ---------------------------------------------------------------------------

func _resolve_showdown() -> void:
	var old_dealer: int = dealer_index
	var dealer_seat: Seat = players[old_dealer]
	var dealer_score: Array[int] = GameRules.evaluate_hand(dealer_seat.hand)
	var dealer_old: int = dealer_seat.bankroll
	var entries: Array[Dictionary] = []
	var winners: Array[int] = []
	var losers: Array[int] = []
	var tied_indices: Array[int] = []
	for idx in challengers:
		if idx == old_dealer:
			continue
		var seat: Seat = players[idx]
		if seat.folded or seat.eliminated:
			continue
		var score: Array[int] = GameRules.evaluate_hand(seat.hand)
		var cmp: int = GameRules.compare_scores(score, dealer_score)
		var old_bank: int = seat.bankroll
		var result_code: String = "tie"
		if cmp > 0:
			result_code = "win"
			seat.bankroll = GameRules.double_bankroll(seat.bankroll)
			winners.append(idx)
		elif cmp < 0:
			result_code = "lose"
			seat.bankroll = GameRules.halve_bankroll(seat.bankroll)
			losers.append(idx)
		else:
			tied_indices.append(idx)
		entries.append({
			"player_index": idx,
			"name": seat.name,
			"hand": seat.hand.duplicate(),
			"score": score,
			"result": result_code,
			"old_bankroll": old_bank,
			"new_bankroll": seat.bankroll,
		})

	var outcome_code: String = "dealer_wins"
	var round_winner: int = old_dealer
	var next_dealer: int = old_dealer
	var strongest: int = -1
	if not winners.is_empty():
		outcome_code = "challenger_wins"
		dealer_seat.bankroll = GameRules.halve_bankroll(dealer_seat.bankroll)
		strongest = _strongest_clockwise(winners, old_dealer)
		round_winner = strongest
		next_dealer = strongest
	elif not entries.is_empty() and losers.is_empty():
		outcome_code = "pure_tie"
		round_winner = -1
		next_dealer = old_dealer
	else:
		outcome_code = "dealer_wins"
		round_winner = old_dealer
		next_dealer = old_dealer

	# Broadcast bankroll changes so presentation layers can animate each one.
	for entry in entries:
		var entry_index: int = int(entry["player_index"])
		var before_value: int = int(entry["old_bankroll"])
		var after_value: int = int(entry["new_bankroll"])
		if after_value != before_value:
			var reason: String = "challenge_win" if str(entry["result"]) == "win" else "challenge_loss"
			bankroll_changed.emit(entry_index, before_value, after_value, reason)
	if dealer_seat.bankroll != dealer_old:
		bankroll_changed.emit(old_dealer, dealer_old, dealer_seat.bankroll, "dealer_loss")

	# Eliminate anyone who reached zero points.
	var newly_eliminated: Array[int] = []
	for i in range(players.size()):
		var seat: Seat = players[i]
		if seat.bankroll <= 0:
			seat.bankroll = 0
			if not seat.eliminated:
				seat.eliminated = true
				newly_eliminated.append(i)
			seat.folded = true

	var result: Dictionary = {
		"outcome": outcome_code,
		"dealer_index": old_dealer,
		"dealer_name": dealer_seat.name,
		"dealer_hand": dealer_seat.hand.duplicate(),
		"dealer_score": dealer_score,
		"dealer_doubled": dealer_seat.doubled,
		"dealer_bankroll_before": dealer_old,
		"dealer_bankroll_after": dealer_seat.bankroll,
		"entries": entries,
		"round_winner": round_winner,
		"next_dealer": next_dealer,
		"strongest": strongest,
		"eliminated": newly_eliminated,
		"tied_count": tied_indices.size(),
		"win_count": winners.size(),
		"lose_count": losers.size(),
		"note": "",
	}

	# Public log lines (safe: only cards that were revealed at showdown).
	_log("Showdown! Dealer %s reveals %s." % [dealer_seat.name, _describe_hand(dealer_seat.hand)])
	for entry in entries:
		_log(_entry_log_line(entry, dealer_seat.name, dealer_seat.hand))
	for idx in newly_eliminated:
		_log("%s is eliminated at $0." % players[idx].name)
	_log(_showdown_outcome_line(outcome_code, old_dealer, round_winner, strongest))

	showdown_revealed.emit(result)
	sfx_requested.emit("reveal")
	dealer_index = next_dealer
	if next_dealer != old_dealer:
		dealer_changed.emit(old_dealer, next_dealer)
	_finish_round(round_winner, result)


func _strongest_clockwise(candidates: Array[int], from_index: int) -> int:
	var best_index: int = -1
	var best_score: Array[int] = []
	var best_distance: int = 9999
	var count: int = players.size()
	for idx in candidates:
		var score: Array[int] = GameRules.evaluate_hand(players[idx].hand)
		var cmp: int = 1
		if best_index >= 0:
			cmp = GameRules.compare_scores(score, best_score)
		var distance: int = posmod(idx - from_index, count)
		if cmp > 0 or (cmp == 0 and distance < best_distance):
			best_index = idx
			best_score = score
			best_distance = distance
	return best_index


func _describe_hand(cards: Array) -> String:
	var score: Array[int] = GameRules.evaluate_hand(cards)
	return "%s [%s]" % [GameRules.hand_name(score), hand_text(cards)]


func _entry_log_line(entry: Dictionary, dealer_name: String, dealer_hand: Array) -> String:
	var result_code: String = str(entry["result"])
	var verb: String = "ties"
	if result_code == "win":
		verb = "beats"
	elif result_code == "lose":
		verb = "loses to"
	return "%s's %s %s %s's %s: $%s -> $%s." % [
		str(entry["name"]),
		_describe_hand(entry["hand"]),
		verb,
		dealer_name,
		_describe_hand(dealer_hand),
		format_money(int(entry["old_bankroll"])),
		format_money(int(entry["new_bankroll"])),
	]


func _showdown_outcome_line(outcome_code: String, old_dealer: int, round_winner: int, strongest: int) -> String:
	if outcome_code == "pure_tie":
		return "Pure tie: no bankroll changes and %s stays dealer." % players[old_dealer].name
	if outcome_code == "challenger_wins":
		return "%s wins the round and becomes the next dealer." % players[round_winner].name
	if strongest >= 0:
		return "%s wins the round and stays dealer." % players[round_winner].name
	return "%s wins the round and stays dealer." % players[old_dealer].name


func _set_no_winner_result(outcome_code: String, note: String) -> void:
	var current_dealer: int = clampi(dealer_index, 0, players.size() - 1)
	var dealer_seat: Seat = players[current_dealer]
	var future_dealer: int = current_dealer
	if dealer_seat.eliminated:
		var candidate_dealer: int = _next_active_clockwise(current_dealer)
		if candidate_dealer >= 0:
			future_dealer = candidate_dealer
	# No showdown happened, so the dealer's cards are never exposed here.
	var result: Dictionary = {
		"outcome": outcome_code,
		"dealer_index": current_dealer,
		"dealer_name": dealer_seat.name,
		"dealer_hand": [],
		"dealer_score": [],
		"dealer_doubled": dealer_seat.doubled,
		"dealer_bankroll_before": dealer_seat.bankroll,
		"dealer_bankroll_after": dealer_seat.bankroll,
		"entries": [],
		"round_winner": -1,
		"next_dealer": future_dealer,
		"strongest": -1,
		"eliminated": [],
		"tied_count": 0,
		"win_count": 0,
		"lose_count": 0,
		"note": note,
	}
	_log(note)
	if future_dealer != dealer_index:
		var previous_dealer: int = dealer_index
		dealer_index = future_dealer
		dealer_changed.emit(previous_dealer, future_dealer)
	_finish_round(-1, result)


func _finish_round(round_winner: int, result: Dictionary) -> void:
	last_round_winner = round_winner
	result["round_winner"] = round_winner
	last_showdown = result
	var is_match_win: bool = round_winner >= 0 and players[round_winner].bankroll >= win_target
	if is_match_win:
		match_winner = round_winner
		phase = PHASE_GAME_OVER
		status_text = "%s wins the round with $%s and takes the match!" % [
			players[round_winner].name, format_money(players[round_winner].bankroll)
		]
		_log(status_text)
	else:
		phase = PHASE_ROUND_END
		status_text = _round_end_status(result)
	# Phase and status are final before listeners run, so round_ended handlers
	# already observe round_end (or game_over) and a fully populated last_showdown.
	round_ended.emit(result)
	if is_match_win:
		sfx_requested.emit("game_win")
		game_ended.emit(round_winner)
	state_changed.emit()


func _round_end_status(result: Dictionary) -> String:
	var outcome_code: String = str(result.get("outcome", "no_winner"))
	var winner: int = int(result.get("round_winner", -1))
	if outcome_code == "pure_tie":
		return "Pure tie — no round winner, no bankroll changes, and %s stays dealer. Start the next round when ready." % players[dealer_index].name
	if outcome_code == "no_winner":
		return "%s Start the next round when ready." % str(result.get("note", "The round ended with no winner."))
	if winner >= 0 and outcome_code == "challenger_wins":
		return "%s beats the dealer, wins the round, and takes over as dealer. Start the next round when ready." % players[winner].name
	if winner >= 0:
		return "%s wins the round and stays dealer. Start the next round when ready." % players[winner].name
	return "The round is over. Start the next round when ready."


# ---------------------------------------------------------------------------
# Bot pacing
# ---------------------------------------------------------------------------

func pending_bot_index() -> int:
	if not simulate_bots:
		return -1
	match phase:
		PHASE_DEALER_CHOICE:
			if dealer_index >= 0 and dealer_index < players.size() and not players[dealer_index].human and not players[dealer_index].eliminated:
				return dealer_index
		PHASE_TAKEOVER:
			for idx in _takeover_candidates:
				if idx >= 0 and idx < players.size() and not players[idx].human and not _takeover_choices.has(idx):
					return idx
		PHASE_OFFERS, PHASE_CHALLENGE_DECISION:
			if current_offerer >= 0 and current_offerer < players.size() and not players[current_offerer].human:
				return current_offerer
		PHASE_OFFER_RESPONSE:
			if dealer_index >= 0 and dealer_index < players.size() and not players[dealer_index].human and not pending_offer.is_empty():
				return dealer_index
	return -1


func has_pending_bot_action() -> bool:
	return pending_bot_index() != -1


func advance_bot_action() -> bool:
	var idx: int = pending_bot_index()
	if idx < 0:
		return false
	var seat: Seat = players[idx]
	match phase:
		PHASE_DEALER_CHOICE:
			var choice: String = BotBrain.decide_dealer_choice(seat.hand, seat.bankroll, seat.profile, rng)
			if choice == "double" and not seat.doubled:
				_apply_double(idx)
				_log("%s doubles to $%s." % [seat.name, format_money(seat.bankroll)])
				_begin_offers()
			else:
				_dealer_go_out()
			return true
		PHASE_TAKEOVER:
			var take: bool = BotBrain.decide_takeover(seat.hand, seat.bankroll, seat.profile, rng)
			_commit_takeover(idx, "take" if take else "fold")
			return true
		PHASE_OFFERS:
			var decision: Dictionary = BotBrain.decide_offer(
				seat.hand, seat.bankroll, players[dealer_index].bankroll, seat.profile, rng
			)
			var wants_offer: bool = bool(decision.get("request", false))
			var offer_amount: int = int(decision.get("amount", 0))
			if wants_offer and offer_amount >= 1 and players[dealer_index].bankroll > 0:
				_request_offer(idx, offer_amount)
			elif bool(decision.get("challenge_if_skipped", false)):
				_challenge(idx)
			else:
				_fold(idx)
			return true
		PHASE_OFFER_RESPONSE:
			var dealer_seat: Seat = players[dealer_index]
			var amount: int = int(pending_offer.get("amount", 0))
			var accept: bool = BotBrain.decide_offer_response(
				dealer_seat.hand, dealer_seat.bankroll, amount, dealer_seat.profile, rng
			)
			_respond_to_offer(accept)
			return true
		PHASE_CHALLENGE_DECISION:
			var dealer_seat: Seat = players[dealer_index]
			var decision: Dictionary = BotBrain.decide_reoffer(
				seat.hand, dealer_seat.bankroll, seat.last_request_amount, seat.profile, rng, deal_requests_remaining(idx)
			)
			if bool(decision.get("request", false)):
				_request_offer(idx, int(decision.get("amount", 0)))
			elif bool(decision.get("challenge", false)):
				_challenge(idx)
			else:
				_fold(idx)
			return true
	return false


# ---------------------------------------------------------------------------
# Online seats: host applies remote human actions, clients apply snapshots
# ---------------------------------------------------------------------------

## True only for the local single-player human, where text says "You".
func _is_you(index: int) -> bool:
	return (not third_person) and index == HUMAN_INDEX


## Empties the table (used when entering an online room from the main menu).
func clear_state() -> void:
	players.clear()
	seat_count = 0
	dealer_index = -1
	round_number = 0
	phase = ""
	current_offerer = -1
	pending_offer = {}
	challengers.clear()
	last_showdown = {}
	last_round_winner = -1
	match_winner = -1
	status_text = ""
	event_log.clear()
	_takeover_candidates.clear()
	_takeover_choices.clear()
	_offer_queue.clear()
	human_takeover_choice = ""
	_snap_show_key = ""


## Host side: applies one action for any human seat (local or remote).
func apply_seat_action(index: int, action: String, arg: int = 0) -> bool:
	if index < 0 or index >= players.size():
		return false
	match action:
		"double":
			return seat_double(index)
		"go_out":
			return seat_go_out(index)
		"take_dealer":
			return seat_take_dealer(index)
		"decline_takeover":
			return seat_decline_takeover(index)
		"request_offer":
			return seat_request_offer(index, arg)
		"respond_offer":
			return seat_respond_offer(index, arg != 0)
		"challenge":
			return seat_challenge(index)
		"fold":
			return seat_fold(index)
	return false


## Host side: lets a seat switch between human control and bot control when a
## player leaves or comes back.
func set_seat_human(index: int, value: bool) -> void:
	if index <= HUMAN_INDEX or index >= players.size():
		return
	var was_human: bool = players[index].human
	players[index].human = value
	if was_human == value:
		return
	if value:
		_log("%s is back at the table." % players[index].name)
	else:
		_log("%s left the table; a bot takes the seat." % players[index].name)


## True when a human dealer owes an answer: the dealer choice (double or go
## out) or the reply to a deal request. The main scene uses this for the idle
## timer that ends a stuck dealer turn.
func human_dealer_pending() -> bool:
	if players.is_empty() or dealer_index < 0 or dealer_index >= players.size():
		return false
	if phase == PHASE_DEALER_CHOICE:
		var dealer: Seat = players[dealer_index]
		return dealer.human and not dealer.eliminated and not dealer.folded
	if phase == PHASE_OFFER_RESPONSE:
		return players[dealer_index].human and not pending_offer.is_empty()
	return false


## Idle fallback when the dealer does not answer: the dealer goes out (dealer
## choice) or refuses the request (offer reply), so the round can move on.
## Returns true when an action was applied.
func auto_resolve_idle_dealer() -> bool:
	if not human_dealer_pending():
		return false
	if phase == PHASE_DEALER_CHOICE:
		if seat_go_out(dealer_index):
			_log("%s did not answer in time and goes out." % players[dealer_index].name)
			return true
		return false
	if phase == PHASE_OFFER_RESPONSE:
		if seat_respond_offer(dealer_index, false):
			_log("%s did not answer in time; the request is refused." % players[dealer_index].name)
			return true
		return false
	return false


## Host side: builds what one seat may see. Other hands are sent as zeroes
## (face-down placeholders) until they are revealed at showdown.
func get_snapshot(view_seat: int) -> Dictionary:
	var n: int = players.size()
	var seats: Array = []
	for i in range(n):
		var s: Seat = players[i]
		var hand: Array = []
		var open: bool = i == view_seat or is_player_revealed(i)
		for card in s.hand:
			hand.append(int(card) if open else 0)
		seats.append({
			"name": s.name,
			"character_id": s.character_id,
			"bankroll": s.bankroll,
			"hand": hand,
			"folded": s.folded,
			"doubled": s.doubled,
			"deal_requests": s.deal_requests,
			"last_request_amount": s.last_request_amount,
			"eliminated": s.eliminated,
			"human": s.human,
			"profile": s.profile,
			"accent": s.accent.to_html(false),
		})
	var safe_view: int = clampi(view_seat, 0, maxi(0, n - 1))
	return {
		"v": 1,
		"seat_count": seat_count,
		"view_seat": view_seat,
		"players": seats,
		"dealer_index": dealer_index,
		"round_number": round_number,
		"phase": phase,
		"current_offerer": current_offerer,
		"pending_offer": pending_offer.duplicate(),
		"challengers": challengers.duplicate(),
		"last_showdown": last_showdown.duplicate(true),
		"last_round_winner": last_round_winner,
		"match_winner": match_winner,
		"win_target": win_target,
		"status_text": status_text,
		"event_log": event_log.duplicate(),
		"takeover_candidates": _takeover_candidates.duplicate(),
		"takeover_choice": str(_takeover_choices.get(view_seat, "")),
		"human_name": players[safe_view].name if n > 0 else "Player",
		"human_character_id": players[safe_view].character_id if n > 0 else "",
	}


func _unrotate(index: int, n: int, r: int) -> int:
	if index < 0 or n <= 0:
		return -1
	return posmod(index - r, n)


func _int_array(values: Variant) -> Array:
	var out: Array = []
	if values is Array:
		for v in values:
			out.append(int(v))
	return out


func _unrotate_showdown(raw: Dictionary, n: int, r: int) -> Dictionary:
	if raw.is_empty():
		return {}
	var out: Dictionary = raw.duplicate(true)
	out["dealer_index"] = _unrotate(int(out.get("dealer_index", -1)), n, r)
	out["round_winner"] = _unrotate(int(out.get("round_winner", -1)), n, r)
	out["next_dealer"] = _unrotate(int(out.get("next_dealer", -1)), n, r)
	out["strongest"] = _unrotate(int(out.get("strongest", -1)), n, r)
	var eliminated: Array = []
	for e in out.get("eliminated", []):
		eliminated.append(_unrotate(int(e), n, r))
	out["eliminated"] = eliminated
	var entries_out: Array = []
	for entry_variant in out.get("entries", []):
		var entry: Dictionary = entry_variant
		entry["player_index"] = _unrotate(int(entry.get("player_index", -1)), n, r)
		entry["score"] = _int_array(entry.get("score", []))
		entry["hand"] = _int_array(entry.get("hand", []))
		entry["old_bankroll"] = int(entry.get("old_bankroll", 0))
		entry["new_bankroll"] = int(entry.get("new_bankroll", 0))
		entries_out.append(entry)
	out["entries"] = entries_out
	out["dealer_hand"] = _int_array(out.get("dealer_hand", []))
	out["dealer_score"] = _int_array(out.get("dealer_score", []))
	out["dealer_bankroll_before"] = int(out.get("dealer_bankroll_before", 0))
	out["dealer_bankroll_after"] = int(out.get("dealer_bankroll_after", 0))
	out["tied_count"] = int(out.get("tied_count", 0))
	out["win_count"] = int(out.get("win_count", 0))
	out["lose_count"] = int(out.get("lose_count", 0))
	return out


## Client side: replaces the local state with a snapshot from the host, rotated
## so the viewer's own seat is index 0 (the presentation always draws the local
## player at seat 0). Emits the same signals the local engine emits.
func apply_snapshot(snap: Dictionary) -> void:
	var raw_players: Array = snap.get("players", [])
	var n: int = raw_players.size()
	if n == 0:
		return
	var r: int = clampi(int(snap.get("view_seat", 0)), 0, n - 1)
	var old_bankrolls: Array[int] = []
	for old_seat in players:
		old_bankrolls.append(old_seat.bankroll)
	var had_players: bool = players.size() == n
	var prev_round: int = round_number
	var prev_phase: String = phase
	var prev_show_key: String = _snap_show_key
	var prev_winner: int = match_winner
	var prev_dealer: int = dealer_index

	var new_players: Array[Seat] = []
	for i in range(n):
		var src: Dictionary = raw_players[(r + i) % n]
		var seat := Seat.new()
		seat.name = str(src.get("name", "Player"))
		seat.character_id = str(src.get("character_id", ""))
		seat.bankroll = int(src.get("bankroll", 0))
		seat.hand.clear()
		for card in src.get("hand", []):
			seat.hand.append(int(card))
		seat.folded = bool(src.get("folded", false))
		seat.doubled = bool(src.get("doubled", false))
		seat.deal_requests = int(src.get("deal_requests", 0))
		seat.last_request_amount = int(src.get("last_request_amount", 0))
		seat.eliminated = bool(src.get("eliminated", false))
		seat.human = bool(src.get("human", false))
		seat.profile = str(src.get("profile", "bold"))
		seat.accent = Color(str(src.get("accent", "4f9fe0")))
		new_players.append(seat)
	new_players[0].human = true

	players = new_players
	seat_count = int(snap.get("seat_count", n))
	dealer_index = _unrotate(int(snap.get("dealer_index", -1)), n, r)
	round_number = int(snap.get("round_number", round_number))
	phase = str(snap.get("phase", ""))
	current_offerer = _unrotate(int(snap.get("current_offerer", -1)), n, r)
	pending_offer = {}
	var raw_offer: Dictionary = snap.get("pending_offer", {})
	if not raw_offer.is_empty():
		pending_offer = {
			"offerer": _unrotate(int(raw_offer.get("offerer", -1)), n, r),
			"amount": int(raw_offer.get("amount", 0)),
		}
	challengers.clear()
	for c in snap.get("challengers", []):
		challengers.append(_unrotate(int(c), n, r))
	last_showdown = _unrotate_showdown(snap.get("last_showdown", {}), n, r)
	last_round_winner = _unrotate(int(snap.get("last_round_winner", -1)), n, r)
	match_winner = _unrotate(int(snap.get("match_winner", -1)), n, r)
	win_target = int(snap.get("win_target", win_target))
	status_text = str(snap.get("status_text", ""))
	event_log.clear()
	for line in snap.get("event_log", []):
		event_log.append(str(line))
	_takeover_candidates.clear()
	for c in snap.get("takeover_candidates", []):
		_takeover_candidates.append(_unrotate(int(c), n, r))
	_takeover_choices.clear()
	human_takeover_choice = str(snap.get("takeover_choice", ""))
	human_name = str(snap.get("human_name", players[0].name))
	human_character_id = str(snap.get("human_character_id", ""))
	third_person = true
	simulate_bots = false

	# Showdown hands become public once revealed.
	if not last_showdown.is_empty():
		var d_idx: int = int(last_showdown.get("dealer_index", -1))
		if d_idx >= 0 and d_idx < n:
			var d_hand: Array = last_showdown.get("dealer_hand", [])
			if not d_hand.is_empty():
				players[d_idx].hand.clear()
				for card in d_hand:
					players[d_idx].hand.append(int(card))
		for entry_variant in last_showdown.get("entries", []):
			var entry: Dictionary = entry_variant
			var e_idx: int = int(entry.get("player_index", -1))
			if e_idx >= 0 and e_idx < n:
				var e_hand: Array = entry.get("hand", [])
				players[e_idx].hand.clear()
				for card in e_hand:
					players[e_idx].hand.append(int(card))

	if had_players:
		for i in range(mini(old_bankrolls.size(), players.size())):
			if old_bankrolls[i] != players[i].bankroll:
				bankroll_changed.emit(i, old_bankrolls[i], players[i].bankroll, "sync")

	var show_key: String = JSON.stringify(last_showdown)
	_snap_show_key = show_key
	var round_started: bool = round_number != prev_round
	if round_started:
		cards_dealt.emit()
	var new_showdown: bool = not last_showdown.is_empty() and show_key != prev_show_key
	if new_showdown:
		showdown_revealed.emit(last_showdown)
		round_ended.emit(last_showdown)
	elif (phase == PHASE_ROUND_END or phase == PHASE_GAME_OVER) and prev_phase != phase and not last_showdown.is_empty():
		round_ended.emit(last_showdown)
	if match_winner >= 0 and prev_winner < 0:
		game_ended.emit(match_winner)
	if dealer_index != prev_dealer and prev_dealer >= 0 and prev_dealer < n and not round_started:
		dealer_changed.emit(prev_dealer, dealer_index)
	state_changed.emit()


# ---------------------------------------------------------------------------
# Read-only helpers for the HUD / presentation
# ---------------------------------------------------------------------------

func hand_summary(player_index: int) -> String:
	if player_index < 0 or player_index >= players.size():
		return ""
	var hand: Array[int] = players[player_index].hand
	if hand.is_empty():
		return "No cards"
	return "%s — %s" % [hand_text(hand), GameRules.hand_name(GameRules.evaluate_hand(hand))]


func revealed_entries() -> Array[Dictionary]:
	if last_showdown.is_empty():
		return []
	var entries: Array[Dictionary] = []
	for entry_variant in last_showdown.get("entries", []):
		entries.append(entry_variant)
	return entries


func is_player_revealed(player_index: int) -> bool:
	if phase != PHASE_ROUND_END and phase != PHASE_GAME_OVER:
		return false
	if last_showdown.is_empty():
		return false
	if str(last_showdown.get("outcome", "")) == "no_winner":
		return false
	var dealer_hand: Array = last_showdown.get("dealer_hand", [])
	if dealer_hand.is_empty():
		return false
	if int(last_showdown.get("dealer_index", -1)) == player_index:
		return true
	for entry_variant in last_showdown.get("entries", []):
		var entry: Dictionary = entry_variant
		if int(entry.get("player_index", -1)) == player_index:
			return true
	return false


# ---------------------------------------------------------------------------
# Text utilities
# ---------------------------------------------------------------------------

func _log(entry: String) -> void:
	event_log.append(entry)
	while event_log.size() > EVENT_LOG_LIMIT:
		event_log.pop_front()
	log_added.emit(entry)


static func hand_text(hand: Array) -> String:
	var ranks: Array[int] = []
	for rank in hand:
		ranks.append(int(rank))
	ranks.sort()
	ranks.reverse()
	var parts: Array[String] = []
	for rank in ranks:
		parts.append(GameRules.rank_name(rank))
	return ", ".join(parts)


static func format_money(value: int) -> String:
	var negative: bool = value < 0
	var digits: String = str(absi(value))
	var output: String = ""
	while digits.length() > 3:
		output = "," + digits.substr(digits.length() - 3, 3) + output
		digits = digits.substr(0, digits.length() - 3)
	var sign_text: String = "-" if negative else ""
	return sign_text + digits + output
