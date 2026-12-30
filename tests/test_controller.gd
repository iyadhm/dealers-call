extends SceneTree
## Headless regression tests for GameController (rules engine + state machine).
## Run: godot --headless --path <project> --script res://tests/test_controller.gd

const PHASE_DEALER_CHOICE := "dealer_choice"
const PHASE_TAKEOVER := "takeover"
const PHASE_OFFERS := "offers"
const PHASE_OFFER_RESPONSE := "offer_response"
const PHASE_CHALLENGE_DECISION := "challenge_decision"
const PHASE_ROUND_END := "round_end"
const PHASE_GAME_OVER := "game_over"


class Probe extends RefCounted:
	var showdowns: Array = []
	var rounds: Array = []
	var bankroll_changes: Array = []
	var dealer_changes: Array = []
	var sfx: Array = []
	var game_winners: Array = []
	var states: int = 0
	var deals: int = 0
	var logs: Array = []

	func attach(c: GameController) -> void:
		c.showdown_revealed.connect(func(result: Dictionary) -> void: showdowns.append(result))
		c.round_ended.connect(func(result: Dictionary) -> void: rounds.append(result))
		c.bankroll_changed.connect(
			func(player_index: int, old_value: int, new_value: int, reason: String) -> void:
				bankroll_changes.append({
					"player": player_index, "old": old_value, "new": new_value, "reason": reason
				})
		)
		c.dealer_changed.connect(
			func(old_index: int, new_index: int) -> void:
				dealer_changes.append({"old": old_index, "new": new_index})
		)
		c.sfx_requested.connect(func(cue: String) -> void: sfx.append(cue))
		c.game_ended.connect(func(winner: int) -> void: game_winners.append(winner))
		c.state_changed.connect(func() -> void: states += 1)
		c.cards_dealt.connect(func() -> void: deals += 1)
		c.log_added.connect(func(entry: String) -> void: logs.append(entry))


var _failures: int = 0
var _checks: int = 0
var _current: String = ""


