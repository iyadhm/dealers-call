extends SceneTree

## Headless tests for bot_brain.gd (BotBrain).
## Run with:
##   godot --headless --path <project> --script res://tests/test_bot_brain.gd
## Exits 0 when every check passes, 1 otherwise.

const BotBrainScript := preload("res://bot_brain.gd")
const GameRulesScript := preload("res://game_rules.gd")

const PROFILES: Array[String] = ["cautious", "bold", "deal"]

var _checks: int = 0
var _failures: Array[String] = []


func _init() -> void:
	var started_ms: int = Time.get_ticks_msec()
	_test_equity_all_hands()
	_test_equity_known_values()
	_test_equity_invalid_inputs()
	_test_equity_strength_ordering()
	_test_equity_cache_isolation()
	_test_decision_types_and_ranges()
	_test_offer_rules()
	_test_offer_response_rules()
	_test_profile_thresholds()
	_test_dealt_hand_rates()
	_test_determinism_and_profile_fallback()
	_test_invalid_inputs_are_safe()
	_test_null_rng_is_safe()

	var elapsed_ms: int = Time.get_ticks_msec() - started_ms
	if _failures.is_empty():
		print("PASS test_bot_brain: %d checks in %d ms" % [_checks, elapsed_ms])
		quit(0)
		return
	printerr("FAIL test_bot_brain: %d of %d checks failed in %d ms" % [_failures.size(), _checks, elapsed_ms])
	for failure in _failures:
		printerr("  [FAIL] " + failure)
	quit(1)


# --- Assertion helpers ------------------------------------------------------

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)


func _check_approx(actual: float, expected: float, tolerance: float, description: String) -> void:
	_checks += 1
	if absf(actual - expected) > tolerance:
		_failures.append("%s (got %.12f, expected %.12f +/- %s)" % [description, actual, expected, str(tolerance)])


# --- Input helpers ----------------------------------------------------------

func _random_hand(rng: RandomNumberGenerator) -> Array[int]:
	var hand: Array[int] = []
	for _i in range(4):
		hand.append(rng.randi_range(0, 4))
	return hand


func _deal_hand(rng: RandomNumberGenerator) -> Array[int]:
	var deck: Array[int] = GameRulesScript.create_deck(rng)
	var hand: Array[int] = []
	for i in range(4):
		hand.append(deck[i])
	return hand


func _all_sorted_hands() -> Array:
	var hands: Array = []
	for a in range(5):
		for b in range(a, 5):
			for c in range(b, 5):
				for d in range(c, 5):
					hands.append([a, b, c, d])
	return hands


func _score(equity: Dictionary) -> float:
	return float(equity["win"]) + 0.5 * float(equity["tie"])


func _check_offer_shape(offer: Dictionary, own_bankroll: int, dealer_bankroll: int, context: String) -> void:
	_check(offer.size() == 3 and offer.has("request") and offer.has("amount") and offer.has("challenge_if_skipped"), "offer keys invalid (%s)" % context)
	_check(typeof(offer.get("request")) == TYPE_BOOL, "offer.request must be bool (%s)" % context)
	_check(typeof(offer.get("amount")) == TYPE_INT, "offer.amount must be int (%s)" % context)
	_check(typeof(offer.get("challenge_if_skipped")) == TYPE_BOOL, "offer.challenge_if_skipped must be bool (%s)" % context)
	var request: bool = bool(offer.get("request", false))
	var amount: int = int(offer.get("amount", -1))
	_check(amount >= 0, "offer amount must not be negative (%s)" % context)
	_check(amount <= maxi(dealer_bankroll, 0), "offer amount %d exceeds dealer bankroll %d (%s)" % [amount, dealer_bankroll, context])
	if request:
		_check(amount >= 1, "requesting offer must ask for at least 1 point (%s)" % context)
		_check(not bool(offer.get("challenge_if_skipped", true)), "a bot asking for a deal must not commit to challenge (%s)" % context)
	else:
		_check(amount == 0, "non-request offer must have amount 0 (%s)" % context)
	if dealer_bankroll <= 0:
		_check(not request, "must never request when dealer bankroll is %d (%s)" % [dealer_bankroll, context])
	if own_bankroll <= 0:
		_check(not request, "eliminated bot must not request (%s)" % context)
		_check(not bool(offer.get("challenge_if_skipped", true)), "eliminated bot must not plan to challenge (%s)" % context)


# --- Equity tests -----------------------------------------------------------

