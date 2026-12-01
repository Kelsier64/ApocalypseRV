---
name: apocalypse-rv-tests
description: Select, run, write, and debug ApocalypseRV Godot tests, runner logs, and CI failures.
---

# ApocalypseRV Tests

## Select and run

Find the covering test in the [coverage table](../../../tests/README.md), then use `rg` under `tests/` for the affected class or function. Contracts under `tests/support/` run through their parent tests. Use the smallest selection that covers the change.

```powershell
./scripts/test.ps1 -List
./scripts/test.ps1 -TestFilter 'test_item_*.gd,test_rv_braking.gd'
./scripts/test.ps1 -TestFilter test_item_player.gd -Smoke
./scripts/test.ps1 -TestFilter test_rv_braking.gd -SkipImport
./scripts/test.ps1 -KeepGoing
```

- Add `-Smoke` for the main scene, HUD, settings, startup, or player movement. An unfiltered run already includes smoke. Use `-SkipImport` only with a current import.
- The runner starts each check in its own headless Godot process at `--fixed-fps 60`. Use `-RealTime` for timing comparisons. Start long runs with a short `exec_command` yield and poll the returned session.
- `test_streaming_generation` covers road and terrain invariants, chunk slicing, and navigation. `test_world_terrain` covers sampled landforms, forests, fog, and weather. `test_world_contracts` covers sampled world detail, site placement, building-kit geometry, and Megashelter exteriors. Select the relevant checks for world changes. Profile the slow phases if a test starts approaching the local timeout.
- Use `apocalypse-rv-playgrounds` for visuals, audio, feel, rollovers, and crowd behavior.

## Read failures

Read `.godot/test-logs/<run>/results.json` and the individual logs. A test needs exit code 0, a non-empty log, its expected `PASS:` marker, and no fatal lines as defined in [the runner](../../../scripts/test.ps1). Smoke expects `PASS: WORLD_READY_FOR_PLAY`. A failing assertion prints `ERROR: FAIL:` with a GDScript backtrace. The runner normally stops at the first failure. Report selected checks skipped after an early stop.

## Write and maintain

- Extend a covering test where practical. Each top-level `tests/test_*.gd` adds a separate process. Use shared fixtures under `tests/support/` and follow [test_rv_braking.gd](../../../tests/test_rv_braking.gd) for the `SceneTree` entry point, failure collection, pass marker, and exit status.
- Use fixed seeds and [condition waits](../../../tests/support/test_wait.gd). Scale physics waits using `Engine.physics_ticks_per_second`. Read tuning baselines from their scene or resource. Preserve assertions that encode a design rule.
- After editing the runner, run `./scripts/test-runner.tests.ps1`. It requires no Godot.
- [CI](../../../.github/workflows/tests.yml) runs the runner self-tests and the full suite with `-KeepGoing` and a longer timeout. Download `godot-test-logs` to inspect a failure. Markdown-only changes skip this workflow.