func _initialize() -> void:
	var tests: Array = [
		["start_match_basics", _test_start_match_basics],
		["dealer_double_and_human_offers", _test_dealer_double_and_human_offers],
		["takeover_priority_and_second_dealer", _test_takeover_priority_and_second_dealer],
		["takeover_all_pass_no_winner", _test_takeover_all_pass_no_winner],
		["human_dealer_offer_accept_refuse_and_multi_winners", _test_human_dealer_offer_accept_refuse_and_multi_winners],
		["three_deal_requests_then_challenge_or_fold", _test_three_deal_requests_then_challenge_or_fold],
		["dealer_pays_offer_to_zero_eliminated_takeover", _test_dealer_pays_offer_to_zero_eliminated_takeover],
		["dealer_pays_offer_to_zero_nobody_takes", _test_dealer_pays_offer_to_zero_nobody_takes],
		["pure_tie_no_winner_no_bankroll_change", _test_pure_tie_no_winner_no_bankroll_change],
		["mixed_challengers_dealer_halved_once", _test_mixed_challengers_dealer_halved_once],
		["win_needs_ten_million_and_round_win", _test_win_needs_ten_million_and_round_win],
		["custom_win_target_prize", _test_custom_win_target_prize],
		["high_bankroll_without_round_win_no_victory", _test_high_bankroll_without_round_win_no_victory],
		["pure_tie_at_high_bankroll_not_a_win", _test_pure_tie_at_high_bankroll_not_a_win],
		["sole_survivor_and_eliminated_dealer_rotation", _test_sole_survivor_and_eliminated_dealer_rotation],
		["gating_and_clamping", _test_gating_and_clamping],
	]
	for entry in tests:
		_current = str(entry[0])
		var before_failures: int = _failures
		var callable: Callable = entry[1]
		callable.call()
		var status: String = "PASS" if _failures == before_failures else "FAIL"
		print("[%s] %s" % [status, _current])

	_current = "random_full_match_simulations"
	var sim_before: int = _failures
	_test_random_full_match_simulations()
	print("[%s] %s" % ["PASS" if _failures == sim_before else "FAIL", _current])

	print("")
	print("Controller tests: %d checks, %d failure(s)" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("  FAIL [%s]: %s" % [_current, message])


func expect_eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		print("  FAIL [%s]: %s (expected %s, got %s)" % [_current, message, str(expected), str(actual)])


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _set_hand(c: GameController, index: int, cards: Array) -> void:
	c.players[index].hand.clear()
	for card in cards:
		c.players[index].hand.append(int(card))


func _find_seed(seats: int, wanted_dealer: int, start_seed: int = 1) -> int:
	for s in range(start_seed, start_seed + 3000):
		var c := GameController.new()
		c.start_match(seats, s)
		if c.dealer_index == wanted_dealer:
			return s
	return -1


func _new_match(seats: int, wanted_dealer: int) -> GameController:
	var c := GameController.new()
	var s: int = _find_seed(seats, wanted_dealer)
	assert(s >= 0)
	c.start_match(seats, s)
	return c


## Drives bots while the human is a non-acting dealer (auto-refusing offers).
## Used when the human dealer has already doubled and only bots act.
func _drive_bots_as_dealer(c: GameController, auto_refuse: bool = true, guard: int = 2000) -> int:
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif auto_refuse and c.can_human_respond_offer():
			c.human_respond_offer(false)
		elif c.can_human_takeover():
			c.human_decline_takeover()
		elif c.can_human_challenge_or_fold():
			c.human_challenge()
		else:
			return -1
		steps += 1
		if steps > guard:
			return -2
	return steps


## Drives only bot actions; human actions are left pending.
func _drive_bots_only(c: GameController, guard: int = 500) -> int:
	var steps: int = 0
	while c.has_pending_bot_action():
		c.advance_bot_action()
		steps += 1
		if steps > guard:
			return -1
	return steps


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

func _test_start_match_basics() -> void:
	var expected_profiles: Array[String] = ["cautious", "deal", "bold", "bold"]
	var expected_names: Array[String] = ["Abdeen", "Iyad", "Malek", "Karim"]
	for seats in [3, 4, 5]:
		var c := GameController.new()
		var probe := Probe.new()
		probe.attach(c)
		c.start_match(seats, 4242 + seats)
		expect_eq(c.players.size(), seats, "seat count for %d seats" % seats)
		expect_eq(c.seat_count, seats, "seat_count field")
		expect_eq(c.phase, PHASE_DEALER_CHOICE, "phase after start")
		expect_eq(c.round_number, 1, "starts at round 1")
		check(c.dealer_index >= 0 and c.dealer_index < seats, "dealer index in range")
		expect_eq(c.match_winner, -1, "no match winner yet")
		check(c.players[0].human and c.players[0].name == "You", "seat 0 is the human")
		for i in range(1, seats):
			expect_eq(c.players[i].name, expected_names[i - 1], "bot name seat %d" % i)
			expect_eq(c.players[i].profile, expected_profiles[i - 1], "bot profile seat %d" % i)
			check(not c.players[i].human, "bot is not human")
		var rank_counts: Array[int] = [0, 0, 0, 0, 0]
		for i in range(seats):
			expect_eq(c.players[i].bankroll, GameController.STARTING_BANKROLL, "starting bankroll")
			expect_eq(c.players[i].hand.size(), 4, "4 cards dealt")
			expect_eq(c.players[i].folded, false, "nobody folded at deal")
			expect_eq(c.players[i].eliminated, false, "nobody eliminated at deal")
			for card in c.players[i].hand:
				check(card >= 0 and card <= 4, "card rank valid")
				rank_counts[int(card)] += 1
		var dealt_total: int = 0
		for count in rank_counts:
			check(count <= 4, "each rank appears at most 4 times in dealt hands (got %d)" % count)
			dealt_total += count
		expect_eq(dealt_total, seats * 4, "total cards dealt equals 4 per seat from the 20-card deck")
		expect_eq(probe.deals, 1, "cards_dealt emitted once")
		check(probe.states >= 1, "state_changed emitted")
		# Only the dealer can act first; if it is a bot, it is the pending bot.
		if c.dealer_index == GameController.HUMAN_INDEX:
			check(c.can_human_double() and c.can_human_go_out(), "human dealer can double or go out")
			expect_eq(c.pending_bot_index(), -1, "no pending bot when human is dealer")
		else:
			check(not c.can_human_double() and not c.can_human_go_out(), "human cannot act as bot dealer")
			expect_eq(c.pending_bot_index(), c.dealer_index, "bot dealer is pending")
			check(c.status_text.contains(c.players[c.dealer_index].name), "status names the bot dealer")
		# No shared pot field exists; money lives only in seats.
		check(c.get("pot") == null, "controller does not use a shared pot")

	# Seed determinism.
	var a := GameController.new()
	var b := GameController.new()
	a.start_match(4, 777)
	b.start_match(4, 777)
	expect_eq(a.dealer_index, b.dealer_index, "same seed => same dealer")
	for i in range(4):
		expect_eq(a.players[i].hand, b.players[i].hand, "same seed => same hand for seat %d" % i)


func _test_dealer_double_and_human_offers() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	check(c.can_human_double() and c.can_human_go_out(), "human dealer can double/go out")
	check(c.human_double(), "human_double succeeds")
	expect_eq(c.players[0].bankroll, 200000, "bankroll doubled")
	expect_eq(c.players[0].doubled, true, "doubled flag set")
	expect_eq(c.phase, PHASE_OFFERS, "offers phase begins after double")
	expect_eq(c.current_offerer, 1, "first offerer is clockwise from dealer")
	check(not c.can_human_double(), "cannot double twice")
	check(not c.human_double(), "second human_double rejected")
	check(not c.human_go_out(), "cannot go out after doubling")
	expect_eq(probe.bankroll_changes.size(), 1, "one bankroll change from double")
	if probe.bankroll_changes.size() == 1:
		var change: Dictionary = probe.bankroll_changes[0]
		expect_eq(int(change["player"]), 0, "double change player")
		expect_eq(int(change["old"]), 100000, "double old value")
		expect_eq(int(change["new"]), 200000, "double new value")
		expect_eq(str(change["reason"]), "double", "double reason")
	expect_eq(c.pending_bot_index(), 1, "bot 1 is next to act")

	# Human dealer cannot respond before an offer is on the table.
	check(not c.can_human_respond_offer(), "no offer yet")
	check(not c.human_respond_offer(true), "respond rejected with no pending offer")

	# Test DECLINING takeover when out is not allowed while offers run.
	check(not c.can_human_takeover(), "cannot take over while offers run")
	check(not c.human_challenge(), "human is not the offerer")
	check(not c.human_fold(), "human is not the offerer")
	check(not c.human_request_offer(1000), "human dealer cannot request an offer from itself")


func _test_takeover_priority_and_second_dealer() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human goes out as dealer. Seat 1 passes, seats 2 and 3 both want to take.
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [4, 4, 4, 4])
	_set_hand(c, 3, [3, 3, 3, 3])
	check(c.human_go_out(), "human_go_out succeeds")
	expect_eq(c.phase, PHASE_TAKEOVER, "takeover phase begins")
	expect_eq(c.players[0].folded, true, "going out folds the old dealer")
	expect_eq(c.players[0].bankroll, 100000, "going out costs no bankroll")
	check(not c.can_human_go_out(), "dealer choice is over")
	check(not c.can_human_takeover(), "old dealer cannot take over")
	check(not c.can_human_offer(), "human cannot offer during takeover")
	expect_eq(c.pending_bot_index(), 1, "first takeover bot pending")
	check(c.status_text.contains("went Out"), "status explains the Out")
	check(not c.status_text.contains("Take Dealer"), "old dealer is not offered the takeover choice")

	# Seat 1 passes (weak hand) but status must not expose the hidden choice.
	var before_states: int = probe.states
	check(c.advance_bot_action(), "bot 1 acts")
	check(c.phase == PHASE_TAKEOVER, "still waiting on seats 2 and 3")
	expect_eq(c.pending_bot_index(), 2, "seat 2 pending next")
	check(probe.states > before_states, "state_changed after hidden choice")
	check(not c.status_text.contains("Abdeen"), "status does not reveal seat 1's hidden choice")
	check(not c.status_text.contains("pass"), "status does not reveal pass")
	# Seat 2 takes (four aces) — still waiting on seat 3.
	check(c.advance_bot_action(), "bot 2 acts")
	check(c.phase == PHASE_TAKEOVER, "waiting on final candidate")
	check(not c.status_text.contains("Iyad"), "status does not reveal seat 2's hidden choice")
	# Seat 3 takes as well — seat 2 wins priority (closest clockwise).
	check(c.advance_bot_action(), "bot 3 acts")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "takeover resolves into new dealer choice")
	expect_eq(c.dealer_index, 2, "nearest clockwise taker becomes dealer")
	expect_eq(c.players[0].folded, true, "old dealer stays folded")
	expect_eq(c.players[2].folded, false, "new dealer not folded")
	expect_eq(c.players[3].folded, false, "losing taker stays active")
	expect_eq(c.players[1].folded, true, "passing candidate folds")
	expect_eq(probe.dealer_changes.size(), 1, "dealer_changed emitted once")
	if probe.dealer_changes.size() == 1:
		expect_eq(int(probe.dealer_changes[0]["old"]), 0, "dealer change old")
		expect_eq(int(probe.dealer_changes[0]["new"]), 2, "dealer change new")
	expect_eq(c.pending_bot_index(), 2, "new dealer bot must choose double/out")

	# New dealer (Juniper, "deal", four aces) doubles; offers go only to active players.
	check(c.advance_bot_action(), "new dealer acts")
	expect_eq(c.phase, PHASE_OFFERS, "new dealer doubled into offers")
	expect_eq(c.players[2].bankroll, 200000, "new dealer doubled bankroll")
	expect_eq(c.players[2].doubled, true, "new dealer doubled flag")
	expect_eq(c.current_offerer, 3, "offers start clockwise after seat 2")
	check(c.players[0].folded and c.players[1].folded, "folded players skipped")

	# Seat 3 (strong hand) challenges; then no one is left -> showdown.
	check(c.advance_bot_action(), "seat 3 acts; strong hand challenges")
	expect_eq(c.challengers, [3] as Array[int], "seat 3 challenged")
	expect_eq(c.phase, PHASE_ROUND_END, "showdown resolved with one challenger")
	# Dealer has four aces [4,4,4,4]; seat 3 has four kings [3,3,3,3] -> dealer wins.
	expect_eq(c.last_round_winner, 2, "dealer seat 2 wins the round")
	expect_eq(c.dealer_index, 2, "winning dealer stays dealer")
	expect_eq(str(c.last_showdown.get("outcome", "")), "dealer_wins", "outcome dealer_wins")
	expect_eq(c.players[2].bankroll, 200000, "dealer bankroll unchanged on win")
	expect_eq(c.players[3].bankroll, 50000, "losing challenger halved")
	expect_eq(c.players[0].bankroll, 100000, "folded human untouched")
	expect_eq(probe.showdowns.size(), 1, "showdown_revealed once")
	expect_eq(probe.rounds.size(), 1, "round_ended once")
	check(c.is_player_revealed(2) and c.is_player_revealed(3), "dealer and challenger revealed")
	check(not c.is_player_revealed(0) and not c.is_player_revealed(1), "folded players not revealed")
	var entries: Array = c.last_showdown.get("entries", [])
	expect_eq(entries.size(), 1, "only the challenger is in entries")
	if entries.size() == 1:
		expect_eq(int(entries[0]["player_index"]), 3, "entry is seat 3")
		expect_eq(str(entries[0]["result"]), "lose", "seat 3 lost")
		expect_eq(int(entries[0]["old_bankroll"]), 100000, "entry old bankroll")
		expect_eq(int(entries[0]["new_bankroll"]), 50000, "entry new bankroll")
		expect_eq(int(c.last_showdown["dealer_index"]), 2, "result dealer_index")
		expect_eq(int(c.last_showdown["next_dealer"]), 2, "result next_dealer")
		expect_eq(int(c.last_showdown["strongest"]), -1, "no winning challenger")

	# Next round: same dealer, fresh cards, flags reset.
	var deals_before: int = probe.deals
	check(c.start_next_round(), "start_next_round works at round_end")
	expect_eq(c.round_number, 2, "round advanced")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "new round starts at dealer choice")
	expect_eq(c.dealer_index, 2, "dealer remains seat 2")
	expect_eq(c.players[2].doubled, false, "doubled reset")
	expect_eq(c.players[2].folded, false, "folded reset for active")
	expect_eq(c.players[0].folded, false, "human active again")
	expect_eq(c.players[3].bankroll, 50000, "bankrolls carry over")
	expect_eq(c.players[2].hand.size(), 4, "dealer got 4 new cards")
	expect_eq(probe.deals, deals_before + 1, "cards_dealt on new round")
	expect_eq(c.last_showdown.size(), 0, "last_showdown cleared for new round")