func _test_equity_all_hands() -> void:
	var hands: Array = _all_sorted_hands()
	_check(hands.size() == 70, "expected 70 distinct 4-card rank hands, got %d" % hands.size())
	for hand_variant in hands:
		var hand: Array = hand_variant
		var equity: Dictionary = BotBrainScript.hand_equity(hand)
		_check(equity.size() == 3 and equity.has("win") and equity.has("tie") and equity.has("lose"), "equity keys for %s" % str(hand))
		_check(typeof(equity.get("win")) == TYPE_FLOAT and typeof(equity.get("tie")) == TYPE_FLOAT and typeof(equity.get("lose")) == TYPE_FLOAT, "equity types for %s" % str(hand))
		var win: float = float(equity.get("win", -1.0))
		var tie: float = float(equity.get("tie", -1.0))
		var lose: float = float(equity.get("lose", -1.0))
		_check(win >= 0.0 and tie >= 0.0 and lose >= 0.0, "negative equity for %s" % str(hand))
		_check(win <= 1.0 and tie <= 1.0 and lose <= 1.0, "equity above 1 for %s" % str(hand))
		_check_approx(win + tie + lose, 1.0, 1e-9, "equity must sum to 1 for %s" % str(hand))
		_check_approx(win * 1820.0, round(win * 1820.0), 1e-6, "win count must be whole out of 1820 for %s" % str(hand))
		_check_approx(tie * 1820.0, round(tie * 1820.0), 1e-6, "tie count must be whole out of 1820 for %s" % str(hand))
		_check_approx(lose * 1820.0, round(lose * 1820.0), 1e-6, "lose count must be whole out of 1820 for %s" % str(hand))
		# Card order must not matter (the cache key is the sorted hand).
		var reordered: Array[int] = [int(hand[3]), int(hand[0]), int(hand[2]), int(hand[1])]
		var again: Dictionary = BotBrainScript.hand_equity(reordered)
		_check_approx(float(again["win"]), win, 0.0, "win depends on card order for %s" % str(hand))
		_check_approx(float(again["tie"]), tie, 0.0, "tie depends on card order for %s" % str(hand))
		_check_approx(float(again["lose"]), lose, 0.0, "lose depends on card order for %s" % str(hand))


func _test_equity_known_values() -> void:
	var quad_aces: Dictionary = BotBrainScript.hand_equity([4, 4, 4, 4])
	_check_approx(float(quad_aces["win"]), 1.0, 1e-12, "four aces must always win")
	_check_approx(float(quad_aces["tie"]), 0.0, 1e-12, "four aces cannot tie")
	_check_approx(float(quad_aces["lose"]), 0.0, 1e-12, "four aces cannot lose")

	for rank in range(5):
		var quad: Dictionary = BotBrainScript.hand_equity([rank, rank, rank, rank])
		_check(float(quad["win"]) >= 0.997, "quads of rank %d should win ~1.0, got %s" % [rank, str(quad["win"])])
		_check_approx(float(quad["win"]) + float(quad["tie"]) + float(quad["lose"]), 1.0, 1e-9, "quad equity sum for rank %d" % rank)

	# Four tens can only lose to the four higher quads (4 of the 1820 opposing hands).
	var quad_tens: Dictionary = BotBrainScript.hand_equity([0, 0, 0, 0])
	_check_approx(float(quad_tens["win"]), 1816.0 / 1820.0, 1e-12, "four tens win count")
	_check_approx(float(quad_tens["lose"]), 4.0 / 1820.0, 1e-12, "four tens lose count")
	_check_approx(float(quad_tens["tie"]), 0.0, 1e-12, "four tens cannot tie")

	# The lowest high-card hand (10 Joker Queen King, no ace) can never win, only tie.
	var lowest: Dictionary = BotBrainScript.hand_equity([0, 1, 2, 3])
	_check_approx(float(lowest["win"]), 0.0, 1e-12, "lowest high-card hand can never win")
	_check(float(lowest["tie"]) > 0.0, "lowest high-card hand should sometimes tie")
	_check_approx(float(lowest["lose"]), 1.0 - float(lowest["tie"]), 1e-12, "lowest hand lose must equal 1 - tie")

	# Ace-high high card: 0.2374 win, 0.0445 tie, 0.7181 lose against a random hand.
	var ace_high: Dictionary = BotBrainScript.hand_equity([1, 2, 3, 4])
	_check(float(ace_high["win"]) > float(lowest["win"]), "ace-high must beat king-high as a high card")
	_check(float(ace_high["win"]) < 0.5, "ace-high high card is still an underdog")


func _test_equity_invalid_inputs() -> void:
	var invalid_hands: Array = [
		[],
		[0],
		[0, 1, 2],
		[0, 1, 2, 3, 4],
		[-1, 0, 1, 2],
		[0, 1, 2, 5],
		[0, 0, -2, 4],
		[4, 4, 4, 99],
		[null, 0, 1, 2],
		["4", 4, 4, 4],
		[0.5, 1, 2, 3],
	]
	for bad_variant in invalid_hands:
		var bad: Array = bad_variant
		var equity: Dictionary = BotBrainScript.hand_equity(bad)
		_check(typeof(equity.get("win")) == TYPE_FLOAT and typeof(equity.get("tie")) == TYPE_FLOAT and typeof(equity.get("lose")) == TYPE_FLOAT, "invalid equity types for %s" % str(bad))
		_check(float(equity.get("win", -1.0)) == 0.0, "invalid win must be 0.0 for %s" % str(bad))
		_check(float(equity.get("tie", -1.0)) == 0.0, "invalid tie must be 0.0 for %s" % str(bad))
		_check(float(equity.get("lose", -2.0)) == 1.0, "invalid lose must be 1.0 for %s" % str(bad))


