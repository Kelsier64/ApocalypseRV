---
# Generated from .claude/skills/apocalypse-rv-playgrounds/SKILL.md by `uv run scripts/agent/sync-skills.py`.
name: apocalypse-rv-playgrounds
description: Build, convert, launch, and check ApocalypseRV Godot playgrounds (tests/playgrounds/, 測試場) when the user has to play something to judge it, such as driving feel, controls, or combat pacing. Also use when capturing screenshots, video, or audio of the game for the user to review.
---

# ApocalypseRV Playgrounds

## Choose files or play

Send the user a file whenever a file can answer the question. Hand over a playground only when they need to play: driving feel, controls, combat pacing, or a route they must walk, or when they ask for one.

| To judge | Send |
|---|---|
| A look, layout, model, or lighting state | Screenshots |
| Motion, animation, effects, or sound matched to action | A short video |
| A sound, mix, or loop | Audio files, one per version when comparing |

Existing playgrounds are also the place to record from. Building or launching one to make a capture is your own tool use, so finish with the files and skip the launch handoff.

## Build or reuse

- Use the production Player, RV, items, monsters, HUD, and input map. Start with the player, vehicle, time, and weather set for the check. Keep production key bindings.
- Put scenario selection, restart, triggers, tuning, and live readouts in the Esc menu's **Playground** tab via [PlaygroundControls](../../../tests/playgrounds/support/playground_controls.gd). Use one short note for control reminders and fixture differences such as disabled monsters, filled fuel, or frozen physics. Keep instructions out of the gameplay view.
- Reserve hotkeys for checks that must happen mid-motion, where opening the menu would spoil the test. Use at most two spare keys and list them in the tab. Convert an old F-key playground when the task needs it.
- For a new playground, use a `Node3D` root with a script. [RV Audio](../../../tests/playgrounds/rv_audio_playground.gd) shows the pattern. Reuse [PlaygroundStage](../../../tests/playgrounds/support/playground_stage.gd) for a flat lot, a parked RV, and the player. Let the RV settle for about one second of physics frames before placing the player on or in it.
- Declare controls in `_ready()`. Read the active scenario with `PlaygroundControls.scenario(default_name)` and pass it to `controls.scenarios(names, current)`. The shared component handles restart and the `--scenario=<name>` fallback. Log the scenario chosen so launch checks can confirm it.
- Use [world_base.gd](../../../world/world_base.gd) when the check needs generated terrain. Apply `--seed=N` before generation and wait for `ready_for_play`. Follow the [production POI playground](../../../tests/playgrounds/production_minor_poi_playground.gd) for seed setup.
- Follow the project rules for in-game text and register every new Item or Monster scene in [the save scene catalog](../../../core/save_scene_catalog.gd).

## Verify

Load each affected scenario headless and exercise the changed Playground controls. Use an existing check or a temporary harness under `.godot/` with `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 -s res://.godot/<check>.gd`. Confirm the expected state and inspect the log for errors and warnings. Run the covering [game tests](../apocalypse-rv-tests/SKILL.md) if game code changed.

For a fixed visual, use the scene's `--capture` mode with a renderer and open the relevant PNGs. On Windows the launcher runs `--capture`, `--write-movie` and every other foreground run started by Claude Code on an invisible desktop, so they never take over the user's screen. From any other shell, pass `--hidden` before the launcher's first `--` for a run that needs a renderer but no player. Never start Godot directly for one. When adding capture support, wait for two `RenderingServer.frame_post_draw` frames before saving each shot. Keep logs and captures under `.godot/`. Keep capture, scripted replay, and automated behavior checks such as `--headless-check` opt-in so the default entry remains playable. See the [launch and capture guide](../../../docs/guides/playgrounds.md#launch-and-capture).

## Files for user review

Record video with sound through Godot's movie writer. It needs a renderer, so omit `--headless`. Add the scene's own scripted replay when it has one, and set `--quit-after` to the number of frames to record.

```console
uv run scripts/agent/launch-godot.py -- --write-movie .godot/review/rv-audio.avi --fixed-fps 30 --quit-after 300 --log-file .godot/review/rv-audio.log res://tests/playgrounds/rv_audio_playground.tscn -- '--scenario=Driver seat'
```

For audio, send the source file when the sound itself is in question and an in-game recording when the mix or distance matters. Check each file before sending it, keep clips short, and say what to look or listen for.


Use English for all text visible in any ApocalypseRV video delivered to the user, including titles, subtitles, captions, labels, overlays, and UI shown in the footage. Check the exported video before sharing it.

## Hand over the launch command

Use this handoff only when the user needs to play. Give the command and let the user run it. Never open a playground on their screen yourself, even when they ask for a playground.

The launcher imports first when the checkout has classes or assets Godot has not imported, such as after a pull, and says so on stderr. If a log still shows cascading `Could not find type` errors, run `uv run scripts/agent/launch-godot.py -- --headless --import` and read its output.

Check the relevant scenario headless or hidden first, as described under Verify, so the command works when the user runs it. `--background` shows the window and returns at once, so use it only in the command you hand over:

```console
uv run scripts/agent/launch-godot.py --background -- --log-file .godot/rv-audio-playground.log res://tests/playgrounds/rv_audio_playground.tscn -- '--scenario=Driver seat'
```

Give one copyable command for each relevant scenario and identify the checkout to run it from. Tell the user to close the earlier window before reusing its log path. Explain what is being checked, what to do in game, what to look or listen for, and what to report. State which behavior you verified and which checks need hands-on play. Add or update one row with the scene, purpose, and scenarios in the [playground guide](../../../docs/guides/playgrounds.md). Keep the control list in the Playground tab.