func _test_takeover_all_pass_no_winner() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	check(c.human_go_out(), "human goes out as dealer")
	expect_eq(c.phase, PHASE_TAKEOVER, "takeover opens for the bots")
	expect_eq(_drive_bots_only(c), 3, "three bots choose")
	expect_eq(c.phase, PHASE_ROUND_END, "round ends when everyone passes")
	expect_eq(c.last_round_winner, -1, "no round winner")
	expect_eq(str(c.last_showdown.get("outcome", "")), "no_winner", "outcome no_winner")
	expect_eq(c.dealer_index, 0, "old dealer keeps the dealer seat")
	expect_eq(int(c.last_showdown.get("next_dealer", -1)), 0, "next_dealer is old dealer")
	expect_eq(c.last_showdown.get("dealer_hand", []), [], "no cards exposed without showdown")
	expect_eq(probe.showdowns.size(), 0, "no showdown_revealed for no_winner")
	expect_eq(probe.rounds.size(), 1, "round_ended emitted")
	for i in range(4):
		expect_eq(c.players[i].bankroll, 100000, "no bankroll changes in no-winner round")
		check(not c.is_player_revealed(i), "no hand is revealed in a no-winner round")
	# Human still folded from going out in round 1, but resets for round 2.
	check(c.start_next_round(), "next round starts")
	expect_eq(c.dealer_index, 0, "human is dealer again in round 2")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "phase resets")
	check(c.can_human_double(), "human can double in round 2")
	expect_eq(c.players[0].folded, false, "folded flag resets")
	expect_eq(c.players[0].hand.size(), 4, "human got cards in round 2")


func _test_human_dealer_offer_accept_refuse_and_multi_winners() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human has four Jacks; seats 2 and 3 both hold four Queens (equal score -> clockwise tiebreak).
	_set_hand(c, 0, [1, 1, 1, 1])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [2, 2, 2, 2])
	_set_hand(c, 3, [2, 2, 2, 2])
	check(c.human_double(), "human doubles")
	expect_eq(c.players[0].bankroll, 200000, "human at 200k")

	# Simulate bot 1 requesting a 50,000 deal.
	c._request_offer(1, 50000)
	expect_eq(c.phase, PHASE_OFFER_RESPONSE, "offer awaiting dealer response")
	check(c.can_human_respond_offer(), "human dealer can respond")
	expect_eq(c.pending_bot_index(), -1, "no bot acts while human decides")
	check(c.human_respond_offer(true), "human accepts first offer")
	expect_eq(c.players[0].bankroll, 150000, "human paid 50k")
	expect_eq(c.players[1].bankroll, 150000, "seat 1 received 50k")
	expect_eq(c.players[1].folded, true, "accepted offerer folds")
	expect_eq(c.phase, PHASE_OFFERS, "moves to next offerer")
	expect_eq(c.current_offerer, 2, "seat 2 next")
	expect_eq(c.pending_offer.size(), 0, "pending offer cleared")

	# Simulate bot 2 requesting 40,000; human refuses.
	c._request_offer(2, 40000)
	check(c.can_human_respond_offer(), "human can respond to second offer")
	check(c.human_respond_offer(false), "human refuses second offer")
	expect_eq(c.phase, PHASE_CHALLENGE_DECISION, "refusal opens challenge decision")
	expect_eq(c.current_offerer, 2, "seat 2 still the offerer")
	expect_eq(c.pending_offer.size(), 0, "pending offer cleared after refusal")
	check(not c.can_human_respond_offer(), "human cannot respond again")
	expect_eq(c.pending_bot_index(), 2, "bot 2 must decide challenge or fold")

	# Seat 2 has four Queens (strong) -> challenges. Seat 3 also challenges.
	check(c.advance_bot_action(), "seat 2 challenges")
	expect_eq(c.challengers, [2] as Array[int], "seat 2 in challengers")
	expect_eq(c.current_offerer, 3, "seat 3 next")
	check(c.advance_bot_action(), "seat 3 challenges")
	expect_eq(c.challengers, [2, 3] as Array[int], "seats 2 and 3 challenged")
	expect_eq(c.phase, PHASE_ROUND_END, "showdown resolved")
	check(int(c.last_showdown.get("tied_count", -1)) == 0, "no ties")
	expect_eq(int(c.last_showdown.get("win_count", -1)), 2, "two winning challengers")
	expect_eq(str(c.last_showdown.get("outcome", "")), "challenger_wins", "outcome challenger_wins")
	expect_eq(c.last_round_winner, 2, "nearest clockwise among equal winners takes the round")
	expect_eq(int(c.last_showdown.get("strongest", -1)), 2, "strongest is seat 2 by clockwise tiebreak")
	expect_eq(c.dealer_index, 2, "strongest winning challenger becomes dealer")
	expect_eq(c.players[0].bankroll, 75000, "losing dealer halved once: 150k -> 75k")
	expect_eq(c.players[2].bankroll, 200000, "seat 2 doubled")
	expect_eq(c.players[3].bankroll, 200000, "seat 3 doubled")
	expect_eq(c.players[1].bankroll, 150000, "folded seat 1 keeps deal money")
	var entries: Array = c.last_showdown.get("entries", [])
	expect_eq(entries.size(), 2, "two entries in showdown result")
	# Signal order: showdown_revealed before round_ended; bankroll updates recorded.
	expect_eq(probe.showdowns.size(), 1, "one showdown signal")
	expect_eq(probe.rounds.size(), 1, "one round_ended signal")
	var dealer_changes: Array = probe.dealer_changes
	expect_eq(dealer_changes.size(), 1, "dealer changed once")
	if dealer_changes.size() == 1:
		expect_eq(int(dealer_changes[0]["old"]), 0, "dealer old index")
		expect_eq(int(dealer_changes[0]["new"]), 2, "dealer new index")
	# Bankroll changes: human double (1) + accept pair (2) + showdown (3) = 6.
	var reasons: Array[String] = []
	for change_variant in probe.bankroll_changes:
		var change: Dictionary = change_variant
		reasons.append(str(change["reason"]))
	expect_eq(reasons.count("double"), 1, "one double change")
	expect_eq(reasons.count("offer_paid"), 1, "one offer payout")
	expect_eq(reasons.count("offer_received"), 1, "one offer receipt")
	expect_eq(reasons.count("challenge_win"), 2, "two challenge wins")
	expect_eq(reasons.count("challenge_loss"), 0, "no losing challenger")
	expect_eq(reasons.count("dealer_loss"), 1, "dealer halved once")
	# Next round dealer is seat 2 (bot), so it is the pending bot.
	check(c.start_next_round(), "next round")
	expect_eq(c.dealer_index, 2, "seat 2 stays dealer after winning as challenger")
	expect_eq(c.pending_bot_index(), 2, "bot dealer acts first in round 2")