func _test_equity_strength_ordering() -> void:
	# Ordered from weakest to strongest against a random opposing hand.
	var ascending: Array = [
		[0, 1, 2, 3], [0, 1, 2, 4], [0, 1, 3, 4], [0, 2, 3, 4], [1, 2, 3, 4],
		[0, 0, 1, 2], [0, 0, 3, 4], [0, 1, 1, 2], [1, 1, 2, 3], [1, 1, 3, 4],
		[0, 0, 2, 2], [1, 1, 2, 2], [2, 3, 4, 4], [0, 0, 3, 3], [2, 2, 3, 3],
		[0, 0, 4, 4], [3, 3, 4, 4], [0, 1, 1, 1], [0, 2, 2, 2], [0, 3, 3, 3],
		[0, 0, 0, 0], [0, 4, 4, 4], [4, 4, 4, 4],
	]
	var previous_score: float = -1.0
	var previous_hand: Array = []
	for hand_variant in ascending:
		var hand: Array = hand_variant
		var score: float = _score(BotBrainScript.hand_equity(hand))
		_check(score > previous_score, "expected %s (%.6f) to be stronger than %s (%.6f)" % [str(hand), score, str(previous_hand), previous_score])
		previous_score = score
		previous_hand = hand

	# Category sanity: quads > trips > two pair > one pair > high card.
	var high_card: float = _score(BotBrainScript.hand_equity([4, 3, 2, 1]))
	var one_pair: float = _score(BotBrainScript.hand_equity([4, 4, 3, 2]))
	var two_pair: float = _score(BotBrainScript.hand_equity([4, 4, 3, 3]))
	var trips: float = _score(BotBrainScript.hand_equity([4, 4, 4, 3]))
	var quads: float = _score(BotBrainScript.hand_equity([4, 4, 4, 4]))
	_check(high_card < one_pair and one_pair < two_pair and two_pair < trips and trips < quads, "category equity ordering broken: %.4f %.4f %.4f %.4f %.4f" % [high_card, one_pair, two_pair, trips, quads])


func _test_equity_cache_isolation() -> void:
	var original: Dictionary = BotBrainScript.hand_equity([0, 2, 4, 4])
	var win_before: float = float(original["win"])
	original["win"] = 123.0
	original["lose"] = -5.0
	var again: Dictionary = BotBrainScript.hand_equity([4, 0, 4, 2])
	_check_approx(float(again["win"]), win_before, 0.0, "cache must survive caller mutation of a returned equity")
	_check_approx(float(again["win"]) + float(again["tie"]) + float(again["lose"]), 1.0, 1e-9, "cached equity must still sum to 1")


# --- Decision tests ---------------------------------------------------------

func _test_decision_types_and_ranges() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 101
	var profiles_with_fallback: Array[String] = ["cautious", "bold", "deal", "unknown", ""]
	var bankrolls: Array[int] = [0, 1, 2, 5, 100, 5000, 100000, 1000000, 10000000]
	for profile in profiles_with_fallback:
		for i in range(250):
			var hand: Array[int] = _random_hand(rng)
			var bankroll: int = bankrolls[i % bankrolls.size()]
			var dealer_bankroll: int = bankrolls[(i * 3 + 1) % bankrolls.size()]
			var own_bankroll: int = bankrolls[(i * 5 + 2) % bankrolls.size()]
			var offer_amount: int = rng.randi_range(-5, dealer_bankroll + 5)
			var context: String = "profile=%s i=%d hand=%s" % [profile, i, str(hand)]

			var choice: String = BotBrainScript.decide_dealer_choice(hand, bankroll, profile, rng)
			_check(typeof(choice) == TYPE_STRING and (choice == "double" or choice == "out"), "invalid dealer choice %s (%s)" % [str(choice), context])

			var takeover: bool = BotBrainScript.decide_takeover(hand, bankroll, profile, rng)
			_check(typeof(takeover) == TYPE_BOOL, "takeover must be bool (%s)" % context)

			var offer: Dictionary = BotBrainScript.decide_offer(hand, own_bankroll, dealer_bankroll, profile, rng)
			_check_offer_shape(offer, own_bankroll, dealer_bankroll, context)

			var accept: bool = BotBrainScript.decide_offer_response(hand, dealer_bankroll, offer_amount, profile, rng)
			_check(typeof(accept) == TYPE_BOOL, "offer response must be bool (%s)" % context)
			if accept:
				_check(dealer_bankroll > 0 and offer_amount > 0 and offer_amount <= dealer_bankroll, "accepted unaffordable offer %d of %d (%s)" % [offer_amount, dealer_bankroll, context])
			if dealer_bankroll <= 0 or offer_amount <= 0 or offer_amount > dealer_bankroll:
				_check(not accept, "must refuse illegal offer %d of %d (%s)" % [offer_amount, dealer_bankroll, context])

			var challenge: bool = BotBrainScript.decide_challenge(hand, profile, rng)
			_check(typeof(challenge) == TYPE_BOOL, "challenge must be bool (%s)" % context)


