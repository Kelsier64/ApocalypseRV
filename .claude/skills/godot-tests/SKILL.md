---
name: godot-tests
description: Use when choosing, running, writing or debugging ApocalypseRV automated Godot tests (uv run scripts/test.py, tests/test_*.gd), reading test logs, or investigating CI failures.
---

# Godot Tests

## Run

```console
uv run scripts/test.py --list                                    # show the selection, no engine
uv run scripts/test.py --test-filter 'test_item_*.gd,test_pistol.gd'
uv run scripts/test.py --test-filter test_item_player.gd --smoke   # add main-scene smoke
uv run scripts/test.py --test-filter test_pistol.gd --skip-import   # assets unchanged since last import
uv run scripts/test.py --keep-going                               # full run, report every failure
```

- Each check runs in its own headless Godot process with `--fixed-fps 60`. `--real-time` drops the fixed rate for comparison only.
- A check passes only with exit code 0, a non-empty log, a `PASS:` line, and no `ERROR:`, `SCRIPT ERROR:`, `FAIL:` or crash lines. Any `push_error` fails it.
- Without `--keep-going` the run stops at the first failure. Always say which selected checks did not run.
- Start multi-minute runs with `run_in_background` and wait for the exit notification.
- `test_streaming_generation` (chunk slicing, streetlights, crossings, mountain navigation) and `test_world_contracts` (sampled v14, world-detail, off-road, building-locator and megashelter contracts) dominate a full run, minutes each. Select them only for terrain, roads, weather, fog, streetlights, POI placement or streaming changes. If either nears the 240 s local timeout, measure its phases and split again rather than raising the timeout.

## Choose

1. Find the covering test in the coverage table in [tests/README.md](../../../tests/README.md).
2. Confirm with Grep for the class or function under `tests/`. Shared contracts in `tests/support/` run inside their parent tests.
3. Add `--smoke` when the change touches `world/main_world.tscn`, HUD, settings, startup or player movement.
4. Headless tests do not cover visuals, feel, rollovers or crowds. Build or reuse a playground with the `godot-playgrounds` skill and hand the check to the user.

## Read Failures

- Logs: `.godot/test-logs/<stamp>-<mode>-<pid>/`, one `<check>.log` each, plus `results.json` (selection, status, timing, commit, dirty tree).
- An assertion failure is an `ERROR: FAIL: <message>` line followed by a GDScript backtrace that gives the test file and line.
- Before changing a test after a tuning commit, decide whether it guards intent or only copied a value. Fix copied values by reading the baseline from the scene; do not just update the literal.

## Write

- Extend an existing core test instead of adding a top-level file: each top-level `tests/test_*.gd` is a new process in every run. Put shared fixtures in `tests/support/`.
- Follow the existing shape (for example [test_rv_braking.gd](../../../tests/test_rv_braking.gd)): `extends SceneTree`, a `check(ok, message)` helper that collects failures, `print("PASS: ...")` when clean, and `quit(0 if failures.is_empty() else 1)`.
- Wait on conditions with `tests/support/test_wait.gd`, not wall-clock sleeps. Scale tick counts with `Engine.physics_ticks_per_second`.
- Use fixed seeds. Never assert literals copied from scenes; read them from the node or resource.
- After editing `uv run scripts/test.py`, run `uv run scripts/test-runner.tests.py`. It needs no Godot.

## CI

`.github/workflows/tests.yml` runs the runner, delegation and hook self-tests, then `uv run scripts/test.py --keep-going --timeout-seconds 480` with the pinned Godot (CI is slower than a desktop) on one Windows job. Markdown-only and `docs/` changes skip CI. On failure, the `godot-test-logs` artifact holds the same log folder.
