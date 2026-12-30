# Dealer's Call — Game Design Blueprint

**Status:** Approved for implementation. The user approved the recommended defaults listed in Section 11.

## 1. Game promise

**Dealer's Call** is a first-person, low-poly card bluffing game for one human player and two to four bots. The player sits at a table, reads their own four-card hand, watches opponents react, and chooses whether to offer a deal, challenge, fold, double, or give up the dealer role. Every match uses fictional points.

The intended feel is **tense, readable, and a little theatrical**. The player should feel present in the room without the 3D scene making the card decisions hard to understand.

## 2. Product scope

- **First target:** Windows desktop, keyboard and mouse.
- **First mode:** One human versus 2–4 computer opponents, for 3–5 total seats.
- **Later possibility:** Online matches. The first version should keep match rules in one authoritative controller so networking can be added later, but online is not part of the first playable milestone.
- **Money:** Fictional play points only; no purchases, cash-out, or real-money play.
- **Working title:** Dealer's Call.

## 3. Art direction

### 3.1 Style

- Chunky, faceted low-poly Blender models with flat-shaded materials.
- Pixelate the 3D image with a restrained low-resolution render/upscale treatment. Keep the HUD and important card symbols crisp at native resolution.
- Compare the render/upscale treatment with pixelated textures on a normal-resolution render. Select the version that reads best from the actual seated camera.
- Use a small palette and large color areas instead of detailed realistic textures.
- Keep the interface sharper than the 3D scene, so pixelation never makes choices or card values difficult to read.
- The look should be original. Buckshot Roulette and Megabonk are broad references for low-poly presentation only; do not reuse their characters, props, layout, or signature visual details.

### 3.2 Recommended palette

| Use | Color direction |
| --- | --- |
| Room shadows | Deep navy and blue-green |
| Table | Dark walnut edge with muted emerald playing surface |
| Main light | Warm amber over the cards |
| Cards and text | Warm cream with dark ink |
| Accent | Aged brass, used for the dealer marker and important highlights |
| Bot identity | One distinct accent color per seat |

Keep enough light on the table to read every rank. Avoid bloom, heavy fog, or shadows that hide a card.

### 3.3 Recommended setting

**Draft setting: a small card room in an old observatory.** The round room can have a few tall windows with a stylized night sky, a wall clock, a chart cabinet, and a side table. These props give the room identity while keeping the table as the focus. The observatory theme is a proposal, not locked until approved. If a different theme wins, keep the palette and table-first composition unless the new theme needs a change.

### 3.4 Camera and movement

- Seated first-person view on the near side of the table.
- Mouse look with a pitch limit and a comfortable horizontal arc wide enough to inspect side seats; no camera roll.
- The table fills the middle and lower part of the view. The dealer sits opposite the player.
- Recommended first version: remain seated during a match. Use looking and optional lean/inspect actions instead of unrestricted walking, which can pull attention away from hands and seats.
- A small center reticle appears while the mouse is captured.
- Escape toggles between looking mode and a visible cursor for UI choices.
- Keep camera sensitivity adjustable, add invert-Y, and offer a reduced-camera-motion setting.
- A separate room-exploration mode can allow walking later if it adds value.

### 3.5 Table and character presentation

- One broad, low-poly round or softly octagonal table, sized for five seats.
- Four player cards lie face-up nearest the camera. Opponent cards stay face-down until the challenge reveal.
- A physical dealer marker moves to the current dealer's place.
- Bankrolls use readable numbers plus optional stylized point tokens; never require counting tiny piles.
- Empty seats remain empty in 3- and 4-player matches.
- Bots have distinct silhouettes, accent colors, names, and small readable reactions. Start with simple placeholder figures; later give them idle, thinking, offer, challenge, fold, and result gestures.
- Player hands or sleeves are optional polish. They must not cover cards or obstruct the camera.

### 3.6 UI layout

