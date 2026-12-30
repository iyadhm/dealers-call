class_name BotBrain
extends RefCounted

## Pure decision helpers for Dealer's Call bots.
##
## Every function is static and uses only information a bot is allowed to know:
## its own hand, its own bankroll, the public dealer bankroll and its profile.
## Hand strength comes from hand_equity(): the bot's four cards against a
## uniformly random 4-card hand drawn from the 16 unseen cards of the deck.
##
## Profiles: "cautious", "bold", "deal". Unknown profiles fall back to "bold".
## A null rng is tolerated (neutral jitter, deterministic probability picks).

const PROFILE_CAUTIOUS := "cautious"
const PROFILE_BOLD := "bold"
const PROFILE_DEAL := "deal"

## Challenge: expected bankroll change in units of the bot's own bankroll.
## A win doubles (+1.0), a loss halves (-0.5), a tie changes nothing (0.0).
const CHALLENGE_EV_THRESHOLD: Dictionary = {
	PROFILE_CAUTIOUS: 0.05,
	PROFILE_BOLD: -0.10,
	PROFILE_DEAL: 0.0,
}
const CHALLENGE_JITTER := 0.02

## Takeover: minimum equity score (win + 0.5 * tie) required to take the dealer role.
const TAKEOVER_SCORE_THRESHOLD: Dictionary = {
	PROFILE_CAUTIOUS: 0.46,
	PROFILE_BOLD: 0.36,
	PROFILE_DEAL: 0.42,
}
const TAKEOVER_JITTER := 0.02

## Dealer choice: hands scoring below the floor count as weak. The further below
## the floor, the more likely the dealer goes out instead of doubling. Bold
## dealers almost always double; cautious and deal-focused dealers double most
## of the time and only go out with weak hands.
const DEALER_OUT_FLOOR: Dictionary = {
	PROFILE_CAUTIOUS: 0.36,
	PROFILE_BOLD: 0.28,
	PROFILE_DEAL: 0.32,
}
const DEALER_OUT_MAX_CHANCE: Dictionary = {
	PROFILE_CAUTIOUS: 0.60,
	PROFILE_BOLD: 0.12,
	PROFILE_DEAL: 0.50,
}

## Offer response: accept while amount <= dealer_bankroll * (base + risk * weight) * profile multiplier.
const OFFER_RESPONSE_BASE_FRACTION := 0.03
const OFFER_RESPONSE_RISK_FRACTION := 0.30
const OFFER_RESPONSE_PROFILE_MULT: Dictionary = {
	PROFILE_CAUTIOUS: 0.8,
	PROFILE_BOLD: 0.5,
	PROFILE_DEAL: 1.25,
}

## Offer requests: only a bot that would otherwise fold asks the dealer for a
## deal. The requested fraction of the dealer bankroll grows with hand weakness.
## Deal-focused bots ask most often and for the most; bold bots ask least.
const OFFER_ASK_CHANCE: Dictionary = {
	PROFILE_CAUTIOUS: 0.9,
	PROFILE_BOLD: 0.5,
	PROFILE_DEAL: 1.0,
}
const OFFER_BASE_FRACTION: Dictionary = {
	PROFILE_CAUTIOUS: 0.035,
	PROFILE_BOLD: 0.02,
	PROFILE_DEAL: 0.05,
}
const OFFER_WEAKNESS_FRACTION: Dictionary = {
	PROFILE_CAUTIOUS: 0.12,
	PROFILE_BOLD: 0.07,
	PROFILE_DEAL: 0.15,
}
const OFFER_FRACTION_JITTER := 0.10

## Re-offer after a refusal: the offerer may change the price while requests
## remain (3 per round). Only a bot that would fold rather than challenge keeps
## bargaining, and it asks for less than the price the dealer just refused.
const REOFFER_CHANCE: Dictionary = {
	PROFILE_CAUTIOUS: 0.65,
	PROFILE_BOLD: 0.45,
	PROFILE_DEAL: 0.85,
}
const REOFFER_CUT := 0.65

## Equity cache keyed by sorted hand, e.g. "[0, 1, 2, 4]".
static var _equity_cache: Dictionary = {}


