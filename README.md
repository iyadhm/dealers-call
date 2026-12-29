# Dealer's Call

A seated first-person, low-poly/pixel-3D card bluffing game for one human player and 2–4 bots.
Built in Godot 4.8 (GL Compatibility). The approved design is in [`GAME_DESIGN.md`](GAME_DESIGN.md).

## Run

- **Editor:** open the project in Godot 4.8 and press `F5` (main scene: `res://main.tscn`).
- **Command line:**
  ```
  Godot_v4.8-stable_win64_console.exe --path "C:\Users\Administrator\Documents\dealer's-call"
  ```

## How to play

- Every seat starts with **$100,000**. First to hold **$10,000,000 or more and win a round** wins the match.
- The dealer **Doubles** (risking a later halving, once per round) or goes **Out** and passes the dealer role
  to the nearest clockwise volunteer.
- Each other player may **Request Deal** (ask the dealer to pay them to fold), **Challenge**, or **Fold**.
  Accepted offers are paid immediately; refused offers go to a Challenge/Fold decision.
- Showdown reveals the dealer and all challengers at once. Winners double, losers halve, and a losing dealer
  halves once. A pure tie changes nothing and awards no round win. The strongest winning challenger becomes
  the next dealer.

## Controls

| Input | Action |
| --- | --- |
| Mouse | Click HUD buttons (the game starts with a free, visible cursor) |
| `Esc` | Grab the mouse for look mode / free the cursor again / close the menu |
| Mouse (look mode) | Look around from your seat |
| Hold Right Mouse (look mode) | Lean in over the table |
| `D` / `O` | Double / Out (as dealer) |
| `T` / `F` | Take Dealer / Fold (during takeover) |
| `A` | Request Deal (uses the offer amount shown) |
| `C` / `F` | Challenge / Fold |
| `Y` / `N` | Accept / Refuse a bot's offer (as dealer) |
| `Enter` | Next Round / New Match |

The game starts with a free cursor, so the **Menu** button and the action buttons work at once (also when the
window opens unfocused from the editor). Press `Esc` to capture the mouse and look around; `Esc` again frees it.
The Menu offers 3–5 seat new matches, mouse sensitivity, volume and mute, invert-Y, and reduced camera motion.
Settings persist in `user://dealers_call_settings.cfg`.

### Pixel look (always on)

The room and table props render inside a fixed low-resolution SubViewport (1/3 size: 426×240) and are upscaled
with nearest filtering, with MSAA off and nearest-filtered textures. This chunky pixelated look is part of the
game's identity and has no clean-3D toggle. Cards render in a second, native-resolution pass drawn on top of the
room (transparent background, own camera that mirrors the seat/showdown camera, unshaded materials), so card
ranks and suits stay crisp and readable. The HUD stays at native resolution with bitmap pixel fonts.

In the top-down showdown view the dealer mat sits at the top, all challenger mats share one row below it, the
Table Talk log hides and the scorecard moves into a narrow right-hand column so nothing covers a mat.

## Visual assets (CC0, Kenney)

- `assets/furniture/` — 45 models from **Kenney Furniture Kit 2.0** (CC0): bookcases, sofas, armchairs, rugs,
  lamps, plants, desks, radio, teddy bear, chairs, coat racks. Tinted in `room.gd` to fit the warm observatory palette.
- `assets/cards/` — **Kenney Playing Cards Pack** (CC0) card art, cropped to the 42×60 card rectangle: 10/Q/K/A in
  four suits plus black/red Joker and the card back. Each of the four copies of a rank shows a different suit.
- `assets/ui/` — generated bitmap pixel fonts (`pixel_font_small.fnt`, `pixel_font_big.fnt`) used by the HUD.
- Licence files are stored next to the assets (`*_LICENSE.txt`).

Opponents are four distinct low-poly characters built in `room.gd`: Marlow (rust waistcoat, flat cap, moustache),
Juniper (gold shawl, bun, round glasses), Sable (hooded indigo cloak, glowing eyes) and Pike (broad, bald, big beard).

## Backup before the visual overhaul

A complete verified copy of the pre-overhaul project is at
`C:\Users\Administrator\Documents\dealer-call-backup-pre-visual-overhaul-2026-12-28`.
Keep it untouched to compare or to reverse the visual changes.

## Project layout

| File | Role |
| --- | --- |
| `game_rules.gd` | Pure rules: deal, hand evaluation, tie-breaking, bankroll math (`GameRules`). |
| `game_controller.gd` | Authoritative match state machine and all player/bot actions (`GameController`). |
| `bot_brain.gd` | Equity-based bot decisions for cautious / deal / bold profiles (`BotBrain`). |
| `first_person_view.gd` | Seated camera, mouse look, cursor toggle, lean, top-down showdown pan. |
| `audio.gd` | Procedurally synthesized sound cues. |
| `deck_3d.gd` | Table deck stack prop and riffle-shuffle animation. |
| `main.gd` / `main.tscn` | Scene wiring, fixed pixel SubViewport, deal/showdown choreography, bot pacing. |
| `hud.gd` | Pixel-art HUD, floating seat/showdown plates, presets, scorecard, menu/help. |
| `room.gd` / `Room.tscn` | Observatory card room, Kenney furniture, lighting, table, seats, characters. |
| `card_3d.gd` / `Card3D.tscn` | Textured card prop (Kenney art, suit variants) and flip reveal. |
| `assets/` | Card art, furniture models, pixel fonts and licence files. |
| `legacy/` | Archived earlier prototype (`game.gd`); superseded and unused. |

## Tests

All tests are headless Godot scripts in `tests/`:

```
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_controller.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_bot_brain.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_audio_view.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_scene.gd
```

`tests/playtest_ui.gd` is a windowed real-input playtester: it drives the game with real mouse clicks and key
presses through the Menu, every action button, the offer price box, the seat popup and the showdown layouts.

```
Godot_v4.8-stable_win64_console.exe --path . --script res://tests/playtest_ui.gd
```

`tests/capture_frames.gd` is an optional windowed utility that saves layout screenshots to `user://screenshots`.