- Compact top strip: round number, current dealer, player bankrolls, and a short status message.
- Cards are primarily shown in the 3D scene. A small hand summary can support accessibility and quick reading.
- Bottom action strip shows only actions valid in the current phase: Double / Out, Offer, Challenge, Fold, or Next Round. Keep the lower-center area clear so it does not cover the player's cards.
- Pair mouse choices with optional keyboard shortcuts. Proposed defaults: `D` Double, `O` Out, `A` Offer, `C` Challenge, `F` Fold, `Enter` confirm. Show only currently legal actions and their keys.
- Offer amount is adjustable in clear point increments and cannot exceed the dealer's available bankroll.
- A challenge reveal briefly displays all committed hands and the comparison result, then returns focus to the table.
- Never cover the dealer or the player's cards with a large permanent panel.

### 3.7 Sound and animation

**Sound:** soft room tone, distant wind or clock, card shuffle, card slide, point/token clack, dealer-marker movement, and distinct challenge/result cues. Add separate volume controls and a mute option.

**Animation:** deal cards to each seat; small bot idle gestures; turn the dealer marker; make accepted offers visibly transfer points; reveal only the dealer and committed challengers together; animate the bankroll change and result. Keep reveals short so repeated rounds stay brisk. Bots should stay neutral through hidden challenge commitment so a gesture cannot spoil their choice; react after commitment locks.

## 4. Card and hand rules

### 4.1 Deck

- 20 cards total, no suits.
- Four copies each of **10, Joker, Queen, King, Ace**.
- Deal four cards to each player. This supports five players exactly.
- Joker is an ordinary rank, not wild.
- Rank order: **Ace > King > Queen > Joker > 10**.

### 4.2 Hand order

1. Four of a kind
2. Three of a kind
3. Two pairs
4. One pair
5. High card

Tie breaks:

- Four of a kind: compare the matching rank.
- Three of a kind: compare the triple, then the remaining card.
- Two pairs: compare higher pair, lower pair, then kicker.
- One pair: compare the pair, then remaining cards from highest to lowest.
- High card: compare all cards from highest to lowest.
- If all compared ranks match, it is a tie.

## 5. Match and round structure

### 5.1 Match setup

- Select 3, 4, or 5 total seats.
- Seat one is the human; remaining seats are bots.
- Starting account: **100,000 points**.
- Win target: **10,000,000 points** and then win a round.
- Dealer is random at match start. The dealer remains dealer after a dealer round win; the winning challenger takes the role after beating the dealer.

### 5.2 Round phases

1. **Deal:** Shuffle and deal four cards to everyone. Only each player sees their own cards.
2. **Dealer choice:** Dealer doubles their account or goes Out. Out folds the dealer for this round and starts a dealer-takeover choice among the remaining players.
3. **Offers:** Each eligible player may request a point amount for folding. The dealer accepts or rejects. If accepted, the dealer pays from their current account and the player folds. If rejected, that player chooses Challenge or Fold.
4. **Challenge commitment:** Remaining non-dealers secretly commit to Challenge or Fold. The dealer cannot act on opponents' hidden cards.
5. **Showdown:** Reveal the dealer and all challengers at once. There are no decisions after reveal.
6. **Round result:** Apply bankroll outcomes, decide the next dealer and round winner, check the win target, then return and shuffle cards for the next round.

### 5.3 Dealer takeover after Out

Literal “first to say double” is hard to make fair online because reaction speed and network delay differ. Recommended digital rule: eligible remaining players choose **Take Dealer** or **Fold** during one short simultaneous choice window; if more than one chooses Take Dealer, the nearest clockwise player from the old dealer gets the role. A new dealer uses the same cards and may double if that player has not doubled this round, or go Out.

If every remaining player chooses Out/Fold and nobody takes dealer, end the round with no round winner. This prevents an endless chain of takeovers.

Each player's double is limited to once per round. A successor who has not doubled yet may double when becoming dealer. Players who go Out are folded and cannot take the dealer role again that round.

### 5.4 Offers