## Returns {"win": float, "tie": float, "lose": float} for `hand` against a
## uniformly random 4-card hand from the 16 unseen cards of the 20-card deck.
## Enumerates all C(16, 4) = 1820 combinations and caches by sorted hand.
## Invalid input returns {"win": 0.0, "tie": 0.0, "lose": 1.0}.
static func hand_equity(hand: Array) -> Dictionary:
	if not _is_valid_hand(hand):
		return {"win": 0.0, "tie": 0.0, "lose": 1.0}

	var hand_key: String = _hand_key(hand)
	if _equity_cache.has(hand_key):
		var cached: Dictionary = _equity_cache[hand_key]
		return cached.duplicate()

	var own_score: Array[int] = GameRules.evaluate_hand(hand)
	var unseen: Array[int] = _unseen_cards(hand)
	var wins: int = 0
	var ties: int = 0
	var total: int = 0
	var unseen_size: int = unseen.size()
	for a in range(unseen_size - 3):
		for b in range(a + 1, unseen_size - 2):
			for c in range(b + 1, unseen_size - 1):
				for d in range(c + 1, unseen_size):
					var opposing_score: Array[int] = GameRules.evaluate_hand([unseen[a], unseen[b], unseen[c], unseen[d]])
					var comparison: int = GameRules.compare_scores(own_score, opposing_score)
					if comparison > 0:
						wins += 1
					elif comparison == 0:
						ties += 1
					total += 1

	var win_rate: float = float(wins) / float(total)
	var tie_rate: float = float(ties) / float(total)
	var lose_rate: float = float(total - wins - ties) / float(total)
	var result: Dictionary = {"win": win_rate, "tie": tie_rate, "lose": lose_rate}
	_equity_cache[hand_key] = result
	return result.duplicate()


## Dealer decides to double the bankroll ("double") or fold the dealer role ("out").
static func decide_dealer_choice(hand: Array, bankroll: int, profile: String, rng: RandomNumberGenerator) -> String:
	if not _is_valid_hand(hand) or bankroll <= 0:
		return "out"

	var resolved: String = _resolve_profile(profile)
	var score: float = _equity_score(hand)
	var weak_floor: float = float(DEALER_OUT_FLOOR[resolved])
	var weakness: float = clampf((weak_floor - score) / weak_floor, 0.0, 1.0)
	var out_chance: float = weakness * float(DEALER_OUT_MAX_CHANCE[resolved])
	if _chance(rng, out_chance):
		return "out"
	return "double"


## True = take the dealer role after the previous dealer went out; false = fold.
static func decide_takeover(hand: Array, bankroll: int, profile: String, rng: RandomNumberGenerator) -> bool:
	if not _is_valid_hand(hand) or bankroll <= 0:
		return false

	var resolved: String = _resolve_profile(profile)
	var threshold: float = float(TAKEOVER_SCORE_THRESHOLD[resolved])
	return _equity_score(hand) + _jitter(rng, TAKEOVER_JITTER) >= threshold


## Non-dealer asks the dealer to pay for a fold.
## Returns {"request": bool, "amount": int, "challenge_if_skipped": bool}.
## `amount` is whole points in 1..dealer_bankroll, or 0 when not requesting.
## A bot that would challenge skips the offer. A bot that would fold asks for a
## deal when the dealer can pay and its profile is willing; if rejected (or if
## it declines to ask), challenge_if_skipped is false and it folds.
static func decide_offer(hand: Array, own_bankroll: int, dealer_bankroll: int, profile: String, rng: RandomNumberGenerator) -> Dictionary:
	var no_offer: Dictionary = {"request": false, "amount": 0, "challenge_if_skipped": false}
	if not _is_valid_hand(hand) or own_bankroll <= 0:
		return no_offer

	var resolved: String = _resolve_profile(profile)
	if decide_challenge(hand, resolved, rng):
		return {"request": false, "amount": 0, "challenge_if_skipped": true}

	# The bot would fold this hand. Sell the fold if the dealer has points to pay with.
	if dealer_bankroll <= 0 or not _chance(rng, float(OFFER_ASK_CHANCE[resolved])):
		return no_offer

	var ev: float = _challenge_ev(hand)
	var threshold: float = float(CHALLENGE_EV_THRESHOLD[resolved])
	# weakness: 0.0 right at the profile's folding line, 1.0 for the worst possible EV (-0.5).
	var weakness: float = clampf((threshold - ev) / (threshold + 0.5), 0.0, 1.0)
	var fraction: float = float(OFFER_BASE_FRACTION[resolved]) + float(OFFER_WEAKNESS_FRACTION[resolved]) * weakness
	fraction *= 1.0 + _jitter(rng, OFFER_FRACTION_JITTER)
	var amount: int = clampi(int(round(fraction * float(dealer_bankroll))), 1, dealer_bankroll)
	return {"request": true, "amount": amount, "challenge_if_skipped": false}


## Offerer's decision after the dealer refused its request.
## Returns {"request": bool, "amount": int, "challenge": bool}.
## `requests_left` is how many of the round's 3 requests are still unused.
## A bot that would challenge refuses to bargain and challenges instead. A bot
## that would fold makes a new, lower request while requests remain and its
## profile is willing; otherwise it folds.
static func decide_reoffer(hand: Array, dealer_bankroll: int, last_amount: int, profile: String, rng: RandomNumberGenerator, requests_left: int) -> Dictionary:
	var resolved: String = _resolve_profile(profile)
	if decide_challenge(hand, resolved, rng):
		return {"request": false, "amount": 0, "challenge": true}
	if requests_left <= 0 or dealer_bankroll <= 0 or last_amount <= 0 or not _is_valid_hand(hand):
		return {"request": false, "amount": 0, "challenge": false}
	if not _chance(rng, float(REOFFER_CHANCE[resolved])):
		return {"request": false, "amount": 0, "challenge": false}
	var fraction: float = REOFFER_CUT * (1.0 + _jitter(rng, OFFER_FRACTION_JITTER))
	var cap: int = mini(last_amount, dealer_bankroll)
	var amount: int = clampi(int(round(float(last_amount) * fraction)), 1, maxi(1, cap))
	return {"request": true, "amount": amount, "challenge": false}


