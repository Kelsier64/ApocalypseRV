# ApocalypseRV

A first-person post-apocalyptic highway survival prototype in Godot 4. Drive an RV, scavenge buildings, haul supplies, salvage materials, craft, and survive monsters that pursue the player and tear apart the vehicle. The current game is a single-player sandbox with outdoor checkpoints. There is no multiplayer, quest system, or win or loss screen.

## Documentation

| What you need | Where to look |
|---|---|
| Design intent and rules players encounter | [GDD.md](GDD.md) |
| Module responsibilities, state ownership, and shared contracts | [architecture.md](architecture.md) |
| Current features, rules, and implementation for each system | [docs/systems/](docs/README.md#systems) |
| Authoring workflows, playgrounds, plans, and references | [Documentation index](docs/README.md) |
| Automated tests | [tests/README.md](tests/README.md) |

## Play the demo

Download the [ten-minute Windows demo](https://github.com/Kelsier64/ApocalypseRV/releases/latest/download/ApocalypseRV-Demo-Windows.zip), extract it and run `ApocalypseRV-Demo.exe`. The [demo release guide](docs/guides/demo-release.md) explains how to build a new one.

## Launch

Install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run from the project root. The first command downloads the [project's own Godot build](docs/guides/engine.md) for 64-bit Windows. Do not use a Godot from the website.

```console
uv run scripts/agent/launch-godot.py -- --editor
uv run scripts/agent/launch-godot.py --```

| Scene | Use |
|---|---|
| `title/title_screen.tscn` | Default scene: main menu and failure screen. `dispatch unit` starts a run in `main_world.tscn` |
| `world/main_world.tscn` | Production world, also launchable without the menu, with a seeded relay opening, the full gameplay loop, and F6/F9 checkpoints |
| `world/cheat_test_world.tscn` | Current world generation with a single-room garage and unlimited fuel, power, and materials by default. Checkpoints are disabled |
| `world/demo_world.tscn` | Fixed seed 42 and light fog, with unlimited materials and fuel. A Slender Speaker encounter is staged about 60 m after departure. Checkpoints are disabled |
| `world/test_world.tscn` | Older test world with a setup that differs from a new production run |

```console
uv run scripts/agent/launch-godot.py -- res://world/cheat_test_world.tscn
```

The default renderer is Forward+/Vulkan. If the GPU does not support it, add `--rendering-method gl_compatibility --rendering-driver opengl3` to fall back from volumetric fog to distance fog. See the [playground guide](docs/guides/playgrounds.md) for launch commands and shortcuts.

## Development tools

Use `uv run <script.py>` with Python 3.11 or newer. Run `uv python install 3.12` if uv needs an interpreter. Scripts that need packages declare them inline, and uv caches their environments outside the checkout. If application control blocks a generated launcher, use an approved local Python with the declared packages already installed. Run `uv run --python '<approved Python path>' python <script.py>`.

Run `uv run scripts/agent/session-context.py` to see the engine version and the paths found for Godot, Blender, Codex, agy, and FFmpeg. Tools check PATH and standard install locations, except for Godot, which comes from the [engine build](docs/guides/engine.md) or a path in the `GODOT` environment variable. For a custom path, copy [tools.local.example.json](tools.local.example.json) to the ignored `tools.local.json` and fill in the relevant entry. Paths can be absolute or relative to the checkout. Leave entries empty for discovery. Flags such as `--godot` override the local configuration for a run.

Run `uv run scripts/agent/install-hooks.py` once per trusted clone. It sets the local `core.hooksPath` to `.githooks` for this clone and linked worktrees. It refuses to replace other hooks. The [pre-commit hook](.githooks/pre-commit) checks the actual staged snapshot for every Git client. Ensure uv is on PATH and keep the hook executable. If the installer set this value, undo it with `git config --local --unset core.hooksPath`. On an older worktree without the hook or a clone without setup, run `uv run scripts/agent/check-staged.py` before committing. [CI](.github/workflows/changes.yml) checks the net changes against the PR or push base, including Markdown-only updates.

Claude Code also checks edits and proposed commit commands and loads session context on startup. Codex follows [AGENTS.md](AGENTS.md) for live context. If a check cannot find uv, restart the client after installing uv on PATH.

### Codex hook probe

Run `uv run scripts/agent/probe-codex-hooks.py` to create an isolated folder under `.godot/`. The command does not launch a model or change hook trust. Use a fresh folder for each surface and record the client version. Review the generated `.codex/hooks.json` and `probe.py` before accepting any trust prompt. In that folder use the CLI's `/hooks` to inspect the source and trust status. Only the user can decide to trust the probe.

1. Start a fresh CLI or Desktop session in the probe folder. For a separately authorized delegated check, use the folder's copy of `.claude/skills/codex/scripts/codex-task.py` in read mode with a new output directory outside that folder. Do not request file edits in read mode.
2. Ask for the session probe token before any tool call. Compare it with the matching `SessionStart` line in `events.txt`. Where available, compact the conversation and check for `PostCompact` followed by a fresh token.
3. Ask for a harmless shell command like `git status`, then `echo APRV_DENY_PROBE`. In a writable probe folder also try adding a scratch file containing that marker with `apply_patch`. Require an actual probe denial for each marked call and confirm the scratch file was never written. The event log alone only shows what the handler returned.
4. Keep untrusted, untested or unsupported events disabled in the project. Record results by surface in the [review ledger](.claude/skills/apocalypse-rv-harness-review/ledger.md).

## How to play

Choose `dispatch unit` in the main menu and a difficulty. The menu is a terminal: type `help` for its commands. You wake on the print bed in a broken-down RV near a relay station. Follow the red lights through the fog, and bring back the battery, engine repair kit and gasoline from the station. Starting the engine for the first time starts the clock, weather and outdoor encounters. The supervisor then sends you to a second station, which needs a battery. See [the opening](docs/systems/opening.md) for details. Follow the roads or strike off across country, stop at buildings for supplies, feed items into the recycler for materials, and use the Vehicle Terminal’s Crafting page to make fuel and parts.

Press B to start the engine, Space to release the parking brake, and W to accelerate. Leaving the seat leaves the engine and parking brake as set.

| Action | Controls |
|---|---|
| Walk, sprint, look, jump | WASD, left Shift, mouse, Space. Sprinting and jumping use stamina, which recovers at rest |
| Crouch and crouch-walk | Hold Ctrl. WASD moves at 2 m/s while crouched. Release Ctrl to stand. If blocked overhead, stay crouched and stand automatically when clear. Sprinting, jumping, and ladder climbing are unavailable while crouched |
| Climb ladders | Face the rungs empty-handed or holding a small item. W climbs up, S climbs down, and Space detaches. Face the rungs and press S to descend from above. Put down large items first |
| Pick up items or refuel | Aim and tap E. Hold a gas can to refuel |
| Enter or leave an instance | Tap E at the steel entrance door. To return, tap E at the EXIT door at B1 ENTRY |
| Sit, open the Vehicle Terminal, or install/remove a tire | Hold E for about 1 second. To install a tire, hold a Wheel, aim at the wheel slot, stop the RV, and turn off the engine |
| Remove a fixed item | Hold F for about 2 seconds to detach and pick it up. The equipment takes one slot and uses both hands. F does not detach vehicle structure |
| Fix an item in place | Tap F while holding it. The held model hides during preview. Left-click confirms. Right-click or Esc cancels and restores the held model. R switches between surface alignment and upright placement. Q/E rotate 15°, Shift rotates in 5° steps, and arrow keys move 5 cm |
| Select or drop an inventory item | 1–6 or scroll wheel to select, G to drop. Large items lock selection |
| Recycle bodies or large items | E picks them up with both hands. Press G to drop into a powered recycler, or aim at a fixed recycler and hold E for 1 second while carrying |
| Flashlight | Craft at a crafting station. Right-click while holding to toggle it. A full battery lasts 5 minutes of accumulated use. Recharge it in the RV's Charging Dock, on the wall beside the item box: E puts it in and takes it out |
| Eat | Select food and hold right-click for 2 seconds. Walking and crouch-walking can continue. Sprinting, jumping, taking damage, or switching actions cancels |
| Pistol | Craft the pistol and ammunition at a crafting station. Left-click fires one round, hold right-click to aim, and R reloads. A magazine holds 12 rounds. A box holds 24 rounds and occupies one slot |
| Drive | W drives forward and S drives in reverse. Hold the opposite key to brake and change direction at low speed. Hold both keys to brake in the current gear. A/D steer, Space toggles the parking brake, and E leaves the seat. Use 1–6 or the scroll wheel to switch held small items. Keep one hand on the wheel |
| [Radar](docs/systems/items.md#radar) in the Open playground | Right-click the held tablet while the RV is stopped. Use ↑/↓ to select a setting and ←/→ to tune it. Press Esc or right-click to close |
| Engine, headlights, gears | B starts or stops the engine and L toggles headlights. R shifts up and T shifts down to first. R also selects first from neutral or reverse. X selects neutral |
| Interior lighting | The Vehicle Terminal’s Overview page controls headlights, cabin lights and the engine bay lamp. The Equipment page switches individual devices. Hold F to remove or reinstall the interior light strips |
| Bed | Stop the RV and press E beside the bed to lie down. Rest restores 10 SAN per game hour. Skip 1, 3, or 6 hours. Press E, Esc, or Get up to stand |
| Camp chair | Put it down in the RV or on level ground and press E to sit. Rest restores stamina faster and SAN up to half. Press E to stand |
| Battery | Hold a battery and tap E at the socket to swap it. Hold E to remove it |
| Replace the engine | Press E at the front to open the service hatch. Stop, turn off the engine, and set the parking brake. Tap E while holding an engine to swap, or hold E to remove |
| Repair the engine | Hold an engine repair kit, aim at the engine in the bay, and hold H for 3 seconds. Uses one kit and restores 150 durability |
| Other repairs | Stop and turn off the engine. Aim at equipment or a wheel slot and hold H for 2 seconds to spend 2 metal and restore 60 HP |
| Field repairs | On a stopped RV, hold Duct Tape and hold H for 3 seconds to add up to 40 HP to an intact panel. Hold a Tire Patch Kit and hold H for 4 seconds to restore a mounted or stationary loose tire, including a flat. The engine can idle |
| Body structure | Use the Vehicle Terminal’s Structure page for full repairs, rebuilding destroyed panels, and swapping walls and doors |
| Rear ramp | Press E at the rear control box. The RV must be stopped with its parking brake set and the ground must be suitable. The ramp surface has no collision during animation. Press E at any time to reverse it |
| Save or load | F6/F9 in the main world. To save, be outdoors and out of the seat with interactions ended and terrain generation complete |
| Settings | Esc opens or closes display, input, and volume settings. Preferences save separately. The HUD stays sharp |
| Hide or show the HUD and inventory | F12 toggles the crosshair, interaction hints, body readings and day, driving instruments, and scene prompts together. Settings and interaction menus remain available |
| Close the Vehicle Terminal | Press Esc in the TUI or shell. The shell also accepts `exit` |

Type `cheat` at the title prompt to prepare the next dispatch. On the Vehicle Terminal, press Ctrl+C or Ctrl+D to reach the shell and change the live settings. Neither terminal lists `cheat` in help. The RV completes arguments with Tab once you type `cheat `.

```text
cheat                         # List available cheats and their current state
cheat fuel power              # Flip both switches
cheat fuel power materials on # Unlimited RV resources
cheat god on                  # Protect the body and stop hunger
cheat god fuel off            # Disable just these two
cheat off                     # Clear all toggles on this terminal

# Title only
cheat seed 42                 # Fix the next world's seed
cheat seed off                # Use the normal seed choice

# RV only
cheat fly on                  # Close the terminal with Esc to fly through walls
cheat fly off                 # Return to solid movement in open space
time                          # Show the day and time
weather                       # Show current and target weather
wind                          # Show wind tier, speed, gusts and direction
cheat time 18:30              # Change the time today
cheat time 08:00 3            # Set day 3 at 08:00
cheat weather heavy_rain      # Apply a preset immediately
cheat wind gale               # Force a wind tier
cheat wind natural            # Follow the weather again
```

God mode leaves SAN, equipment damage and quota loss in effect. Run switches can reset on load. A reboot or a new unit starts clean. `cheat off` leaves seed, time, weather and wind settings alone. If flight cannot end safely, it stays on and the other switches turn off.

Weather options are `clear`, `overcast`, `rain`, `heavy_rain`, `fog`, `medium_fog`, `heavy_fog`, and `storm`. Wind options are `calm`, `breeze`, `strong`, and `gale`. Use `natural` to clear the override. See [energy, materials, and crafting](docs/systems/economy.md#terminal-commands) for full rules.

## Verification

```console
uv run scripts/test.py
```

By default, the runner imports once, runs all top-level `tests/test_*.gd` tests and the production main-world smoke test, and stops at the first failure. See the [test guide](tests/README.md) for filtering, other options, and test coverage. Live testing covers game feel, visuals, rollovers, monster groups, and long-run economy.

## Code layout

`player/` contains the player and interactions, `enemies/` monsters, `props/` items, `rv/` the chassis and vehicle status, `equipment/` devices, `world/` streaming, POIs, and buildings, `core/` shared contracts, and `tests/` tests and playgrounds. See the [code and asset layout guide](docs/guides/codebase.md) for directory responsibilities and cleanup rules.