func _test_bot_dealer_refuses_human_offer() -> void:
	var c := _new_match(4, 3)
	var probe := Probe.new()
	probe.attach(c)
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	# Bot 3 (Pike, bold) has four aces -> doubles deterministically.
	check(c.has_pending_bot_action(), "dealer bot pending")
	expect_eq(c.advance_bot_action(), true, "dealer bot acts")
	expect_eq(c.phase, PHASE_OFFERS, "offers phase")
	expect_eq(c.current_offerer, 0, "human is first offerer after seat 3")
	check(c.can_human_offer(), "human can offer")
	check(c.can_human_challenge_or_fold(), "human can challenge/fold")
	expect_eq(c.max_human_offer(), 200000, "max offer equals doubled dealer bankroll")

	# Over-large request is clamped to the dealer bankroll.
	check(c.human_request_offer(999999), "human_request_offer works")
	expect_eq(int(c.pending_offer["offerer"]), 0, "offerer is human")
	expect_eq(int(c.pending_offer["amount"]), 200000, "amount clamped to dealer bankroll")
	expect_eq(c.phase, PHASE_OFFER_RESPONSE, "dealer responds")
	expect_eq(c.pending_bot_index(), 3, "bot dealer must answer")
	check(not c.can_human_offer(), "human waits during response")
	# Dealer with the nuts refuses any meaningful payment.
	check(c.advance_bot_action(), "dealer bot responds")
	expect_eq(c.phase, PHASE_CHALLENGE_DECISION, "refusal leads to challenge decision")
	expect_eq(c.current_offerer, 0, "human must now decide")
	expect_eq(c.pending_bot_index(), -1, "human is the actor")
	check(c.can_human_challenge_or_fold(), "human can challenge or fold")
	expect_eq(c.players[3].bankroll, 200000, "dealer paid nothing")
	expect_eq(c.players[0].bankroll, 100000, "human received nothing")

	# Human folds; weak bots will not beat the four-ace dealer.
	check(c.human_fold(), "human folds")
	expect_eq(c.players[0].folded, true, "human folded")
	check(_drive_bots_as_dealer(c, false) >= 2, "two bots act (possibly via offer attempts) and round ends")
	expect_eq(c.phase, PHASE_ROUND_END, "round ended")
	expect_eq(c.last_round_winner, 3, "dealer wins with no challengers")
	expect_eq(str(c.last_showdown.get("outcome", "")), "dealer_wins", "dealer_wins outcome")
	expect_eq(c.last_showdown.get("entries", []).size(), 0, "no challenger entries")
	expect_eq(c.dealer_index, 3, "dealer stays")
	expect_eq(c.players[0].bankroll, 100000, "human bankroll unchanged by folding")
	check(c.status_text.contains("wins the round"), "status explains the dealer win")


func _test_three_deal_requests_then_challenge_or_fold() -> void:
	# Human offerer: 3 requests (first offer + 2 changes), then challenge or fold.
	var c := _new_match(4, 3)
	_set_hand(c, 3, [4, 4, 4, 4])
	_set_hand(c, 1, [0, 1, 2, 3])
	_set_hand(c, 2, [0, 1, 2, 3])
	check(c.advance_bot_action(), "dealer bot doubles")
	expect_eq(c.phase, PHASE_OFFERS, "offers phase")
	expect_eq(c.current_offerer, 0, "human is first offerer")
	expect_eq(c.deal_requests_remaining(0), GameController.MAX_DEAL_REQUESTS, "3 requests open at round start")
	check(c.human_request_offer(60000), "request 1")
	check(c.advance_bot_action(), "dealer refuses request 1")
	expect_eq(c.phase, PHASE_CHALLENGE_DECISION, "challenge decision after refusal 1")
	check(c.can_human_offer(), "human may change the request after refusal 1")
	expect_eq(c.deal_requests_remaining(0), 2, "2 requests left")
	check(c.human_request_offer(40000), "request 2 (changed price)")
	expect_eq(int(c.pending_offer.get("amount", 0)), 40000, "changed price is pending")
	check(c.advance_bot_action(), "dealer refuses request 2")
	check(c.can_human_offer(), "human may change the request after refusal 2")
	expect_eq(c.deal_requests_remaining(0), 1, "1 request left")
	check(c.human_request_offer(20000), "request 3 (changed price)")
	check(c.advance_bot_action(), "dealer refuses request 3")
	expect_eq(c.phase, PHASE_CHALLENGE_DECISION, "challenge decision after refusal 3")
	expect_eq(c.deal_requests_remaining(0), 0, "no requests left")
	check(not c.can_human_offer(), "human cannot request a 4th time")
	check(not c.human_request_offer(10000), "4th request is rejected")
	check(c.can_human_challenge_or_fold(), "human must challenge or fold")
	check(c.status_text.contains("must now challenge or fold"), "status says challenge or fold")
	check(c.human_fold(), "human folds after the last refusal")
	check(_drive_bots_as_dealer(c, false) >= 1, "remaining bots finish the round")
	expect_eq(c.phase, PHASE_ROUND_END, "round ends")

	# Bots obey the same 3-request limit when the human dealer refuses.
	var bot_changes: int = 0
	var bot_forced_decisions: int = 0
	for seats in [3, 4, 5]:
		for seed_value in range(1, 41):
			var m := GameController.new()
			m.start_match(seats, seed_value)
			for _round in range(6):
				var steps: int = 0
				while m.phase != PHASE_ROUND_END and m.phase != PHASE_GAME_OVER and steps < 600:
					steps += 1
					match m.phase:
						PHASE_DEALER_CHOICE:
							if m.dealer_index == GameController.HUMAN_INDEX:
								m.human_double()
							else:
								m.advance_bot_action()
						PHASE_TAKEOVER:
							if m.can_human_takeover():
								m.human_decline_takeover()
							else:
								m.advance_bot_action()
						PHASE_OFFERS:
							if m.current_offerer == GameController.HUMAN_INDEX:
								m.human_challenge()
							else:
								var offerer_idx: int = m.current_offerer
								var before_count: int = m.players[offerer_idx].deal_requests
								m.advance_bot_action()
								if m.phase == PHASE_OFFER_RESPONSE and int(m.pending_offer.get("offerer", -1)) == offerer_idx and m.players[offerer_idx].deal_requests == before_count + 1 and before_count > 0:
									bot_changes += 1
						PHASE_OFFER_RESPONSE:
							if m.dealer_index == GameController.HUMAN_INDEX:
								m.human_respond_offer(false)
							else:
								m.advance_bot_action()
						PHASE_CHALLENGE_DECISION:
							if m.has_pending_bot_action():
								var idx: int = m.current_offerer
								var was_exhausted: bool = m.deal_requests_remaining(idx) == 0
								var before: int = m.players[idx].deal_requests
								m.advance_bot_action()
								if m.phase == PHASE_OFFER_RESPONSE and m.players[idx].deal_requests == before + 1 and before > 0:
									bot_changes += 1
								if was_exhausted:
									bot_forced_decisions += 1
									check(m.phase != PHASE_OFFER_RESPONSE or m.pending_offer.get("offerer", -1) != idx, "bot with 3 requests cannot ask a 4th time")
							else:
								break
					for i in range(m.players.size()):
						check(m.players[i].deal_requests <= GameController.MAX_DEAL_REQUESTS, "seat %d never exceeds 3 requests per round" % i)
				if not m.start_next_round():
					break
				if m.phase == PHASE_GAME_OVER:
					break
	check(bot_changes > 0, "bots changed refused request prices at least once (got %d)" % bot_changes)
	check(bot_forced_decisions > 0, "bots reached 3 refused requests and then challenged or folded (got %d)" % bot_forced_decisions)