## Dealer answers an offer: true = accept and pay, false = refuse.
## Never accepts non-positive or unaffordable offers. Acceptance limit is
## dealer_bankroll * (0.03 + 0.30 * risk) * profile multiplier, where risk is
## how often the dealer's own hand loses to a random hand.
@warning_ignore("unused_parameter")
static func decide_offer_response(dealer_hand: Array, dealer_bankroll: int, offer_amount: int, profile: String, rng: RandomNumberGenerator) -> bool:
	if dealer_bankroll <= 0 or offer_amount <= 0 or offer_amount > dealer_bankroll:
		return false
	if not _is_valid_hand(dealer_hand):
		return false

	var resolved: String = _resolve_profile(profile)
	var equity: Dictionary = hand_equity(dealer_hand)
	var risk: float = float(equity["lose"])
	var limit_fraction: float = (OFFER_RESPONSE_BASE_FRACTION + OFFER_RESPONSE_RISK_FRACTION * risk) * float(OFFER_RESPONSE_PROFILE_MULT[resolved])
	var accept_limit: float = float(dealer_bankroll) * limit_fraction
	return float(offer_amount) <= accept_limit


## Challenger decides whether to challenge the dealer (true) or fold (false).
static func decide_challenge(hand: Array, profile: String, rng: RandomNumberGenerator) -> bool:
	if not _is_valid_hand(hand):
		return false

	var resolved: String = _resolve_profile(profile)
	var threshold: float = float(CHALLENGE_EV_THRESHOLD[resolved])
	return _challenge_ev(hand) + _jitter(rng, CHALLENGE_JITTER) > threshold


# --- Internal helpers -------------------------------------------------------

static func _resolve_profile(profile: String) -> String:
	match profile:
		PROFILE_CAUTIOUS, PROFILE_BOLD, PROFILE_DEAL:
			return profile
		_:
			return PROFILE_BOLD


## Ranks are integers 0..4 (10, Joker, Queen, King, Ace) and a hand has four cards.
static func _is_valid_hand(hand: Array) -> bool:
	if hand.size() != GameRules.CARDS_PER_HAND:
		return false
	for card in hand:
		if typeof(card) != TYPE_INT:
			return false
		var rank: int = int(card)
		if rank < 0 or rank >= GameRules.RANK_NAMES.size():
			return false
	return true


static func _hand_key(hand: Array) -> String:
	var sorted_hand: Array[int] = []
	for card in hand:
		sorted_hand.append(int(card))
	sorted_hand.sort()
	return str(sorted_hand)


## The 16 remaining cards: four copies of each rank minus the cards in `hand`.
static func _unseen_cards(hand: Array) -> Array[int]:
	var owned: Dictionary = {}
	for card in hand:
		var rank: int = int(card)
		owned[rank] = int(owned.get(rank, 0)) + 1

	var unseen: Array[int] = []
	for rank in range(GameRules.RANK_NAMES.size()):
		var remaining: int = GameRules.COPIES_PER_RANK - int(owned.get(rank, 0))
		for _copy in range(remaining):
			unseen.append(rank)
	return unseen


## Equity score: probability of winning plus half the probability of tying.
static func _equity_score(hand: Array) -> float:
	var equity: Dictionary = hand_equity(hand)
	return float(equity["win"]) + 0.5 * float(equity["tie"])


## Challenge expected value in units of own bankroll: win*1.0 - lose*0.5.
static func _challenge_ev(hand: Array) -> float:
	var equity: Dictionary = hand_equity(hand)
	return float(equity["win"]) - 0.5 * float(equity["lose"])


## Uniform random float in [0, 1); 0.5 (neutral) when no RNG was supplied.
static func _randf(rng: RandomNumberGenerator) -> float:
	if rng == null:
		return 0.5
	return rng.randf()


## Symmetric random jitter in [-amount, amount); 0.0 when no RNG was supplied.
static func _jitter(rng: RandomNumberGenerator, amount: float) -> float:
	return (_randf(rng) - 0.5) * 2.0 * amount


## True with the given probability. Deterministic when no RNG was supplied.
static func _chance(rng: RandomNumberGenerator, probability: float) -> bool:
	if probability <= 0.0:
		return false
	if probability >= 1.0:
		return true
	if rng == null:
		return probability >= 0.5
	return rng.randf() < probability
