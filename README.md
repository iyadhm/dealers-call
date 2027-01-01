# Dealer's Call

A seated first-person, low-poly/pixel-3D card bluffing game for one human player and 2–4 bots, plus free online rooms for 2–5 real players (empty seats are bots).
Built in Godot 4.8 (GL Compatibility). The approved design is in [`GAME_DESIGN.md`](GAME_DESIGN.md).

## Run

- **Editor:** open the project in Godot 4.8 and press `F5` (main scene: `res://main.tscn`).
- **Command line:**
  ```
  Godot_v4.8-stable_win64_console.exe --path "C:\Users\Administrator\Documents\dealer's-call"
  ```
- **Web build:** the `Web` export preset writes `build/web/` (HTML, JS, WASM, PCK). Serve that folder from any
  static host, such as GitHub Pages.

## Main menu and profile

The game opens on the main menu (over the dimmed 3D scene). The big **DEALER'S CALL** title sits on a left-hand
panel; on the right the chosen character stands in the 3D world and turns to face you. Pick **your name** (up to 14
characters), **your character** from five character cards (each has a small pixel face portrait and a one-line
blurb; Nour, Ziad and Youssef are off the menu for now), then use **Match setup** to pick a **location**, the **winning prize** ($1,000,000 / $5,000,000 /
$10,000,000 / $25,000,000 / $100,000,000; default $10,000,000) and the **table size** (3–5 players) and press **Play**.
The winning prize is the bankroll a round winner needs to take the match. It is saved in the settings file and
kept across rematches.
Your character sets your color on the HUD seat plates and chip stack; the other players use the other characters,
so a match has a different line-up of opponents each time. **How to Play** opens a separate page with four short
steps, the hand order and the card order. **Options** opens the settings panel. **Play Online** opens the online lobby to create or join a room with a code.

### Locations (map picker)

- **A3det GAD** (default; map id `terrace`) — a daytime university courtyard built in `terrace.gd`: green artificial turf,
  black round cafe tables with black slat chairs, the black container **BAR** coffee kiosk with staff, the big
  beige concrete gate portal, palms and bushy trees, the white-and-grey fence wall with a white double gate and
  gold emblem, the white **GIU** sign with a red swoosh, a red food truck, patio umbrellas, trash bins, distant
  campus buildings and a glass tower. Background students stand in line at the kiosk, chat by the fence, walk
  and sit at tables as quiet props. Its ambience is a busy campus (chatter, cup clinks, birds, breeze).
- **Home** (map id `observatory`) — the original after-hours card room (`room.gd`) with its clock-tick room ambience.

Choosing a location in the main menu swaps the 3D scene behind the menu at once. `terrace.gd` extends
`room.gd`, so both maps share the same table height, card areas, seat markers and character builders.

The in-game **Menu** button (and `Esc` when no menu is open) has the same settings plus Start New Match and
Main Menu. Name, character, settings and room sound level persist in `user://dealers_call_settings.cfg`.

## How to play

- Every seat starts with **$100,000**. First to hold the **winning prize or more (default $10,000,000) and win a round** wins the match.
- The dealer **Doubles** (risking a later halving, once per round) or goes **Out** and passes the dealer role
  to the nearest clockwise volunteer.
- Each other player may **Request Deal** (ask the dealer to pay them to fold), **Challenge**, or **Fold**.
  Accepted offers are paid immediately. After a refusal the offerer may change the price and ask again,
  up to **3 requests per round** (human and bots alike). After the third request is refused, that player
  must Challenge or Fold.
- Showdown reveals the dealer and all challengers at once. Winners double, losers halve, and a losing dealer
  halves once. A pure tie changes nothing and awards no round win. The strongest winning challenger becomes
  the next dealer.

## Online play (free)

Press **Play Online** on the main menu.

- **Create Room** opens a room and shows a 5-letter room code. Share the code with your friends.
- Friends type the code and press **Join Room**. Everyone sees the player list in the lobby.
- The host presses **Start Match**. The table size chosen in the main menu is the seat count. Friends take the
  first seats and any empty seats are bots.

How it works, at no cost:

- **GitHub Pages** only serves the game files (HTML, JS, WASM, PCK). It is static hosting, so it cannot run a
  game server. It only gives each player the same game in the browser.
- **Supabase Realtime** (free tier) relays the small messages between the browsers. The room code is the
  channel name.
- **Host-authoritative:** the host's browser runs the rules in `game_controller.gd` and sends each player a
  private snapshot after every change. A player only sees their own hand; other hands stay face down until the
  showdown.
- If a player drops, a bot takes that seat. If the same player comes back (same browser tab, same room code,
  host still in the room), they get the seat back.
- The relay address and public key are in `net/supabase_relay.gd`. A free Supabase project pauses after one
  week without use; restore it in the Supabase dashboard if rooms stop connecting.

## Controls

