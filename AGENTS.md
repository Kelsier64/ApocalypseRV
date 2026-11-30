# ApocalypseRV Codex Guide

ApocalypseRV is a first-person survival prototype in Godot. The main scene is `world/main_world.tscn`. Keep project guidance in this file, workflows in `.codex/skills/`, and Codex configuration in `.codex/`. Use these entry points for agent guidance. Exclude `CLAUDE.md`, `.claude/`, and `.mcp.json` from routine reads and searches, and leave their maintenance to the other harness.

## Start here

- Use the live facts from `scripts/agent/session-context.ps1`. Run it once if startup context is absent. Use `scripts/agent/module-index.ps1 [filter]` to look up classes.
- `player/`, `enemies/`, and `props/` hold actors and interactables. `rv/` and `equipment/` hold vehicle and mounted systems. `world/` holds terrain, streaming, POIs, and buildings. `core/` holds shared rules. See the [codebase guide](docs/guides/codebase.md) for placement and cleanup.
- Verify current behavior in code. `docs/README.md` indexes the docs: `GDD.md` for design intent, `architecture.md` for cross-module structure, `docs/systems/<system>.md` for one system's features and contracts, `docs/guides/` for how-tos, `docs/plans/` for unfinished work, and `ISSUES.md` for unfixed bugs. Read the generation and save version constants in `world/terrain/world_profile.gd`, `rv/checkpoint.gd`, and `rv/vehicle_snapshot.gd`.

## Project rules

- Keep player-facing text in English and put hints, controls, item names, and status in screen-space UI. Never add `Label3D`, `TextMesh`, floating text, or hints hidden in textures. Use integrated textures, decals, or device-screen artwork for essential in-fiction text such as signs and instrument displays.
- Keep intermediate assets, logs, backups, and captures under `.godot/` or another ignored directory. Stage only deliverables and a few representative evidence images. Run `scripts/agent/check-staged.ps1` after staging and before committing.
- Git is trunk-based by default: work in this checkout on `main` and land finished work on `origin/main`. Commit each verified unit of work with only its own paths staged (never `git add -A`, `git add .`, `git commit -a` or `git stash`, because other sessions share this checkout). At the end of a task, fetch, rebase unpushed commits onto `origin/main`, and `git push origin HEAD:main`; hold the push and report on a rebase conflict or failing test.
- Large changes (architecture or contract refactors, save-format or version-constant changes, multi-session features, throwaway experiments) may use a worktree and a PR instead. Never create a worktree on your own: ask the user before starting, and work on `main` unless they pick the worktree or ask for one. `git worktree add .godot/codex-worktrees/<topic> -b codex/pr-<topic> origin/main` (not `.godot/agent-work/`, which belongs to delegated runs), work there, rebase onto a fresh `origin/main` before the first push, `git push -u origin HEAD`, and `gh pr create` with what changed, test results and what was not verified. After the first push, add commits and merge `origin/main` instead of rebasing. Merge only when the user says so, with `gh pr merge <n> --squash --delete-branch`, then remove the worktree and local branch.
- Ask before force-pushing, hard resets, rewriting pushed commits, switching branches, or deleting branches or worktrees you did not create.
- Change local save formats directly and remove obsolete compatibility branches. Save development has been paused since 2026-11-15 and resumes only when its trigger in `docs/plans/README.md` is met: keep the current F6/F9 checkpoint and its tests working, but do not extend it for new features. Register every new Item or Monster scene in `core/save_scene_catalog.gd`, because the tutorial stage restart and the F6 checkpoint share this whitelist.
- Use fixed seeds for reproduction while preserving intentional variation in generation, encounters, and loot.
- Read scene and resource values in tests or assert relative behavior. Avoid hard-coded copies of gameplay tuning.

## Discuss and decide

- When the user discusses design with you, answer as a peer: give one recommendation with its reasons, say once if you disagree, then follow the user's call. Do not implement until the design is settled.
- Write settled decisions back in the same change: design intent in `GDD.md`, contracts in the matching `docs/systems/` file, deferred or unplayed work in `docs/plans/README.md`.

## Work and verify

- For a delegated write task, honor the landing choice supplied by [codex-task.ps1](scripts/agent/codex-task.ps1). With `pr`, use the assigned topic branch and return the PR link. With `main`, use the direct landing workflow above. The choice stays with the session on follow-ups.
- Use PowerShell from the repo root. Use the Godot path the delegation contract gives (pass it to `scripts/test.ps1 -Godot`); outside a delegation, use `godot` on PATH. Check `.godot-version` for the pinned version. If sandbox access blocks the executable, retry through the tool's escalation mechanism. Python with Pillow and numpy: `$env:USERPROFILE\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe`. For long commands, use `exec_command` with a short yield and wait on its session.
- Run the smallest useful automated check. `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1` imports once and runs the top-level tests and main-scene smoke check. For Markdown-only edits, check wording and relative links with `scripts/agent/check-docs.ps1`.
- For game feel or manual validation, build or reuse a playground, launch it at the relevant state, and give the user a short checklist. For fixed visual states, inspect a relevant capture. Launch commands, `--capture` renders and their pitfalls are in the [playground guide](docs/guides/playgrounds.md#launch-and-capture). Report what you verified and what still needs hands-on testing.
- When you hit a bug, crash, flaky test or wrong behavior and do not fix it in this task, add it to [ISSUES.md](ISSUES.md) before you finish: symptom, how to reproduce (command, scene, seed, commit), what you tried, what is still unknown. Search the file first and extend an existing section instead of duplicating it. A bug fixed in the same task goes in the commit message only; delete its section in the commit that fixes it.
- Ask about material ambiguity or broad architecture changes. Use the Codex image workflow for reference images and keep generated inputs in ignored work folders until selected for delivery.

## Skills

| Skill | Use for |
| --- | --- |
| `apocalypse-rv-tests` | Selecting, running, writing, and debugging Godot tests |
| `apocalypse-rv-playgrounds` | Building, launching, and verifying hands-on Godot playgrounds |
| `apocalypse-rv-3d-scenes` | Building or integrating 3D content in Godot |
| `apocalypse-rv-image-to-3d` | Building reference images and generating 3D props with local ComfyUI |
| `apocalypse-rv-docs` | Maintaining project documentation |
| `apocalypse-rv-harness` | Maintaining this project's Codex guidance, hooks, and skills |