func _test_dealer_pays_offer_to_zero_eliminated_takeover() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human doubles to 200k, then accepts a 200k offer -> 0 -> eliminated mid-round.
	check(c.human_double(), "human doubles to 200k")
	c._request_offer(1, 200000)
	check(c.can_human_respond_offer(), "human can accept")
	check(c.human_respond_offer(true), "human accepts the 200k offer")
	expect_eq(c.players[0].bankroll, 0, "human paid everything")
	expect_eq(c.players[0].eliminated, true, "human eliminated at 0")
	expect_eq(c.players[0].folded, true, "eliminated human folded")
	expect_eq(c.players[1].bankroll, 300000, "offerer received 200k")
	expect_eq(c.players[1].folded, true, "offerer folded as part of the deal")
	expect_eq(c.phase, PHASE_TAKEOVER, "eliminated dealer triggers takeover")
	# Takeover candidates: seats 2 and 3 only (seat 1 folded, seat 0 eliminated).
	check(not c.can_human_takeover(), "eliminated human cannot take over")
	expect_eq(c.pending_bot_index(), 2, "seat 2 first takeover candidate")
	# Seat 2 weak -> passes; seat 3 (Pike, bold) with four aces -> takes.
	_set_hand(c, 2, [0, 1, 2, 3])
	_set_hand(c, 3, [4, 4, 4, 4])
	check(c.advance_bot_action(), "seat 2 passes")
	check(c.advance_bot_action(), "seat 3 takes")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "new dealer choice phase")
	expect_eq(c.dealer_index, 3, "seat 3 becomes dealer")
	expect_eq(c.players[2].folded, true, "passing candidate folded")
	# New dealer doubles, then no active non-folded offerers remain -> auto showdown.
	check(c.advance_bot_action(), "seat 3 doubles")
	expect_eq(c.players[3].bankroll, 200000, "seat 3 doubled to 200k")
	expect_eq(c.phase, PHASE_ROUND_END, "no offerers left -> round resolved")
	expect_eq(c.last_round_winner, 3, "dealer wins uncontested")
	expect_eq(str(c.last_showdown.get("outcome", "")), "dealer_wins", "dealer wins outcome")
	expect_eq(c.dealer_index, 3, "seat 3 stays dealer")
	check(c.is_player_revealed(3), "dealer revealed at uncontested showdown")
	check(not c.is_player_revealed(0), "eliminated dealer's hand stays hidden (not part of showdown)")
	# Next round: human stays eliminated, gets no cards, and bots play on.
	check(c.start_next_round(), "next round starts without eliminated human")
	expect_eq(c.round_number, 2, "round advanced")
	expect_eq(c.players[0].eliminated, true, "human still eliminated")
	expect_eq(c.players[0].hand.size(), 0, "eliminated human gets no cards")
	expect_eq(c.players[1].hand.size(), 4, "active seat 1 gets cards")
	expect_eq(c.players[2].hand.size(), 4, "active seat 2 gets cards")
	expect_eq(c.players[3].hand.size(), 4, "active seat 3 gets cards")
	expect_eq(c.dealer_index, 3, "seat 3 remains dealer")
	check(not c.can_human_double() and not c.can_human_go_out(), "eliminated human cannot act")
	check(not c.can_human_offer() and not c.can_human_challenge_or_fold(), "human cannot offer/challenge")
	expect_eq(c.pending_bot_index(), 3, "bot dealer acts")


func _test_dealer_pays_offer_to_zero_nobody_takes() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	check(c.human_double(), "human doubles")
	c._request_offer(1, 200000)
	check(c.human_respond_offer(true), "human accepts and is eliminated")
	expect_eq(c.phase, PHASE_TAKEOVER, "takeover opens among seats 2 and 3")
	_set_hand(c, 2, [0, 1, 2, 3])
	_set_hand(c, 3, [0, 1, 2, 3])
	expect_eq(_drive_bots_only(c), 2, "both candidates pass")
	expect_eq(c.phase, PHASE_ROUND_END, "round ends with no winner")
	expect_eq(c.last_round_winner, -1, "no round winner")
	expect_eq(str(c.last_showdown.get("outcome", "")), "no_winner", "outcome no_winner")
	expect_eq(c.last_showdown.get("dealer_hand", []), [], "no hand revealed in no_winner")
	expect_eq(c.last_showdown.get("entries", []), [], "no entries in no_winner")
	# Eliminated dealer's seat passes clockwise to seat 1 (active, folded this round).
	expect_eq(c.dealer_index, 1, "next active clockwise becomes dealer for next round")
	expect_eq(int(c.last_showdown.get("next_dealer", -1)), 1, "result next_dealer")
	expect_eq(probe.showdowns.size(), 0, "no showdown signal")
	expect_eq(probe.dealer_changes.size(), 1, "dealer changed from eliminated seat 0 to seat 1")
	check(probe.dealer_changes.size() == 1 and int(probe.dealer_changes[0]["new"]) == 1, "dealer change new = 1")
	check(c.is_player_revealed(0) == false and c.is_player_revealed(1) == false, "nothing revealed")
	# Next round deal: seat 1 is dealer, human gets no cards, others play.
	check(c.start_next_round(), "next round starts")
	expect_eq(c.round_number, 2, "round 2")
	expect_eq(c.dealer_index, 1, "seat 1 dealer")
	expect_eq(c.players[1].hand.size(), 4, "seat 1 has cards")
	expect_eq(c.players[0].hand.size(), 0, "eliminated human has no cards")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "round 2 dealer choice")
	expect_eq(c.pending_bot_index(), 1, "bot seat 1 acts first")


func _test_pure_tie_no_winner_no_bankroll_change() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Everyone holds four Kings. Human doubles first; all bots challenge (nuts-like equity).
	for i in range(4):
		_set_hand(c, i, [3, 3, 3, 3])
	check(c.human_double(), "human doubles")
	expect_eq(c.players[0].bankroll, 200000, "human doubled")
	# No offers are made by bots with four Kings: each challenges when its turn arrives.
	# Seats 1, 2, 3 act in order; since human is dealer, no human action is ever needed.
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 50:
		check(c.has_pending_bot_action(), "only bots act during pure-tie offers (phase %s)" % c.phase)
		if not c.has_pending_bot_action():
			break
		c.advance_bot_action()
		steps += 1
	expect_eq(steps, 3, "each of the three bots acts once")
	expect_eq(c.phase, PHASE_ROUND_END, "round ends after all challenge")
	expect_eq(c.challengers, [1, 2, 3] as Array[int], "all three challenged")
	expect_eq(str(c.last_showdown.get("outcome", "")), "pure_tie", "outcome pure_tie")
	expect_eq(c.last_round_winner, -1, "no round winner on pure tie")
	expect_eq(int(c.last_showdown.get("round_winner", 99)), -1, "result round_winner -1")
	expect_eq(c.dealer_index, 0, "dealer stays after pure tie")
	expect_eq(int(c.last_showdown.get("strongest", -1)), -1, "no strongest challenger")
	expect_eq(int(c.last_showdown.get("tied_count", -1)), 3, "three ties")
	expect_eq(int(c.last_showdown.get("win_count", -1)), 0, "no winners")
	expect_eq(int(c.last_showdown.get("lose_count", -1)), 0, "no losers")
	expect_eq(c.players[0].bankroll, 200000, "dealer untouched by pure tie")
	for i in range(1, 4):
		expect_eq(c.players[i].bankroll, 100000, "challenger %d untouched by tie" % i)
	var entries: Array = c.last_showdown.get("entries", [])
	expect_eq(entries.size(), 3, "three tie entries")
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		expect_eq(str(entry["result"]), "tie", "entry marked tie")
		expect_eq(int(entry["old_bankroll"]), int(entry["new_bankroll"]), "tie keeps bankroll")
		check(c.is_player_revealed(int(entry["player_index"])), "tied challenger revealed at showdown")
	# No bankroll_changed from the showdown itself (only the earlier double).
	var showdown_changes: int = 0
	for change_variant in probe.bankroll_changes:
		var change: Dictionary = change_variant
		if str(change["reason"]) != "double":
			showdown_changes += 1
	expect_eq(showdown_changes, 0, "no bankroll changes on pure tie")
	check(c.status_text.contains("Pure tie"), "status explains pure tie")
	# Next round still human's dealer seat.
	check(c.start_next_round(), "next round after pure tie")
	expect_eq(c.dealer_index, 0, "human remains dealer")
	expect_eq(c.round_number, 2, "round 2")
	check(c.can_human_double(), "human can double again in round 2 (once per round resets)")