Input | Action |
--- | --- |
Mouse | Click HUD buttons (the game starts with a free, visible cursor) |
`Esc` | Grab the mouse for look mode / free the cursor again / close the menu |
Mouse (look mode) | Look around from your seat (up to 55° to each side, not behind) |
Hold Right Mouse (look mode) | Lean in over the table |
One-finger drag on the game view (phone) | Look around from your seat (same limit) |
Tap `Chat` | Open a small chat box; your message shows in a bubble under the top bar, other players' messages show above their heads |
`D` / `O` | Double / Out (as dealer) |
`T` / `F` | Take Dealer / Fold (during takeover) |
`A` | Request Deal (uses the offer amount shown) |
`C` / `F` | Challenge / Fold |
`Y` / `N` | Accept / Refuse a bot's offer (as dealer) |
`Enter` | Next Round / Play Again (New Match) |

The game starts with a free cursor, so the **Menu** button and the action buttons work at once (also when the
window opens unfocused from the editor). Press `Esc` to capture the mouse and look around; `Esc` again frees it.
The Menu offers 3–5 seat new matches, mouse sensitivity, sound volume and mute, room sound (ambience + music),
**Graphics quality** (Auto / Low / High), **HUD size** (100% / 125% / 150%), invert-Y, reduced camera motion,
How to Play, Close Menu and Main Menu. Settings persist in `user://dealers_call_settings.cfg`.

**Phones and quality.** On a touch browser the HUD starts at 125%, the Esc hints become `DRAG TO LOOK`, and in
portrait a `TURN YOUR PHONE SIDEWAYS` screen shows. The top bar fits small screens: it hides the look hint
first, then moves the step tracker to its own line, then drops the dealer label. **Auto** picks Low for weak phones (2 GB memory or 2 cores or
less) and High for the rest; you can force Low or High in the Menu. Low turns off shadows and the observatory
decorative lamps, hides the background crowd, stops idle motion and caps at 30 frames per second. High keeps
shadows, all lamps and 60 frames per second. The web build draws at window size, not at the phone pixel density
(`allow_hidpi=false`), and static room boxes are merged into one mesh per color: A3det GAD goes from about
2,500 mesh parts to about 540, Home from about 550 to about 300.

**Dealer timeout.** If the human dealer does not answer for 6 minutes (the dealer choice, or the reply to a deal
request), the game acts for the dealer: the dealer goes out, or the request is refused. Then the round moves on.
In online play only the host runs this timer.

**Chat.** The `Chat` button in the top bar opens a small text box (40 characters, one message every 2 seconds).
The message shows for 4 seconds in a bubble above the other players' heads; your own message shows under the top
bar. In online play the host checks the text and shares it with all players, so each bubble lands on the right seat.
Chat uses the public room channel: anyone with the room code can read it. No chat is kept after it disappears.

### HUD readability

- **Top bar:** round, dealer and a four-step tracker (`DEAL > DEALER > DEALS > SHOWDOWN`); the current step is gold.
  There is no game title in the bar, so the row has room. A **Log** button opens the table history on demand.
- **Seat plates:** name (with a `(YOU)` mark), money, and one short tag: `DEALER`, `YOUR TURN`, `TURN`, `FOLDED` or
  `OUT`. The seat that must act gets a thick border in its color; this round's money change shows on the right.
- **Action panel:** one plain question line above the buttons (for example, who asked for what and how many requests
  they have left), your hand summary, and only the legal choices. Buttons use one color per meaning: green = make or
  take a deal, gold = main turn action, red = fold or go Out, grey = refuse.
- **Table history:** the large always-on log is gone. **Log** opens the last 10 events; it closes with the same
  button and hides during the showdown.
- **Result panel:** a headline sentence plus a small table (name + `WIN` / `LOSE` / `TIE` badge, hand name, money
  change), so results read at a glance. Badges always use the word and the color.
- **Win screen:** when a seat takes the match, a full-screen panel shows `YOU WIN!` or `<NAME> WINS!`, the prize
  amount, the winner's final bankroll and the table standings (money from high to low, winner marked `WINNER`),
  with **Play Again** and **Main Menu** buttons.
- **How to Play:** a separate page with four short steps, hand order and card order, opened from the main menu or
  the in-game menu.

### Sound and camera feel

- **Room sound:** a soft looping room bed (clock tick-tock, low lamp hum) and a quiet music loop, both synthesized
  in `audio.gd`. The Room sound slider controls this layer separately from the sound effects; Mute silences all.
- **Speaker turn:** while a bot is deciding, the view eases slightly (up to about 24°) toward that seat. Your own
  look direction is not changed. Reduced camera motion turns the turn off.
- **Match point:** when any active seat is one win (a double) away from the winning prize, a gold MATCH POINT line
  under the status text names that seat.

### Pixel look (always on)

