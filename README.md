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
| Mouse | Look around from your seat |
| Hold Right Mouse | Lean in over the table |
| `Esc` | Toggle mouse look / free cursor (for clicking buttons & Menu) |
| `D` / `O` | Double / Out (as dealer) |
| `T` / `F` | Take Dealer / Fold (during takeover) |
| `A` | Request Deal (uses the offer amount shown) |
| `C` / `F` | Challenge / Fold |
| `Y` / `N` | Accept / Refuse a bot's offer (as dealer) |
| `Enter` | Next Round / New Match |

The **Menu** button (or `Esc` to free the cursor) offers 3–5 seat new matches, mouse sensitivity, volume and
mute, 3D pixelation (off / 2× / 3×), invert-Y, and reduced camera motion. Settings persist in
`user://dealers_call_settings.cfg`.

## Project layout

| File | Role |
| --- | --- |
| `game_rules.gd` | Pure rules: deal, hand evaluation, tie-breaking, bankroll math (`GameRules`). |
| `game_controller.gd` | Authoritative match state machine and all player/bot actions (`GameController`). |
| `bot_brain.gd` | Equity-based bot decisions for cautious / deal / bold profiles (`BotBrain`). |
| `first_person_view.gd` | Seated camera, mouse look, cursor toggle, lean, top-down showdown pan. |
| `audio.gd` | Procedurally synthesized sound cues. |
| `deck_3d.gd` | Table deck stack prop and riffle-shuffle animation. |
| `main.gd` / `main.tscn` | Scene wiring, pixel SubViewport, deal/showdown choreography, bot pacing. |
| `hud.gd` | Native-resolution HUD, floating seat/showdown plates, presets, scorecard, menu/help. |
| `room.gd` / `Room.tscn` | Procedural observatory card room, table, chip stacks, seats, bots. |
| `card_3d.gd` / `Card3D.tscn` | Card prop with rank symbols, corner indices, and flip reveal. |
| `legacy/` | Archived earlier prototype (`game.gd`); superseded and unused. |

## Tests

All tests are headless Godot scripts in `tests/`:

```
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_controller.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_bot_brain.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_audio_view.gd
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_scene.gd
```

`tests/capture_frames.gd` is an optional windowed utility that saves layout screenshots to `user://screenshots`.