func _test_mixed_challengers_dealer_halved_once() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human dealer: four Queens. Seat 1: four Aces (beats dealer). Seat 2: low junk (loses if challenged).
	# Seat 3: four Queens (ties dealer).
	_set_hand(c, 0, [2, 2, 2, 2])
	_set_hand(c, 1, [4, 4, 4, 4])
	_set_hand(c, 2, [0, 1, 2, 3])
	_set_hand(c, 3, [2, 2, 2, 2])
	check(c.human_double(), "human doubles to 200k")
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 200:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif c.can_human_respond_offer():
			# Refuse any offer from the weak bot; it will then fold rather than challenge.
			check(c.human_respond_offer(false), "human dealer refuses the weak bot's offer")
		else:
			check(false, "unexpected pending human action in phase %s" % c.phase)
			break
		steps += 1
	expect_eq(c.phase, PHASE_ROUND_END, "round ends")
	expect_eq(c.challengers, [1, 3] as Array[int], "strong seat 1 and tied seat 3 challenged; weak seat 2 folded")
	expect_eq(c.players[2].folded, true, "weak seat 2 folded")
	expect_eq(str(c.last_showdown.get("outcome", "")), "challenger_wins", "challenger wins outcome")
	expect_eq(int(c.last_showdown.get("win_count", -1)), 1, "one winner")
	expect_eq(int(c.last_showdown.get("lose_count", -1)), 0, "no losers (weak bot folded)")
	expect_eq(int(c.last_showdown.get("tied_count", -1)), 1, "one tie")
	expect_eq(c.last_round_winner, 1, "seat 1 wins the round")
	expect_eq(c.dealer_index, 1, "seat 1 becomes dealer")
	expect_eq(c.players[0].bankroll, 100000, "dealer halved exactly once: 200k -> 100k")
	expect_eq(c.players[1].bankroll, 200000, "winner doubled")
	expect_eq(c.players[3].bankroll, 100000, "tied challenger unchanged")
	expect_eq(c.players[2].bankroll, 100000, "folded challenger unchanged")
	var entries: Array = c.last_showdown.get("entries", [])
	expect_eq(entries.size(), 2, "entries only for challengers (seat 2 folded)")
	check(int(c.last_showdown.get("dealer_index", -1)) == 0, "dealer_index in result is old dealer")
	check(int(c.last_showdown.get("next_dealer", -1)) == 1, "next_dealer is winning challenger")
	check(int(c.last_showdown.get("dealer_bankroll_before", 0)) == 200000, "dealer before")
	check(int(c.last_showdown.get("dealer_bankroll_after", 0)) == 100000, "dealer after")
	var dealer_loss_signals: int = 0
	for change_variant in probe.bankroll_changes:
		var change: Dictionary = change_variant
		if str(change["reason"]) == "dealer_loss":
			dealer_loss_signals += 1
	expect_eq(dealer_loss_signals, 1, "dealer_loss emitted once")


func _test_win_needs_ten_million_and_round_win() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human dealer at 5,000,000 doubles to 10,000,000; weak challengers fold -> round win at 10M -> match win.
	c.players[0].bankroll = 5000000
	_set_hand(c, 0, [4, 4, 4, 4])
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	check(c.human_double(), "human doubles 5M -> 10M")
	expect_eq(c.players[0].bankroll, 10000000, "human at exactly 10,000,000")
	expect_eq(c.phase, PHASE_OFFERS, "match continues while offers run")
	expect_eq(c.match_winner, -1, "match not won before winning the round")
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 200:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif c.can_human_respond_offer():
			c.human_respond_offer(false)
		else:
			check(false, "unexpected state in phase %s" % c.phase)
			break
		steps += 1
	expect_eq(c.phase, PHASE_GAME_OVER, "match ends on round win at >= 10M")
	expect_eq(c.match_winner, 0, "human is match winner")
	expect_eq(c.last_round_winner, 0, "human won the round")
	expect_eq(probe.game_winners, [0], "game_ended emitted once with human")
	expect_eq(probe.rounds.size(), 1, "round_ended emitted once")
	check(c.status_text.contains("takes the match"), "status announces the match win")
	check(not c.has_pending_bot_action(), "no bots act after match over")
	expect_eq(c.start_next_round(), true, "start_next_round starts a fresh match at game_over")
	expect_eq(c.round_number, 1, "fresh match back to round 1")
	expect_eq(c.match_winner, -1, "match winner reset")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "fresh match dealer choice")
	check(c.players[0].bankroll == 100000 or c.players[0].bankroll == GameController.STARTING_BANKROLL, "fresh match bankrolls reset")
	for i in range(c.players.size()):
		expect_eq(c.players[i].bankroll, GameController.STARTING_BANKROLL, "everyone reset to 100k")
		check(not c.players[i].eliminated, "elimination cleared")


func _test_custom_win_target_prize() -> void:
	var fresh := GameController.new()
	expect_eq(fresh.win_target, GameController.WIN_TARGET, "default winning prize is 10,000,000")
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	c.set_win_target(500000)
	expect_eq(c.win_target, 500000, "win target can be changed")
	c.set_win_target(0)
	expect_eq(c.win_target, 1, "win target never drops below 1")
	c.set_win_target(500000)
	# Human dealer at 250k doubles to 500k; weak challengers fold -> match win at the custom prize.
	c.players[0].bankroll = 250000
	_set_hand(c, 0, [4, 4, 4, 4])
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	check(c.human_double(), "human doubles 250k -> 500k")
	expect_eq(c.players[0].bankroll, 500000, "human at the custom prize 500,000")
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 200:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif c.can_human_respond_offer():
			c.human_respond_offer(false)
		else:
			check(false, "unexpected state in phase %s" % c.phase)
			break
		steps += 1
	expect_eq(c.phase, PHASE_GAME_OVER, "round win at the custom prize ends the match")
	expect_eq(c.match_winner, 0, "human is match winner at the custom prize")
	expect_eq(probe.game_winners, [0], "game_ended emitted once with human")
	check(c.status_text.contains("takes the match"), "status announces the match win")
	expect_eq(c.start_next_round(), true, "rematch starts at game_over")
	expect_eq(c.round_number, 1, "rematch back to round 1")
	expect_eq(c.win_target, 500000, "rematch keeps the custom prize")
	# A bankroll below the custom prize is not a match win.
	var human_seed: int = 0
	for s in range(1, 3000):
		var probe_match := GameController.new()
		probe_match.start_match(4, s)
		if probe_match.dealer_index == GameController.HUMAN_INDEX:
			human_seed = s
			break
	check(human_seed > 0, "found a seed where human is dealer")
	c.set_win_target(1000000)
	c.start_match(4, human_seed)
	c.players[0].bankroll = 400000
	_set_hand(c, 0, [4, 4, 4, 4])
	for i in range(1, 4):
		_set_hand(c, i, [0, 1, 2, 3])
	check(c.human_double(), "human doubles 400k -> 800k")
	steps = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 200:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif c.can_human_respond_offer():
			c.human_respond_offer(false)
		else:
			check(false, "unexpected state in phase %s" % c.phase)
			break
		steps += 1
	expect_eq(c.phase, PHASE_ROUND_END, "800k is below the $1,000,000 prize, so no match win")
	expect_eq(c.match_winner, -1, "no match winner below the custom prize")
	expect_eq(c.players[0].bankroll, 800000, "human keeps the doubled 800k")