The room and table props render inside a fixed low-resolution SubViewport (1/3 size: 426×240) and are upscaled
with nearest filtering, with MSAA off and nearest-filtered textures. This chunky pixelated look is part of the
game's identity and has no clean-3D toggle. Cards render in a second, native-resolution pass drawn on top of the
room (transparent background, own camera that mirrors the seat/showdown camera, unshaded materials), so card
ranks and suits stay crisp and readable. The HUD stays at native resolution with bitmap pixel fonts.

In the top-down showdown view the dealer mat sits at the top, all challenger mats share one row below it, the
Table Talk log hides and the result table moves into a narrow right-hand column so nothing covers a mat.

## Visual assets (CC0, Kenney)

- `assets/furniture/` — 45 models from **Kenney Furniture Kit 2.0** (CC0): bookcases, sofas, armchairs, rugs,
  lamps, plants, desks, radio, teddy bear, chairs, coat racks. Tinted in `room.gd` to fit the warm observatory palette.
- `assets/cards/` — **Kenney Playing Cards Pack** (CC0) card art, cropped to the 42×60 card rectangle: 10/Q/K/A in
  four suits plus black/red Joker and the card back. Each of the four copies of a rank shows a different suit.
- `assets/ui/` — generated bitmap pixel fonts (`pixel_font_small.fnt`, `pixel_font_big.fnt`) used by the HUD.
- Licence files are stored next to the assets (`*_LICENSE.txt`).

There are eight casual table characters, all friends at the same campus. Their names, bot styles, colors and portrait
**Abdeen** (the smallest figure at the table; jacket over a hoodie, hood up, long hair swept forward, light goatee,
cautious), **Iyad** (bigger build, tanned, tiny curls at the temples; green jacket with the hood up, dark green hoodie
under it, a black cap worn under the hood with only the brim showing, black pants, deal), **Malek** (dark skin, blue
hoodie, short hair, long face, bold; the default pick), **Karim** (dark skin, very dark blue pullover, clean fade,
black pants, bold), **Nour** (dark skin, curly puff, gold hoops, mustard cardigan, bold), **Farida** (fair skin, long
dark hair, cream hoodie, cautious), **Ziad** (backward cap, open checkered shirt, deal) and **Youssef** (glasses,
grey crewneck, cautious). Nour, Ziad and Youssef are off the menu picker for now but still exist as bots.

## Backup before the visual overhaul

A complete verified copy of the pre-overhaul project is at
`C:\Users\Administrator\Documents\dealer-call-backup-pre-visual-overhaul-2026-12-28`.
Keep it untouched to compare or to reverse the visual changes.

## Project layout

File | Role |
--- | --- |
`game_rules.gd` | Pure rules: deal, hand evaluation, tie-breaking, bankroll math (`GameRules`). |
`game_controller.gd` | Authoritative match state machine and all player/bot actions (`GameController`). |
`bot_brain.gd` | Equity-based bot decisions for cautious / deal / bold profiles (`BotBrain`). |
`first_person_view.gd` | Seated camera, mouse look, cursor toggle, lean, top-down showdown pan. |
`audio.gd` | Procedurally synthesized sound cues. |
`deck_3d.gd` | Table deck stack prop and riffle-shuffle animation. |
`main.gd` / `main.tscn` | Scene wiring, fixed pixel SubViewport, deal/showdown choreography, bot pacing. |
`hud.gd` | Pixel-art HUD: top bar with step tracker, seat plates, Log panel, action prompt and buttons, result table, win screen, winning prize picker, character cards with pixel portraits, How to Play page, menu/settings (including HUD size). |
`room.gd` / `Room.tscn` | Home (night card room), Kenney furniture, lighting, table, seats, characters, preview character helper. |
`terrace.gd` | A3det GAD map (extends `room.gd`): turf, kiosk, gate, fence, palms, signs, props and background students. |
`card_3d.gd` / `Card3D.tscn` | Textured card prop (Kenney art, suit variants) and flip reveal. |
`assets/` | Card art, furniture models, pixel fonts and licence files. |
`net/online_session.gd` | Online room session: lobby, host snapshots, client actions, drop/rejoin (`OnlineSession`). |
`net/relay.gd`, `net/supabase_relay.gd`, `net/memory_relay.gd` | Relay interface, Supabase Realtime WebSocket relay, in-memory relay for tests. |
`legacy/` | Archived earlier prototype (`game.gd`); superseded and unused. |

## Tests

All tests are headless Godot scripts in `tests/`:

```
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_controller.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_bot_brain.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_audio_view.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_scene.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_online.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_online_scene.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_new_features.gd
```

Add `-- --live` to `test_online.gd` to also check the real Supabase Realtime connection with a host and a guest
session.

`tests/playtest_ui.gd` is a windowed real-input playtester: it drives the game with real mouse clicks and key
presses through the Menu, every action button, the offer price box, the seat popup and the showdown layouts.

```
Godot_v4.8-stable_win64_console.exe --path . --script res://tests/playtest_ui.gd
```

`tests/capture_frames.gd` is an optional windowed utility that saves layout screenshots to `user://screenshots`.