func _test_offer_rules() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 202
	var weakest: Array[int] = [0, 1, 2, 3]
	var strongest: Array[int] = [4, 4, 4, 4]

	# Strong hands never sell the fold; they skip the offer and plan to challenge.
	for profile in PROFILES:
		for i in range(30):
			var strong_offer: Dictionary = BotBrainScript.decide_offer(strongest, 100000, 100000, profile, rng)
			_check_offer_shape(strong_offer, 100000, 100000, "strong hand, %s" % profile)
			_check(not bool(strong_offer.get("request", true)), "strong hand must not request a deal (%s)" % profile)
			_check(int(strong_offer.get("amount", -1)) == 0, "strong hand offer amount must be 0 (%s)" % profile)
			_check(bool(strong_offer.get("challenge_if_skipped", false)), "strong hand must challenge if no offer (%s)" % profile)

	# Weakest hand: ask rates and ask sizes differ by profile.
	for profile in PROFILES:
		var trials: int = 300
		var asks: int = 0
		var fraction_sum: float = 0.0
		for i in range(trials):
			var offer: Dictionary = BotBrainScript.decide_offer(weakest, 100000, 100000, profile, rng)
			_check_offer_shape(offer, 100000, 100000, "weakest hand, %s" % profile)
			if bool(offer.get("request", false)):
				asks += 1
				var amount: int = int(offer.get("amount", 0))
				fraction_sum += float(amount) / 100000.0
			else:
				_check(not bool(offer.get("challenge_if_skipped", true)), "weakest hand must fold if it skips offering (%s)" % profile)
		var ask_rate: float = float(asks) / float(trials)
		var average_fraction: float = fraction_sum / float(maxi(asks, 1))
		print("  offer rates    %-8s ask=%5.1f%% avg_ask=%.2f%% of dealer bankroll" % [profile, ask_rate * 100.0, average_fraction * 100.0])
		if profile == "deal":
			_check(asks == trials, "deal profile should always ask with the weakest hand (%d/%d)" % [asks, trials])
			_check(average_fraction > 0.15 and average_fraction < 0.25, "deal average ask fraction %.4f outside expected band" % average_fraction)
		elif profile == "cautious":
			_check(ask_rate > 0.8 and ask_rate < 0.98, "cautious ask rate %.3f outside expected band" % ask_rate)
			_check(average_fraction > 0.11 and average_fraction < 0.19, "cautious average ask fraction %.4f outside expected band" % average_fraction)
		else:
			_check(ask_rate > 0.38 and ask_rate < 0.62, "bold ask rate %.3f outside expected band" % ask_rate)
			_check(average_fraction > 0.06 and average_fraction < 0.11, "bold average ask fraction %.4f outside expected band" % average_fraction)

	# Bankroll caps: amount is always 1..dealer_bankroll, even for tiny or huge bankrolls.
	var bankroll_cases: Array[int] = [1, 2, 3, 10, 100, 999, 100000, 10000000]
	for profile in PROFILES:
		for dealer_bankroll in bankroll_cases:
			for i in range(12):
				var offer: Dictionary = BotBrainScript.decide_offer(weakest, 100000, dealer_bankroll, profile, rng)
				_check_offer_shape(offer, 100000, dealer_bankroll, "bankroll=%d, %s" % [dealer_bankroll, profile])
				if profile == "deal":
					_check(bool(offer.get("request", false)), "deal profile must request with the weakest hand when dealer has %d" % dealer_bankroll)
				if bool(offer.get("request", false)):
					var amount: int = int(offer.get("amount", 0))
					_check(amount >= 1 and amount <= dealer_bankroll, "amount %d outside 1..%d (%s)" % [amount, dealer_bankroll, profile])
					if dealer_bankroll == 1:
						_check(amount == 1, "a 1-point dealer bankroll can only be asked for 1 point")
					if dealer_bankroll >= 100000:
						_check(amount < dealer_bankroll, "large dealer bankroll should not be asked for in full (%s)" % profile)

	# No request when the dealer cannot pay or when the bot is eliminated.
	for profile in PROFILES:
		for dealer_bankroll in [0, -1, -100000]:
			for i in range(20):
				var offer: Dictionary = BotBrainScript.decide_offer(weakest, 100000, dealer_bankroll, profile, rng)
				_check(not bool(offer.get("request", true)), "must not request from dealer bankroll %d (%s)" % [dealer_bankroll, profile])
				_check(int(offer.get("amount", -1)) == 0, "amount must be 0 when dealer bankroll is %d (%s)" % [dealer_bankroll, profile])
				_check(not bool(offer.get("challenge_if_skipped", true)), "weakest hand must not challenge (%s)" % profile)
		for own_bankroll in [0, -50]:
			var broke_offer: Dictionary = BotBrainScript.decide_offer(weakest, own_bankroll, 100000, profile, rng)
			_check_offer_shape(broke_offer, own_bankroll, 100000, "own_bankroll=%d, %s" % [own_bankroll, profile])
			_check(not bool(broke_offer.get("request", true)), "eliminated bot must not request (own_bankroll=%d, %s)" % [own_bankroll, profile])
			_check(int(broke_offer.get("amount", -1)) == 0, "eliminated bot amount must be 0 (%s)" % profile)

	# decide_offer agrees with decide_challenge: a bot only asks when it would fold,
	# and challenge_if_skipped matches decide_challenge whenever no offer is made.
	var mirror: RandomNumberGenerator = RandomNumberGenerator.new()
	for i in range(400):
		var hand: Array[int] = _deal_hand(rng)
		var profile: String = PROFILES[i % PROFILES.size()]
		var own_bankroll: int = rng.randi_range(1, 500000)
		var dealer_bankroll: int = rng.randi_range(0, 500000)
		mirror.state = rng.state
		var offer: Dictionary = BotBrainScript.decide_offer(hand, own_bankroll, dealer_bankroll, profile, rng)
		var direct_challenge: bool = BotBrainScript.decide_challenge(hand, profile, mirror)
		var request: bool = bool(offer.get("request", false))
		var skipped_challenge: bool = bool(offer.get("challenge_if_skipped", false))
		if request:
			_check(not direct_challenge, "offered a deal although decide_challenge would challenge (i=%d, %s)" % [i, profile])
		else:
			_check(skipped_challenge == direct_challenge, "challenge_if_skipped %s != decide_challenge %s (i=%d, %s)" % [str(skipped_challenge), str(direct_challenge), i, profile])


