---
# Generated from .claude/skills/apocalypse-rv-tests/SKILL.md by `uv run scripts/agent/sync-skills.py`.
name: apocalypse-rv-tests
description: Select, run, write, and debug ApocalypseRV automated Godot tests (scripts/test.py and tests/test_*.gd), runner logs, and CI failures.
---

# ApocalypseRV Tests

## Select and run

Find the covering test in the [coverage table](../../../tests/README.md), then search under `tests/` for the affected class or function. Contracts under `tests/support/` run through their parent tests. Use the smallest selection that covers the change.

When changing or removing a function signature, `class_name`, signal or exported property, search every caller and serialized reference, including scenes, resources, `tests/` and `tests/playgrounds/`. Update affected callers in the same change. If any caller falls outside the selected tests, run the full suite before committing. For a playground that no test loads, check the affected script or scene separately. The runner only discovers top-level tests.

```console
uv run scripts/test.py --list
uv run scripts/test.py --test-filter 'test_item_*.gd,test_rv_braking.gd'
uv run scripts/test.py --test-filter test_item_player.gd --smoke
uv run scripts/test.py --test-filter test_rv_braking.gd --skip-import
uv run scripts/test.py --keep-going
```

- Add `--smoke` for the main scene, HUD, settings, startup, or player movement. An unfiltered run already includes smoke. Use `--skip-import` with a current import.
- The runner starts each check in its own headless Godot process at `--fixed-fps 60`. Use `--real-time` for timing comparisons.
- Start long runs with a short `exec_command` yield and poll the returned session.
- Use `test_open_world`, `test_open_roads`, `test_open_sites` and `test_open_crossings` for planner invariants, `test_streaming_generation` for tile slicing and opening profiles, `test_world_terrain` for sampled terrain, forests, mist, fog, and weather, `test_world_contracts` for world detail, site contents, building-kit geometry, and Megashelter exteriors, and `test_open_checkpoint` for F6/F9 in the open world. Profile slow phases if a test approaches the local timeout.
- Use the [playground skill](../apocalypse-rv-playgrounds/SKILL.md) for visuals, audio, feel, rollovers, and crowd behavior. It covers when to send captures and when the user needs to play.

## Read failures

Read `.godot/test-logs/<run>/results.json` and the individual logs. A test needs exit code 0, a non-empty log, its expected `PASS:` marker, and no fatal lines as defined in [the runner](../../../scripts/test.py). Smoke expects `PASS: WORLD_READY_FOR_PLAY`. A failing assertion prints `ERROR: FAIL:` with a GDScript backtrace. The runner normally stops at the first failure. Report selected checks skipped after an early stop.

## Write and maintain

- Extend a covering test where practical. Each top-level `tests/test_*.gd` adds a separate process. Use shared fixtures under `tests/support/` and follow [test_rv_braking.gd](../../../tests/test_rv_braking.gd) for the `SceneTree` entry point, failure collection, pass marker, and exit status.
- Use fixed seeds and [condition waits](../../../tests/support/test_wait.gd). Scale physics waits using `Engine.physics_ticks_per_second`. Read tuning baselines from their scene or resource. Preserve assertions that encode a design rule.
- After editing the runner, run `uv run scripts/test-runner.tests.py`. It runs without Godot.
- [Godot CI](../../../.github/workflows/tests.yml) runs the runner, delegation and hook self-tests and the full suite, split over parallel jobs with `--shard`, with `--keep-going` and a longer timeout. Download `godot-test-logs-<n>` of the failed part to inspect a failure. Markdown-only changes skip the Godot workflow. [Skills CI](../../../.github/workflows/skills.yml) covers paired skill changes separately.