- Offers are processed clockwise from the dealer. Each active non-dealer may make up to **3 requests per round**.
- The offer (request) is the amount the dealer will pay that player to fold.
- Acceptance pays from the dealer's account immediately; the offerer folds.
- The dealer may reject any offer, including one they cannot afford.
- After a refusal, the offerer may change the requested amount and ask again while requests remain. After the
  third request is refused, the offerer must Challenge or Fold. Bots follow the same limit and lower their
  price when they ask again.
- The interface caps the requested amount to the dealer's current available bankroll. If more than one offer is accepted, process them clockwise and re-check available funds before each payment.

### 5.5 Challenge results

Compare each committed challenger with the current dealer's hand:

- Challenger beats dealer: challenger account doubles.
- Challenger loses: challenger account is divided by 2.
- Tie: neither account changes.
- If at least one challenger beats the dealer, the dealer account is divided by 2 once (not once per winning challenger). The strongest winning challenger becomes next dealer. If winning challenger hands tie, use clockwise seat priority.
- All challengers leave the round after the comparison.
- If nobody beats the dealer, the dealer remains dealer.
- Each comparison is against the same pre-reveal dealer hand and all choices lock before any cards flip.

### 5.6 Round winner and victory

Recommended tie rule: a pure tied showdown ends with no round winner, no bankroll changes for tied players, and the dealer keeps the role. If one or more challengers lose and nobody wins, the dealer wins the round. If everyone folds, the dealer wins the round. If any challenger beats the dealer, the strongest winning challenger wins the round. A tie among the strongest winning challengers resolves the dealer role clockwise from the old dealer; all winning challengers still receive their bankroll change.

After the round, the designated round winner wins the match if their account is at least 10,000,000 points. A pure tie does not satisfy the “win a round” condition.

### 5.7 Economy and bankroll edge cases

- Starting account and win target remain playtest defaults, not final balance values.
- Doubling creates points from nowhere by design. From 100,000, seven uncontested doubles produce 12,800,000, so 10,000,000 can be reached quickly if a player repeatedly keeps the dealer role.
- There is also a strategic issue: if the dealer doubles and then loses, halving the doubled account returns them to their pre-double amount (for example, 100,000 → 200,000 → 100,000). This makes Double much safer than Out. Keep this only if the near-free upside is intended; otherwise the challenge loss needs a different stake rule.
- Bankroll values are whole points. Offers cannot make an account negative. The bankruptcy rule still needs signoff: recommended default is that a player who reaches zero is eliminated from the match; no one can double, offer, or challenge with zero.
- Do not silently add a shared pot. Money transfers only happen through accepted offers and the stated account multipliers/divisions.

## 6. Bots

- Bots can see their own hand, public bankrolls, dealer role, and public actions. They cannot use hidden opponent cards.
- Each bot has a personality profile that changes risk and offer behavior, not the underlying rules.
- Suggested profiles: cautious, bold, and deal-focused. A 5-seat game can reuse profiles with different names and colors.
- For the first playable build, simple probability-based decisions are enough. After playtests, tune bots to make their decisions feel readable and fair.
- Bots should not reveal a challenge decision until the commitment phase ends.
- Bot difficulty and profile selection can be menu options later; not required for the first scene.
- A bot's decision uses its hand category, bankroll relative to the dealer, amount requested, and personality. Avoid perfect-information bots and avoid a gesture revealing a hidden choice.
- Bots can use seat-order timing for Take Dealer and offers; do not rely on faster reaction speed.

## 7. Blender and Godot asset workflow

1. Block out the room and table with Godot primitives first to approve framing and scale.
2. Model modular pieces in Blender in meters: table, chair, bot body/head, dealer marker, lamp, and room props. Favor clean silhouettes, applied transforms, meaningful pivots, few materials, and flat shading.
3. Keep most surfaces as flat materials. Make small palette textures only where useful (roughly 32–128 px) and set them to nearest filtering.
4. Export reusable models as **glTF/GLB** into `assets/models/`; keep editable `.blend` sources in `assets/blend/`. Generate card faces and ranks in Godot rather than baking them into Blender textures.
5. Compare two 3D render sizes (for example, 640×360 and 960×540) upscaled with nearest filtering while keeping the HUD native-resolution. Choose the strongest pixelation that still keeps card symbols and faces readable.
6. Finish one table, one chair, one bot, one card, and the dealer marker before duplicating the set or modeling the entire room.
7. Add gameplay materials, lights, and short animations in Godot. Keep Blender as the source for geometry and Godot as the source for gameplay behavior.