func _test_offer_response_rules() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 303
	var quad_aces: Array[int] = [4, 4, 4, 4]
	var dealer_bankroll: int = 100000
	# With four aces the dealer's risk is 0, so the limit is bankroll * 0.03 * multiplier.
	var expected_limits: Dictionary = {"cautious": 2400, "bold": 1500, "deal": 3750}
	for profile in PROFILES:
		var limit: int = int(expected_limits[profile])
		_check(BotBrainScript.decide_offer_response(quad_aces, dealer_bankroll, limit, profile, rng), "%s dealer with quad aces should accept %d" % [profile, limit])
		_check(not BotBrainScript.decide_offer_response(quad_aces, dealer_bankroll, limit + 1, profile, rng), "%s dealer with quad aces should refuse %d" % [profile, limit + 1])
		_check(not BotBrainScript.decide_offer_response(quad_aces, dealer_bankroll, dealer_bankroll + 1, profile, rng), "%s dealer must refuse an offer above its bankroll" % profile)
		_check(not BotBrainScript.decide_offer_response(quad_aces, dealer_bankroll, 0, profile, rng), "%s dealer must refuse a zero offer" % profile)
		_check(not BotBrainScript.decide_offer_response(quad_aces, dealer_bankroll, -50, profile, rng), "%s dealer must refuse a negative offer" % profile)
		_check(not BotBrainScript.decide_offer_response(quad_aces, 0, 1, profile, rng), "%s dealer with zero bankroll must refuse" % profile)
		_check(not BotBrainScript.decide_offer_response(quad_aces, -1000, 1, profile, rng), "%s dealer with negative bankroll must refuse" % profile)
		_check(not BotBrainScript.decide_offer_response([], dealer_bankroll, 1, profile, rng), "%s dealer with an invalid hand must refuse" % profile)
		_check(not BotBrainScript.decide_offer_response([4, 4, 4, 5], dealer_bankroll, 1, profile, rng), "%s dealer with an invalid rank must refuse" % profile)
		# A one-point bankroll cannot cover any positive offer under the limit formula.
		_check(not BotBrainScript.decide_offer_response(quad_aces, 1, 1, profile, rng), "%s dealer with 1 point must refuse a 1-point offer" % profile)

	# Weak dealer hands lose often to random hands, so they accept larger offers.
	var weak_dealer: Array[int] = [0, 1, 2, 3]
	for profile in PROFILES:
		_check(BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 5000, profile, rng), "%s dealer with the weakest hand should accept 5000" % profile)
		_check(BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 10000, profile, rng), "%s dealer with the weakest hand should accept 10000" % profile)
		_check(not BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 50000, profile, rng), "%s dealer with the weakest hand should refuse 50000" % profile)
	_check(BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 30000, "deal", rng), "deal dealer with the weakest hand should accept 30000")
	_check(BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 25000, "cautious", rng), "cautious dealer with the weakest hand should accept 25000")
	_check(not BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 26000, "cautious", rng), "cautious dealer with the weakest hand should refuse 26000")
	_check(not BotBrainScript.decide_offer_response(weak_dealer, dealer_bankroll, 16000, "bold", rng), "bold dealer with the weakest hand should refuse 16000")

	# Fuzz against the documented acceptance-limit formula.
	var multipliers: Dictionary = {"cautious": 0.8, "bold": 0.5, "deal": 1.25}
	for i in range(500):
		var hand: Array[int] = _random_hand(rng)
		var profile: String = PROFILES[i % PROFILES.size()]
		var bankroll: int = rng.randi_range(0, 2000000)
		var amount: int = rng.randi_range(-10, bankroll + 10)
		var accepted: bool = BotBrainScript.decide_offer_response(hand, bankroll, amount, profile, rng)
		if accepted:
			_check(amount > 0 and bankroll > 0 and amount <= bankroll, "accepted unaffordable offer %d of %d (%s)" % [amount, bankroll, profile])
			_check(bankroll > 1, "a 1-point dealer can never accept under the limit formula")
		var risk: float = float(BotBrainScript.hand_equity(hand)["lose"])
		var multiplier: float = float(multipliers[profile])
		var limit: float = float(bankroll) * (0.03 + 0.30 * risk) * multiplier
		var expected: bool = bankroll > 0 and amount > 0 and amount <= bankroll and float(amount) <= limit
		_check(accepted == expected, "response mismatch: amount=%d bankroll=%d profile=%s risk=%.6f accepted=%s expected=%s" % [amount, bankroll, profile, risk, str(accepted), str(expected)])
		if bankroll <= 0 or amount <= 0 or amount > bankroll:
			_check(not accepted, "must refuse illegal offer %d of %d (%s)" % [amount, bankroll, profile])