func _test_high_bankroll_without_round_win_no_victory() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	# Human dealer has four Jacks and doubles to 200k.
	# Seat 1: four Aces, bankroll 1M -> wins -> 2M, and is the strongest winner -> round winner.
	# Seat 2: four Kings, bankroll 6M -> wins -> 12M (>= 10M) but is NOT the strongest winner.
	# Seat 3: weak hand folds.
	_set_hand(c, 0, [1, 1, 1, 1])
	_set_hand(c, 1, [4, 4, 4, 4])
	_set_hand(c, 2, [3, 3, 3, 3])
	_set_hand(c, 3, [0, 1, 2, 3])
	c.players[1].bankroll = 1000000
	c.players[2].bankroll = 6000000
	check(c.human_double(), "human doubles to 200k")
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 200:
		if c.has_pending_bot_action():
			c.advance_bot_action()
		elif c.can_human_respond_offer():
			c.human_respond_offer(false)
		else:
			check(false, "unexpected human action in phase %s" % c.phase)
			break
		steps += 1
	expect_eq(c.phase, PHASE_ROUND_END, "round ends without a match winner")
	expect_eq(c.match_winner, -1, "no match winner: the 12M player did not win the round")
	expect_eq(c.last_round_winner, 1, "strongest winning challenger (seat 1) wins the round")
	expect_eq(c.dealer_index, 1, "seat 1 becomes dealer")
	expect_eq(c.players[1].bankroll, 2000000, "seat 1 doubled to 2M")
	expect_eq(c.players[2].bankroll, 12000000, "seat 2 doubled to 12M")
	expect_eq(c.players[0].bankroll, 100000, "dealer halved 200k -> 100k")
	expect_eq(probe.game_winners.size(), 0, "game_ended not emitted")
	expect_eq(c.challengers, [1, 2] as Array[int], "seats 1 and 2 challenged")
	expect_eq(int(c.last_showdown.get("strongest", -1)), 1, "strongest = seat 1")
	# Continue: seat 2 (12M) is still in the match and can win it later by winning a round.
	check(c.start_next_round(), "match continues")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "round 2 begins")
	expect_eq(c.dealer_index, 1, "seat 1 is dealer in round 2")
	expect_eq(c.players[2].bankroll, 12000000, "12M carries into next round")


func _test_pure_tie_at_high_bankroll_not_a_win() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	var probe := Probe.new()
	probe.attach(c)
	c.players[0].bankroll = 6000000
	for i in range(4):
		_set_hand(c, i, [3, 3, 3, 3])
	check(c.human_double(), "human doubles 6M -> 12M")
	expect_eq(c.players[0].bankroll, 12000000, "human at 12M")
	var steps: int = 0
	while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER and steps < 50:
		check(c.has_pending_bot_action(), "only bots act")
		if not c.has_pending_bot_action():
			break
		c.advance_bot_action()
		steps += 1
	expect_eq(c.phase, PHASE_ROUND_END, "pure tie ends the round, not the match")
	expect_eq(str(c.last_showdown.get("outcome", "")), "pure_tie", "pure_tie outcome")
	expect_eq(c.last_round_winner, -1, "no round winner")
	expect_eq(c.match_winner, -1, ">= 10M without a round win is not a match win")
	expect_eq(probe.game_winners.size(), 0, "game_ended not emitted")
	expect_eq(c.players[0].bankroll, 12000000, "bankroll kept")
	check(c.start_next_round(), "next round starts")
	expect_eq(c.phase, PHASE_DEALER_CHOICE, "human is still dealer next round")
	expect_eq(c.players[0].bankroll, 12000000, "still 12M")


func _test_sole_survivor_and_eliminated_dealer_rotation() -> void:
	# Case 1: sole survivor automatically becomes dealer at round start.
	var c := GameController.new()
	c.start_match(3, 99)
	# Finish round 1 legitimately so we can start round 2.
	c.phase = PHASE_ROUND_END
	c.players[1].bankroll = 0
	c.players[1].eliminated = true
	c.players[2].bankroll = 0
	c.players[2].eliminated = true
	var probe := Probe.new()
	probe.attach(c)
	check(c.start_next_round(), "next round starts")
	expect_eq(c.dealer_index, 0, "sole survivor is dealer even if someone else was")
	expect_eq(c.round_number, 2, "round 2")
	expect_eq(c.players[0].hand.size(), 4, "sole survivor gets a hand")
	expect_eq(c.players[1].hand.size(), 0, "eliminated bot has no hand")
	expect_eq(c.players[2].hand.size(), 0, "eliminated bot has no hand")
	check(c.can_human_double(), "sole survivor human can act as dealer")
	# Only dealer doubles, no offerers -> wins round; 100k < 10M so no match win.
	check(c.human_double(), "human doubles")
	expect_eq(c.phase, PHASE_ROUND_END, "uncontested round ends immediately")
	expect_eq(c.last_round_winner, 0, "sole survivor wins round")
	expect_eq(c.players[0].bankroll, 200000, "doubled bankroll")
	check(not c.players[0].eliminated, "human still active")

	# Case 2: if the dealer seat is eliminated at round start, dealer passes clockwise.
	var d := GameController.new()
	d.start_match(4, 555)
	d.phase = PHASE_ROUND_END
	d.dealer_index = 1
	d.players[1].bankroll = 0
	d.players[1].eliminated = true
	var probe2 := Probe.new()
	probe2.attach(d)
	check(d.start_next_round(), "round starts with eliminated dealer seat")
	expect_eq(d.dealer_index, 2, "dealer role passes clockwise to next active seat")
	expect_eq(probe2.dealer_changes.size(), 1, "dealer_changed emitted")
	check(probe2.dealer_changes.size() == 1 and int(probe2.dealer_changes[0]["old"]) == 1 and int(probe2.dealer_changes[0]["new"]) == 2, "dealer change 1 -> 2")
	expect_eq(d.players[1].hand.size(), 0, "eliminated seat gets no cards")
	for i in [0, 2, 3]:
		expect_eq(d.players[i].hand.size(), 4, "active seat %d gets 4 cards" % i)


func _test_gating_and_clamping() -> void:
	var c := _new_match(4, GameController.HUMAN_INDEX)
	# Not in offers for human: requests rejected.
	check(not c.can_human_offer(), "human not offerer yet")
	check(not c.human_request_offer(1000), "request rejected before offers")
	check(not c.human_challenge(), "challenge rejected before offers")
	check(not c.human_fold(), "fold rejected before offers")
	check(not c.human_take_dealer(), "take rejected before takeover")
	check(not c.human_decline_takeover(), "decline rejected before takeover")
	check(not c.human_respond_offer(true), "response rejected before offer")
	check(not c.start_next_round(), "cannot start next round mid-round")
	expect_eq(c.max_human_offer(), 100000, "max offer is dealer bankroll")
	check(c.human_go_out(), "human goes out")
	check(not c.human_take_dealer(), "old dealer cannot take")
	check(not c.human_decline_takeover(), "old dealer cannot decline")
	# Money formatting helper.
	expect_eq(GameController.format_money(0), "0", "format 0")
	expect_eq(GameController.format_money(999), "999", "format 999")
	expect_eq(GameController.format_money(1000), "1,000", "format 1000")
	expect_eq(GameController.format_money(10000000), "10,000,000", "format 10M")
	expect_eq(GameController.format_money(-1234), "-1,234", "format negative")
	# Hand text sorts descending.
	var hand: Array[int] = [0, 4, 2, 2]
	expect_eq(GameController.hand_text(hand), "Ace, Queen, Queen, 10", "hand_text sorted descending")
	expect_eq(GameController.hand_text([3, 3, 3, 3]), "King, King, King, King", "hand_text four kings")


# ---------------------------------------------------------------------------
# Random full-match simulations with invariant checking
# ---------------------------------------------------------------------------