## 8. Technical structure in Godot

- `Main`: starts a match and connects systems.
- `GameController`: owns phases, validates actions, updates match state, and emits presentation events.
- `GameRules`: shuffling, hand evaluation, tie-breaking, and bankroll math; no visual nodes.
- `BotBrain`: evaluates a legal action using only that bot's permitted information.
- `Room`: environment, set dressing, lighting, and ambience.
- `Table`: surface, seats, card positions, and dealer marker.
- `Card3D`: card front/back, rank text, and reveal animation.
- `CharacterSeat`: reusable low-poly character and reactions.
- `FirstPersonView`: seated camera, mouse look, cursor toggle, and optional inspect/lean.
- `HUD`: current phase, bankrolls, offers, and choices.
- `Audio`: shuffle, deal, action, and result cues.

All button presses and bot choices go through `GameController`; room and UI scripts only display state. This makes rule changes testable without rebuilding the room and leaves a safe path to networking later.

## 9. Build milestones after design approval

1. **Visual target approval:** choose setting, camera, movement, pixel treatment, and UI density.
2. **Greybox review:** room, table, chairs, placeholder bots, camera, card positions; no detailed models yet.
3. **Gameplay foundation:** isolate rules/state machine and finish the complete round flow.
4. **Bots:** add the three behavior profiles and tune them through playtests.
5. **Blender asset pass:** replace approved placeholders with final models/materials.
6. **Presentation:** card, marker, and bot animations; sound; menus; accessibility controls.
7. **Online planning/implementation:** only after local game flow and hidden-hand behavior are stable.

## 10. Acceptance checklist for the first polished prototype

- A match can start with 3, 4, or 5 total players.
- The player can read their own cards; bot cards remain hidden before a committed showdown.
- The seated view shows the table, dealer, and all occupied seats without the HUD obscuring play.
- Mouse look and cursor toggle are predictable; card values stay legible with the pixel effect enabled.
- Every phase shows only legal choices and clearly explains what happened.
- Multiple challenges reveal together and resolve consistently.
- All bankroll changes and dealer changes match the written rules.
- A full match can end through the 10-million-and-round-win condition.
- Audio and camera effects can be muted or reduced.

## 11. Approved defaults

The user approved the recommended direction. These defaults are now the implementation target:

1. **Setting:** observatory card room.
2. **Movement:** seated first-person mouse-look and card inspection during matches; no free walking.
3. **Pixel treatment:** low-resolution 3D upscaled with nearest filtering, with crisp native-resolution UI. Compare two scales and choose the most readable result.
4. **Player presence:** keep the player's body invisible in the first version; cards and camera establish their seat.
5. **Double limit:** each player can double once per round. A new dealer may double if they have not already doubled in that round.
6. **Double balance:** keep the original high-chaos, created-money mechanic. A double is a relative risk: if the dealer loses after doubling, they return to their pre-double balance while challengers may gain. Accepted offers can still reduce the dealer's account.
7. **Pure tie:** no round winner; dealer keeps role; tied players' balances do not change.
8. **Multiple winning challengers:** every winner doubles, dealer halves once, strongest winning hand takes dealer; seat order breaks equal winning hands.
9. **Bot offers:** bots may request deals as well as the human. Process offers clockwise, and check available dealer balance before every payment.
10. **Zero bankroll:** player is eliminated and cannot act. If only one non-eliminated player remains, they automatically take dealer; the 10-million plus round-win target remains the normal win condition.

The room and pixel treatment should still get a visual approval at the graybox milestone. That is an art review of how the approved direction looks on screen, not a reason to resume feature coding without a plan.