func _test_profile_thresholds() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 505
	var strong_hand: Array[int] = [2, 3, 4, 4]   # pair of aces, EV ~0.78
	var weakest_hand: Array[int] = [0, 1, 2, 3]  # EV ~ -0.478
	var joker_pair: Array[int] = [0, 1, 1, 2]    # EV ~ 0.0514, just above cautious 0.05
	var low_pair: Array[int] = [0, 0, 1, 3]      # EV ~ -0.0920, just above bold -0.10
	var pair_jokers: Array[int] = [1, 1, 2, 3]   # score ~0.4541, just below cautious 0.46
	var small_pair: Array[int] = [0, 1, 1, 2]    # score ~0.3684, just above bold 0.36

	# Clear challenge cases.
	for profile in PROFILES:
		for i in range(40):
			_check(BotBrainScript.decide_challenge(strong_hand, profile, rng), "strong hand must challenge (%s)" % profile)
			_check(not BotBrainScript.decide_challenge(weakest_hand, profile, rng), "weakest hand must fold (%s)" % profile)

	# RNG jitter around the challenge thresholds.
	var cautious_challenge_true: int = 0
	var bold_challenge_true: int = 0
	for i in range(200):
		if BotBrainScript.decide_challenge(joker_pair, "cautious", rng):
			cautious_challenge_true += 1
		_check(BotBrainScript.decide_challenge(joker_pair, "deal", rng), "deal must challenge when EV ~0.051 > 0.0")
		_check(BotBrainScript.decide_challenge(joker_pair, "bold", rng), "bold must challenge when EV ~0.051 > -0.10")
		if BotBrainScript.decide_challenge(low_pair, "bold", rng):
			bold_challenge_true += 1
		_check(not BotBrainScript.decide_challenge(low_pair, "deal", rng), "deal must fold when EV ~ -0.092 < 0.0")
		_check(not BotBrainScript.decide_challenge(low_pair, "cautious", rng), "cautious must fold when EV ~ -0.092 < 0.05")
	_check(cautious_challenge_true > 0 and cautious_challenge_true < 200, "cautious jitter should sometimes fold the borderline EV~0.051 hand (challenged %d/200)" % cautious_challenge_true)
	_check(bold_challenge_true > 0 and bold_challenge_true < 200, "bold jitter should sometimes challenge the borderline EV~-0.092 hand (challenged %d/200)" % bold_challenge_true)

	# Clear takeover cases.
	for profile in PROFILES:
		for i in range(40):
			_check(BotBrainScript.decide_takeover([4, 4, 4, 4], 100000, profile, rng), "quad aces must take the dealer role (%s)" % profile)
			_check(not BotBrainScript.decide_takeover(weakest_hand, 100000, profile, rng), "weakest hand must decline the dealer role (%s)" % profile)

	# RNG jitter around the takeover thresholds.
	var cautious_take_true: int = 0
	var bold_take_true: int = 0
	for i in range(200):
		if BotBrainScript.decide_takeover(pair_jokers, 100000, "cautious", rng):
			cautious_take_true += 1
		_check(BotBrainScript.decide_takeover(pair_jokers, 100000, "deal", rng), "deal threshold 0.42 must accept score ~0.454")
		_check(BotBrainScript.decide_takeover(pair_jokers, 100000, "bold", rng), "bold threshold 0.36 must accept score ~0.454")
		if BotBrainScript.decide_takeover(small_pair, 100000, "bold", rng):
			bold_take_true += 1
		_check(not BotBrainScript.decide_takeover(small_pair, 100000, "deal", rng), "deal threshold 0.42 must decline score ~0.368")
		_check(not BotBrainScript.decide_takeover(small_pair, 100000, "cautious", rng), "cautious threshold 0.46 must decline score ~0.368")
	_check(cautious_take_true > 0 and cautious_take_true < 200, "cautious jitter near the 0.46 takeover threshold (took %d/200)" % cautious_take_true)
	_check(bold_take_true > 0 and bold_take_true < 200, "bold jitter near the 0.36 takeover threshold (took %d/200)" % bold_take_true)

	# Strong dealer hands always double.
	for profile in PROFILES:
		for i in range(40):
			_check(BotBrainScript.decide_dealer_choice([4, 4, 4, 4], 100000, profile, rng) == "double", "quad aces must always double (%s)" % profile)
			_check(BotBrainScript.decide_dealer_choice(strong_hand, 100000, profile, rng) == "double", "pair of aces must always double (%s)" % profile)