func _human_step(c: GameController, rng: RandomNumberGenerator) -> bool:
	if c.phase == PHASE_ROUND_END or c.phase == PHASE_GAME_OVER:
		return false
	if c.can_human_double() and c.can_human_go_out():
		if rng.randf() < 0.65:
			c.human_double()
		else:
			c.human_go_out()
		return true
	if c.can_human_double():
		c.human_double()
		return true
	if c.can_human_go_out():
		c.human_go_out()
		return true
	if c.can_human_takeover():
		if rng.randf() < 0.5:
			c.human_take_dealer()
		else:
			c.human_decline_takeover()
		return true
	if c.can_human_offer():
		var mx: int = c.max_human_offer()
		var roll: float = rng.randf()
		if roll < 0.25 and mx > 0:
			var amount: int = rng.randi_range(1, mx)
			c.human_request_offer(amount)
		elif roll < 0.7:
			c.human_challenge()
		else:
			c.human_fold()
		return true
	if c.can_human_respond_offer():
		var amount: int = int(c.pending_offer.get("amount", 0))
		var accept: bool = rng.randf() < 0.35 and amount <= c.players[c.dealer_index].bankroll
		c.human_respond_offer(accept)
		return true
	if c.can_human_challenge_or_fold():
		if rng.randf() < 0.6:
			c.human_challenge()
		else:
			c.human_fold()
		return true
	return false


func _check_round_invariants(c: GameController, tag: String) -> void:
	expect_eq(c.players.size(), c.seat_count, "%s: player count matches seat_count" % tag)
	var rank_counts: Array[int] = [0, 0, 0, 0, 0]
	var active: int = 0
	for i in range(c.players.size()):
		var seat: GameController.Seat = c.players[i]
		check(seat.bankroll >= 0, "%s: seat %d bankroll non-negative" % [tag, i])
		if seat.eliminated:
			check(seat.bankroll == 0, "%s: eliminated seat %d has 0 bankroll" % [tag, i])
		else:
			active += 1
			check(seat.bankroll > 0, "%s: active seat %d has positive bankroll" % [tag, i])
		if seat.hand.size() > 0:
			expect_eq(seat.hand.size(), 4, "%s: seat %d hand size" % [tag, i])
			for card in seat.hand:
				check(card >= 0 and card <= 4, "%s: seat %d card rank in range" % [tag, i])
				rank_counts[int(card)] += 1
		if seat.hand.size() == 0:
			check(seat.eliminated, "%s: empty hand only for eliminated seat %d" % [tag, i])
		check(seat.deal_requests <= GameController.MAX_DEAL_REQUESTS, "%s: seat %d deal requests within the 3-request limit" % [tag, i])
		check(seat.get("filtered_hand") == null, "%s: seat exposes no hidden-card fields" % tag)
	for r in range(5):
		check(rank_counts[r] <= 4, "%s: rank %d appears at most 4 times across dealt hands (got %d)" % [tag, r, rank_counts[r]])
	# Rank deck integrity only holds while all 20 cards are in hands; after an
	# eliminated player's cards remain, the counts still must never exceed 4.
	for i in range(c.players.size()):
		if not c.players[i].eliminated:
			expect_eq(c.players[i].hand.size(), 4, "%s: active seat %d has 4 cards" % [tag, i])
	if c.phase == PHASE_DEALER_CHOICE or c.phase == PHASE_OFFERS or c.phase == PHASE_OFFER_RESPONSE or c.phase == PHASE_CHALLENGE_DECISION:
		check(c.dealer_index >= 0 and c.dealer_index < c.players.size(), "%s: dealer index valid in %s" % [tag, c.phase])
		check(not c.players[c.dealer_index].eliminated, "%s: dealer is active in %s" % [tag, c.phase])
	if c.phase == PHASE_ROUND_END or c.phase == PHASE_GAME_OVER:
		check(c.last_round_winner == int(c.last_showdown.get("round_winner", -2)), "%s: last_round_winner matches last_showdown" % tag)
		check(c.match_winner == -1 or c.phase == PHASE_GAME_OVER, "%s: match winner only in game_over" % tag)
	if c.phase == PHASE_GAME_OVER:
		check(c.match_winner >= 0, "%s: game_over has a match winner" % tag)
		check(c.last_round_winner == c.match_winner, "%s: match winner won the last round" % tag)
		check(c.players[c.match_winner].bankroll >= GameController.WIN_TARGET, "%s: match winner has >= 10M" % tag)
	for i in range(c.challengers.size()):
		var ch: int = c.challengers[i]
		check(ch >= 0 and ch < c.players.size(), "%s: challenger index valid" % tag)
		check(ch != c.dealer_index or c.phase == PHASE_ROUND_END or c.phase == PHASE_GAME_OVER, "%s: dealer never challenges" % tag)


func _test_random_full_match_simulations() -> void:
	var configurations: Array = [
		[3, 11], [3, 202], [3, 3003],
		[4, 7], [4, 88], [4, 512], [4, 9001],
		[5, 17], [5, 404], [5, 7777],
	]
	for config in configurations:
		var seats: int = int(config[0])
		var seed_value: int = int(config[1])
		_current = "sim_%d_seats_seed_%d" % [seats, seed_value]
		var c := GameController.new()
		var probe := Probe.new()
		probe.attach(c)
		c.start_match(seats, seed_value)
		var human_rng := RandomNumberGenerator.new()
		human_rng.seed = seed_value * 7919 + 13
		var rounds_played: int = 0
		var total_steps: int = 0
		var max_rounds: int = 1500
		var sim_ok: bool = true
		while c.phase != PHASE_GAME_OVER and rounds_played < max_rounds:
			_check_round_invariants(c, "start of round %d" % c.round_number)
			var steps: int = 0
			while c.phase != PHASE_ROUND_END and c.phase != PHASE_GAME_OVER:
				if c.has_pending_bot_action():
					c.advance_bot_action()
				elif c.can_human_respond_offer():
					# When bots are waiting on the human dealer, our human step handles it.
					check(_human_step(c, human_rng), "human step handled offer response")
				elif not _human_step(c, human_rng):
					sim_ok = false
					check(false, "deadlock: phase %s, offerer %d, dealer %d, human eliminated %s" % [
						c.phase, c.current_offerer, c.dealer_index, str(c.players[0].eliminated)
					])
					break
				steps += 1
				if steps > 4000:
					sim_ok = false
					check(false, "round exceeded 4000 steps (possible loop) in phase %s" % c.phase)
					break
			if not sim_ok:
				break
			total_steps += steps
			rounds_played += 1
			_check_round_invariants(c, "end of round %d" % c.round_number)
			check(probe.rounds.size() == rounds_played, "one round_ended per round")
			if c.phase == PHASE_ROUND_END:
				check(c.match_winner == -1, "no match winner at round_end")
				check(c.start_next_round(), "start_next_round succeeds from round_end")
			elif c.phase == PHASE_GAME_OVER:
				break
		check(sim_ok, "%s: simulation finished without deadlock" % _current)
		expect_eq(c.phase, PHASE_GAME_OVER, "%s: match reached game_over within %d rounds (played %d)" % [_current, max_rounds, rounds_played])
		if c.phase == PHASE_GAME_OVER:
			check(c.match_winner >= 0 and c.match_winner < seats, "match winner index valid")
			check(c.players[c.match_winner].bankroll >= GameController.WIN_TARGET, "winner bankroll >= 10M")
			check(probe.game_winners.size() == 1 and int(probe.game_winners[0]) == c.match_winner, "game_ended emitted once for the winner")
			check(c.players[c.match_winner].bankroll == GameController.WIN_TARGET or c.players[c.match_winner].bankroll > GameController.WIN_TARGET, "winner crosses the target")
		print("    sim seats=%d seed=%d -> rounds=%d steps=%d winner=%s bankroll=$%s" % [
			seats, seed_value, rounds_played, total_steps,
			c.players[c.match_winner].name if c.match_winner >= 0 else "none",
			GameController.format_money(c.players[c.match_winner].bankroll) if c.match_winner >= 0 else "0"
		])
