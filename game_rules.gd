extends RefCounted
class_name GameRules

## Pure rules helpers for Dealer's Call. Cards are rank-only integers:
## 0=10, 1=Joker, 2=Queen, 3=King, 4=Ace. A score is a lexicographically
## comparable integer array beginning with category strength, then tie-breakers.

const RANK_NAMES: Array[String] = ["10", "Joker", "Queen", "King", "Ace"]
const HAND_NAMES: Array[String] = ["High card", "One pair", "Two pairs", "Three of a kind", "Four of a kind"]
const COPIES_PER_RANK := 4
const CARDS_PER_HAND := 4


static func create_deck(rng: RandomNumberGenerator = null) -> Array[int]:
	var deck: Array[int] = []
	for rank in range(RANK_NAMES.size()):
		for copy in range(COPIES_PER_RANK):
			deck.append(rank)

	# Fisher-Yates shuffle, using the supplied RNG when the caller wants a seeded match.
	for i in range(deck.size() - 1, 0, -1):
		var swap_index: int = rng.randi_range(0, i) if rng != null else randi_range(0, i)
		var current: int = deck[i]
		deck[i] = deck[swap_index]
		deck[swap_index] = current
	return deck


static func evaluate_hand(cards: Array) -> Array[int]:
	var empty: Array[int] = []
	if cards.size() != CARDS_PER_HAND:
		return empty

	var counts: Dictionary = {}
	for card in cards:
		var rank := int(card)
		if rank < 0 or rank >= RANK_NAMES.size():
			return empty
		counts[rank] = int(counts.get(rank, 0)) + 1

	var ranks: Array[int] = []
	for rank in counts.keys():
		ranks.append(int(rank))
	ranks.sort()
	ranks.reverse()

	var four_rank := -1
	var three_rank := -1
	var pairs: Array[int] = []
	var singles: Array[int] = []
	for rank in ranks:
		var count: int = int(counts[rank])
		if count == 4:
			four_rank = rank
		elif count == 3:
			three_rank = rank
		elif count == 2:
			pairs.append(rank)
		else:
			singles.append(rank)

	# Build a genuinely typed Array[int] at runtime (returning array literals
	# directly yields an untyped Array that callers cannot assign to Array[int]).
	var result: Array[int] = []
	if four_rank >= 0:
		result.assign([4, four_rank])
	elif three_rank >= 0:
		result.assign([3, three_rank])
		result.append_array(singles)
	elif pairs.size() >= 2:
		result.assign([2, pairs[0], pairs[1]])
		result.append_array(singles)
	elif pairs.size() == 1:
		result.assign([1, pairs[0]])
		result.append_array(singles)
	else:
		result.assign([0])
		result.append_array(ranks)
	return result


static func compare_scores(left: Array, right: Array) -> int:
	if left.is_empty() or right.is_empty():
		return 0
	var value_count: int = maxi(left.size(), right.size())
	for i in range(value_count):
		var left_value: int = int(left[i]) if i < left.size() else -1
		var right_value: int = int(right[i]) if i < right.size() else -1
		if left_value > right_value:
			return 1
		if left_value < right_value:
			return -1
	return 0


static func compare_hands(left: Array, right: Array) -> int:
	return compare_scores(evaluate_hand(left), evaluate_hand(right))


static func hand_name(score: Array) -> String:
	if score.is_empty():
		return "Invalid hand"
	var category: int = int(score[0])
	if category < 0 or category >= HAND_NAMES.size():
		return "Invalid hand"
	return HAND_NAMES[category]


static func rank_name(rank: int) -> String:
	if rank < 0 or rank >= RANK_NAMES.size():
		return "?"
	return RANK_NAMES[rank]


static func double_bankroll(amount: int) -> int:
	return maxi(0, amount) * 2


static func halve_bankroll(amount: int) -> int:
	return maxi(0, int(maxi(0, amount) / 2.0))


## True when the seat has money but one win (a double) reaches the match target.
static func at_match_point(bankroll: int, win_target: int = 10000000) -> bool:
	return bankroll > 0 and bankroll < win_target and double_bankroll(bankroll) >= win_target


static func can_pay_offer(dealer_bankroll: int, offer_amount: int) -> bool:
	return offer_amount > 0 and dealer_bankroll >= offer_amount


static func settle_offer(dealer_bankroll: int, player_bankroll: int, offer_amount: int) -> Dictionary:
	if not can_pay_offer(dealer_bankroll, offer_amount):
		return {
			"accepted": false,
			"dealer_bankroll": dealer_bankroll,
			"player_bankroll": player_bankroll,
		}
	return {
		"accepted": true,
		"dealer_bankroll": dealer_bankroll - offer_amount,
		"player_bankroll": player_bankroll + offer_amount,
	}