func _test_dealt_hand_rates() -> void:
	var deals: int = 800
	var stats: Dictionary = {}
	for profile in PROFILES:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 777
		var doubles: int = 0
		var takeovers: int = 0
		var challenges: int = 0
		var requests: int = 0
		for i in range(deals):
			var hand: Array[int] = _deal_hand(rng)
			if BotBrainScript.decide_dealer_choice(hand, 100000, profile, rng) == "double":
				doubles += 1
			if BotBrainScript.decide_takeover(hand, 100000, profile, rng):
				takeovers += 1
			if BotBrainScript.decide_challenge(hand, profile, rng):
				challenges += 1
			var offer: Dictionary = BotBrainScript.decide_offer(hand, 100000, 100000, profile, rng)
			if bool(offer.get("request", false)):
				requests += 1
		var rates: Dictionary = {
			"double": float(doubles) / float(deals),
			"takeover": float(takeovers) / float(deals),
			"challenge": float(challenges) / float(deals),
			"request": float(requests) / float(deals),
		}
		stats[profile] = rates
		print("  dealt-hand rates %-8s double=%5.1f%% takeover=%5.1f%% challenge=%5.1f%% request=%5.1f%%" % [profile, float(rates["double"]) * 100.0, float(rates["takeover"]) * 100.0, float(rates["challenge"]) * 100.0, float(rates["request"]) * 100.0])

	var cautious: Dictionary = stats["cautious"]
	var bold: Dictionary = stats["bold"]
	var deal: Dictionary = stats["deal"]

	# Dealer choice: bold almost always doubles; cautious/deal double most of the time.
	_check(float(bold["double"]) >= 0.95, "bold should almost always double (got %.3f)" % float(bold["double"]))
	_check(float(cautious["double"]) >= 0.80 and float(cautious["double"]) <= 0.96, "cautious double rate %.3f outside expected band" % float(cautious["double"]))
	_check(float(deal["double"]) >= 0.84 and float(deal["double"]) <= 0.97, "deal double rate %.3f outside expected band" % float(deal["double"]))
	_check(float(bold["double"]) > float(cautious["double"]), "bold should double more often than cautious")
	_check(float(bold["double"]) > float(deal["double"]), "bold should double more often than deal")

	# Challenge: bold challenges most; cautious is the pickiest.
	_check(float(cautious["challenge"]) >= 0.52 and float(cautious["challenge"]) <= 0.70, "cautious challenge rate %.3f outside expected band" % float(cautious["challenge"]))
	_check(float(deal["challenge"]) >= 0.53 and float(deal["challenge"]) <= 0.70, "deal challenge rate %.3f outside expected band" % float(deal["challenge"]))
	_check(float(bold["challenge"]) >= 0.63 and float(bold["challenge"]) <= 0.81, "bold challenge rate %.3f outside expected band" % float(bold["challenge"]))
	_check(float(bold["challenge"]) > float(cautious["challenge"]), "bold should challenge more often than cautious")
	_check(float(bold["challenge"]) > float(deal["challenge"]), "bold should challenge more often than deal")

	# Takeover: bold takes the role most readily.
	_check(float(cautious["takeover"]) >= 0.45 and float(cautious["takeover"]) <= 0.62, "cautious takeover rate %.3f outside expected band" % float(cautious["takeover"]))
	_check(float(deal["takeover"]) >= 0.48 and float(deal["takeover"]) <= 0.65, "deal takeover rate %.3f outside expected band" % float(deal["takeover"]))
	_check(float(bold["takeover"]) >= 0.53 and float(bold["takeover"]) <= 0.70, "bold takeover rate %.3f outside expected band" % float(bold["takeover"]))
	_check(float(bold["takeover"]) > float(cautious["takeover"]), "bold should take the dealer role more often than cautious")
	_check(float(bold["takeover"]) > float(deal["takeover"]), "bold should take the dealer role more often than deal")

	# Offers: bold asks least; deal asks most.
	_check(float(bold["request"]) < 0.25, "bold should rarely ask for a deal (got %.3f)" % float(bold["request"]))
	_check(float(cautious["request"]) > float(bold["request"]), "cautious should ask more often than bold")
	_check(float(deal["request"]) > float(bold["request"]), "deal should ask more often than bold")
	_check(float(deal["request"]) >= 0.27, "deal should ask often (got %.3f)" % float(deal["request"]))


