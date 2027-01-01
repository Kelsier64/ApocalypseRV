# ApocalypseRV

Single-player first-person survival prototype in Godot 4.7.2: drive an RV, scavenge buildings, craft, and survive monsters that wreck the vehicle. **Procedural generation is the core of the game**: world, roads, POIs, interiors, loot and encounters come from seeds and rules, so prefer generative modules over hand-placed one-off scenes (see [GDD](GDD.md#section-1)). Main scene: `title/title_screen.tscn`, which starts `world/main_world.tscn`. This file is the entry point for Claude Code project instructions.

## Start Here

Live facts (branch state, version constants, test count, latest CI and last full local test results, and local tool locations) come from the repository, not from prose. A SessionStart hook prints them via `uv run scripts/agent/session-context.py`.

Version constants live in `world/terrain/world_profile.gd` (`generation_version`), `rv/checkpoint.gd` and `rv/vehicle_snapshot.gd` (`VERSION`). For a class index generated from code, run `uv run scripts/agent/module-index.py [filter]`.

Project skills live in `.claude/skills/`. Only those with the `apocalypse-rv-` prefix may hold project content; the user copies the others into other projects as they are. Edit a paired skill there and run `uv run scripts/agent/sync-skills.py` to regenerate its Codex copy under `.codex/skills/`. The [apocalypse-rv-harness skill](.claude/skills/apocalypse-rv-harness/SKILL.md#edit-paired-skills) describes the shared text and agent-specific markers.

Docs lag behind code. [docs/README.md](docs/README.md) is the index: `GDD.md` holds design intent, `architecture.md` cross-module structure, `docs/systems/<system>.md` one system's features, values and contracts, `docs/guides/` how-tos, `docs/plans/` unfinished work, and [ISSUES.md](ISSUES.md) unfixed bugs. Read the matching system file before changing a system. A few system files are still merged from older documents and carry dated paragraphs (the list is in [docs/plans/README.md](docs/plans/README.md)): verify a doc claim against code before relying on it, and correct stale statements you touch.

## Map

| Path | Holds |
|---|---|
| `player/`, `enemies/`, `props/` | Actors, interaction, AI, items |
| `title/` | Main menu, failure screen, start of a run |
| `rv/`, `equipment/` | Vehicle physics, save checkpoint, mounted devices |
| `world/` | Terrain streaming, chunks, POIs, buildings, interiors |
| `core/` | Shared rules and contracts: items, saves, climbing math, placement, settings |
| `assets/`, `art_source/` | Runtime art; editable sources and build inputs |
| `tests/`, `scripts/` | Automated tests, fixtures, manual playgrounds; runner, builders, agent tools |
| `docs/` | System docs, guides, plans and reference material; index in `docs/README.md` |
| `.claude/`, `.codex/` | Canonical Claude skills and hooks, paired and native Codex skills and Codex settings |

`.mcp.json` keeps the Blender MCP server configuration, which `.claude/settings.json` disables (`disabledMcpjsonServers`). Use the background Blender CLI instead.

Placement, reference and cleanup rules: [docs/guides/codebase.md](docs/guides/codebase.md).

## Commands

Run these commands from the repository root. The tools download and use the [project's own double-precision Godot build](docs/guides/engine.md), never an official one. For long test runs, use a background tool call and wait for its exit notification.

```console
uv run scripts/agent/launch-godot.py -- --editor
uv run scripts/agent/launch-godot.py --
uv run scripts/test.py
```

On Windows, every game run you start through the launcher renders on an invisible desktop, so it never covers the user's screen. Only `--background` (a window for the user to play in) and `--editor` are visible; `--background` belongs in commands you give the user, so never run it yourself. Never start `godot.exe` directly, including for one-off screenshot scripts.

`scripts/test.py` imports once, then runs every top-level `tests/test_*.gd` and the main-scene smoke check. It stops at the first failure unless you pass `--keep-going`. Load the `apocalypse-rv-tests` skill before choosing, writing or debugging tests.

See [development tools](README.md#development-tools) for uv setup and tool discovery. Declare script dependencies inline and keep environments outside the repository.

## Hard Rules

1. **In-game text.** Use English and only what the player or setting needs. Never put hints, controls, item names or status in the 3D world, including `Label3D`, `TextMesh`, floating, camera-facing, glowing or unshaded text. Essential prompts belong in screen-space UI. World text is allowed only where the fiction demands it (a physical sign, a maker's plate, an instrument screen). Finish it as integrated texture, decal or device-screen art, and never smuggle hints into textures. This applies to reference images and generated assets too.
2. **Nothing intermediate in Git.** Keep work files, screenshots, recordings, logs, archives and editor backups (`.blend1`) under `.godot/` or another ignored path. Commit only game assets, code, tests, concise docs and at most a few representative evidence images. The [game reference gallery](docs/reference/gallery/README.md) is the exception for committed screenshots.
3. **Saves are disposable and frozen.** Change save formats directly, delete old local saves when needed, and remove compatibility branches instead of extending them. Save development has been paused: keep the current F6/F9 checkpoint and its tests working, but do not extend it for new features; their state may reset on load. One exception: register every new Item or Monster scene in `core/save_scene_catalog.gd`, because the tutorial stage restart and the F6 checkpoint share this whitelist and reject any world that holds an unregistered scene.
4. **Randomness is gameplay; procedural generation is the focus.** Use it for meaningful variation in generation, encounters and loot. Preserve guarantees the player relies on, and use fixed seeds to reproduce a run.
5. **Tests read their baselines.** Never copy tuning values (energy, colors, speeds, timings) from scenes into tests as literals. Read them from the scene or resource under test, or assert relative behavior.

The [Git hook](.githooks/pre-commit) checks the actual commit in [configured clones](README.md#development-tools). Hooks in `.claude/settings.json` also enforce rules 1 and 2. Before edits they block `Label3D` and `TextMesh` in game code. Before `git commit` they run `uv run scripts/agent/check-staged.py`, which also checks staged docs and paired skills for drift. If the launcher cannot run uv or the script fails, the edit or commit hook exits 2 and blocks the tool call. When a hook blocks, fix the cause or ask the user.

## Working Defaults

- **Ask before starting** whenever the goal is unclear or the work needs a tradeoff you would otherwise settle yourself. When the choice needs explaining or discussing, explain it in a normal reply first and end the turn there, as the `lead` skill's Discussion section says. When the options are already clear, use `AskUserQuestion` cards with one question per decision, concise options, and your recommendation first. Send more cards when there are more than four questions, and never ask what the user already answered in this request. Do not start on a guess. Use the cards for decisions that come up mid-work too. A card may hide the text before it, so make each one readable on its own and put drafts in the option preview. Read-only investigation that sharpens the question may come first.
- Report architecture problems you notice. Ask before large architectural changes.
- **Write decisions back to the docs.** Record agent rules in `CLAUDE.md` so later sessions can find them. When the user settles or changes a design, or a change alters behavior a document describes, update the design intent in `GDD.md` and the implementation contracts in the matching `docs/systems/` file in the same change, without being asked. Track features nobody has played yet and work deferred for later in `docs/plans/README.md`. Delete documents that will not be used again. Git history is the archive. The `apocalypse-rv-docs` skill has the placement table.
- **Record problems you leave behind.** When you hit a bug, crash, flaky test or wrong behavior and do not fix it in this task (out of scope, not solved, or only worked around), add it to [ISSUES.md](ISSUES.md) before you wrap up: symptom, how to reproduce (command, scene, seed, commit), what you tried, what is still unknown. Search the file first and extend an existing section instead of adding a duplicate. A bug fixed in the same task goes in the commit message only; delete its section in the commit that fixes it. A tool or environment trap that cost you time (quoting, paths, a misleading doc) is a harness problem: fix the skill or doc it belongs in, or raise it with the user, never only in machine-local memory.
- Validate with the smallest set that covers the changed behavior and its risks, and run it once after the last edit. Repeat a passing test only when a later edit touches what it covers. Run the full suite locally only when the `apocalypse-rv-tests` skill calls for it; CI runs it after code pushes. Benchmark only when the task is about performance or the user asks. Check as much as needed for hard-to-reproduce bugs, physics, world generation and version-constant changes. Skip tests for simple, low-risk edits. For docs-only changes, check wording, consistency, links and placement (`uv run scripts/agent/check-docs.py <files>`); do not launch Godot.
- **Send files first; hand over play only when needed.** When a screenshot, video or audio file can answer the question, send the file and do not open a playground for the user. Share a few representative ones; do not loop on screenshots. Hand over a playground only when the user asks for one or has to judge something through play, such as driving feel, controls or combat pacing: reuse an existing scene where possible, set up the exact state, and tell the user what is being tested, the command to launch it, and a short checklist of what to look at and report back. Never open a playground on the user's screen yourself; the user runs the command. The user plays it with the normal game controls; test-only controls go in the Esc menu's Playground tab, not on hotkeys. Do not ask whether to verify. Load `apocalypse-rv-playgrounds` for the design, launch commands and `--capture`. Automated tests still run as usual.
- Report what you checked, what you did not, and any material uncertainty. Flag behavior changes beyond the request, especially player-facing changes. Never claim visual or hands-on verification you did not do.
- **Keep tool output small.** Return only what the next decision needs: filter in the command, read targeted ranges, and keep long output in a variable or file to search instead of printing it. Search with Grep or `git grep`; a plain `grep -r` or `find` from the root also sweeps old checkouts in `.claude/worktrees/`, `.worktrees/` and `.godot/`. Batch independent calls and reuse established findings.

## Git

Solo project, trunk-based: work lands directly on `main`, except a large change the user chooses to review as a PR. Several sessions run at once, so work that changes the game happens in its own worktree. The user delegates the rest of Git to you: create and remove your worktree, commit, push, and open a chosen PR, without being asked.

- **Where.** Before the first edit to code, scenes or assets, move the session into its own worktree with the [worktree guide](docs/guides/worktree.md), unless it already runs in one. Stay in the main folder for discussion, reading and docs-only changes, and for a small edit when `git status` shows no other session's uncommitted work there. Never switch the main folder's branch.
- **Commit** each finished, verified unit of work, one topic per commit. Stage named paths only. Never use `git add -A`, `git add .`, `git commit -a` or `git stash`: other sessions and Codex may have uncommitted work in the same folder. Put test results and what was not verified in the message. Write the message as UTF-8 without a BOM in the scratchpad and run `git commit -F <file>`.
- **Push** at the end of every task that committed something. First `git fetch`, then rebase your unpushed commits onto `origin/main` (another machine pushes to the same `main`), then `git push origin HEAD:main`. Hold the push and report instead when the rebase conflicts or a relevant test fails. After a push from a worktree, fast-forward the main folder, because the user plays from it, and remove your worktree once the task needs no more follow-ups; the guide has the commands.
- **Large changes** may go through a PR instead of straight to `main`: architecture or cross-module contract refactors, save-format or version-constant changes (`generation_version`, `VERSION`), features expected to span several sessions, and experiments that may be thrown away. Ask with an `AskUserQuestion` card before starting (PR, or straight to `main`; the same card as the Delegation question when both apply), and land on `main` unless the user picks the PR or asks for one directly. Merge only when the user says so.
- **Ask first** before force-pushing, `reset --hard`, rebasing or amending pushed commits, or deleting branches or worktrees you did not create.

## Delegation

Route each piece of work by this table. The first row that fits wins; it overrides any skill or app default that says otherwise.

| Work | Goes to |
|---|---|
| Design discussion, the user's decisions, the hands-on handoff; edits cheaper to make than to brief; work that depends on this conversation and cannot be briefed in a page | You, here |
| A result you need this turn: a broad search, a second look at a diff | A Claude subagent (Explore for searches) |
| A settled, self-contained task with a clear definition of done: feature, bug fix, test, refactor, scene or 3D integration, docs, web research, repo exploration, review | Codex (OpenAI, through the `codex` skill) |
| The same, when the user asks for a Claude session | A Claude session (`start_session`) |
| A complex model that is missing, found during other work | The [model queue](docs/guides/image-to-3d-workflow.md#model-requests): add an entry, leave a simple stand-in, tell the user. It is made later, when the user starts a batch |
| Images: reference images, textures, concept art, icons | Reuse an existing one, or generate it with Codex: the `codex` skill's [image mode](.claude/skills/codex/SKILL.md#images), with a [gallery](docs/reference/gallery/README.md) frame as the style reference. Run it without asking |

- **Discuss, then offer once.** Settle a task with the user first. Then ask who does it with one `AskUserQuestion` card, recommendation first, and wait. Before asking, say which Codex model and effort you would use and why, and name both in the Codex option. When the task is also a large change (see Git), put "PR or `main`" on the same card as a second question. Skip any question the user already answered in this request. One answer covers that task and its follow-up runs. Image runs need no card.
- **A new task gets a new session.** Send a running or finished session only questions and corrections about its own task. Unrelated work, such as a fix found while reviewing its PR, goes to a fresh session, on that PR's branch when it lands there.
- **Codex** saves Claude tokens: it works in its own worktree, runs the tests and lands on `origin/main` itself (or opens a PR), and you check only the key points its report flags, plus any change to save code, version constants, `core/` contracts or `core/save_scene_catalog.gd`.
- **agy is paused.** Do not offer or run it. The [apocalypse-rv-harness skill](.claude/skills/apocalypse-rv-harness/SKILL.md) says how to turn it back on.