func _decision_script(seed_value: int, profile: String, steps: int) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var output: Array = []
	var bankroll: int = 100000
	for i in range(steps):
		var hand: Array[int] = _deal_hand(rng)
		var dealer_bankroll: int = 1000 + rng.randi_range(0, 400000)
		output.append(BotBrainScript.decide_dealer_choice(hand, bankroll, profile, rng))
		output.append(BotBrainScript.decide_takeover(hand, bankroll, profile, rng))
		output.append(BotBrainScript.decide_offer(hand, bankroll, dealer_bankroll, profile, rng))
		output.append(BotBrainScript.decide_challenge(hand, profile, rng))
		output.append(BotBrainScript.decide_offer_response(hand, dealer_bankroll, rng.randi_range(1, dealer_bankroll), profile, rng))
		if i % 7 == 0:
			bankroll = maxi(1, bankroll / 2)
	return output


func _test_determinism_and_profile_fallback() -> void:
	var bold_reference: Array = _decision_script(424242, "bold", 100)
	_check(not bold_reference.is_empty(), "decision script must produce output")
	for profile in PROFILES:
		var first: Array = _decision_script(424242, profile, 100)
		var second: Array = _decision_script(424242, profile, 100)
		_check(first == second, "seeded decision sequence must be deterministic for %s" % profile)
	# Unknown and empty profiles fall back to bold exactly.
	var unknown_sequence: Array = _decision_script(424242, "unknown-profile", 100)
	var empty_sequence: Array = _decision_script(424242, "", 100)
	_check(unknown_sequence == bold_reference, "unknown profile must behave exactly like bold")
	_check(empty_sequence == bold_reference, "empty profile must behave exactly like bold")
	# Different seeds should eventually diverge (jitter is real).
	var other_seed: Array = _decision_script(987654, "bold", 100)
	_check(other_seed != bold_reference, "different RNG seeds should produce different jittered decisions")


func _test_invalid_inputs_are_safe() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 404
	var invalid_hands: Array = [
		[],
		[0],
		[0, 1, 2],
		[0, 1, 2, 3, 4],
		[-1, 0, 1, 2],
		[0, 1, 2, 99],
		[4, 4, 4, 5],
		[null, 0, 1, 2],
		["4", 4, 4, 4],
		[0.5, 1, 2, 3],
	]
	for bad_variant in invalid_hands:
		var bad: Array = bad_variant
		for profile in ["cautious", "bold", "deal", "weird"]:
			var context: String = "hand=%s profile=%s" % [str(bad), profile]
			var choice: String = BotBrainScript.decide_dealer_choice(bad, 100000, profile, rng)
			_check(choice == "out", "invalid hand dealer choice must be out (%s), got %s" % [context, choice])
			_check(not BotBrainScript.decide_takeover(bad, 100000, profile, rng), "invalid hand must decline takeover (%s)" % context)
			var offer: Dictionary = BotBrainScript.decide_offer(bad, 100000, 100000, profile, rng)
			_check_offer_shape(offer, 100000, 100000, context)
			_check(not bool(offer.get("request", true)), "invalid hand must not request (%s)" % context)
			_check(int(offer.get("amount", -1)) == 0, "invalid hand amount must be 0 (%s)" % context)
			_check(not bool(offer.get("challenge_if_skipped", true)), "invalid hand must not plan to challenge (%s)" % context)
			_check(not BotBrainScript.decide_offer_response(bad, 100000, 1000, profile, rng), "invalid dealer hand must refuse offers (%s)" % context)
			_check(not BotBrainScript.decide_challenge(bad, profile, rng), "invalid hand must fold (%s)" % context)


func _test_null_rng_is_safe() -> void:
	var null_rng: RandomNumberGenerator = null
	var hand: Array[int] = [2, 3, 4, 4]
	var weak_hand: Array[int] = [0, 1, 2, 3]
	for profile in PROFILES:
		var choice: String = BotBrainScript.decide_dealer_choice(hand, 100000, profile, null_rng)
		_check(choice == "double" or choice == "out", "null rng dealer choice invalid (%s)" % profile)
		_check(typeof(BotBrainScript.decide_takeover(hand, 100000, profile, null_rng)) == TYPE_BOOL, "null rng takeover must return bool (%s)" % profile)
		var offer: Dictionary = BotBrainScript.decide_offer(weak_hand, 100000, 100000, profile, null_rng)
		_check_offer_shape(offer, 100000, 100000, "null rng, %s" % profile)
		_check(BotBrainScript.decide_offer_response(hand, 100000, 1000, profile, null_rng), "null rng offer response should still accept an affordable offer (%s)" % profile)
		_check(typeof(BotBrainScript.decide_challenge(hand, profile, null_rng)) == TYPE_BOOL, "null rng challenge must return bool (%s)" % profile)
