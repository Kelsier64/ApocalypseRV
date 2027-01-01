---
name: codex
description: Delegate a task to OpenAI Codex (GPT) through the Codex desktop app's CLI, so the work runs on the user's ChatGPT quota instead of Claude tokens. Load when a task discussed with the user is settled and you are about to offer Codex, when the user agrees to or asks to "use Codex / GPT / OpenAI", or before briefing, running or checking a Codex run. Also load it before generating or editing any image (reference images, textures, concept art, icons), which Claude cannot do itself. Fits self-contained tasks — features, bug fixes, tests, refactors, scenes and 3D integration, web research, repo exploration and review. Not for design decisions that belong to the user.
---

# Codex as a subagent

Codex reads the repository's `AGENTS.md` and `.codex/`, not CLAUDE.md. Your job is to route, brief and check, not to redo the work: every file you read and every diff you open spends the Claude tokens delegation exists to save.

`uv run .claude/skills/codex/scripts/codex-task.py` does the whole call. It finds the CLI, sends the brief with a delegation contract for the mode (no questions, few turns, report format, landing rules), and prints a header line plus Codex's final report.

## Ask first

Never start a run on your own initiative, except the kinds CLAUDE.md allows without asking. Once the task is settled, follow the delegation rules in CLAUDE.md and ask once with an `AskUserQuestion` card: it names the task and the mode, and offers Codex or doing it yourself, your recommendation first. Pick the model and effort from [Model and effort](#model-and-effort) before asking: state them with a one-line reason in the text before the card, and repeat them in the Codex option (for example "Codex: gpt-6.2-sol, high"), because the card may hide that text. A write run also needs the landing choice, `main` or a PR. Use `main` unless the change is large enough to ask about.

## Route

| Task | Mode | Where Codex works |
|---|---|---|
| Web research, cross-checking a search | `research` | `--out-dir`, read-only, no repo |
| "Where is X, how does it connect to Y", reviewing a diff or a plan | `read` | the checkout the script belongs to, read-only |
| Generating or editing [images](#images) | `image` | `--out-dir`, no repo |
| Feature, bug fix, test, refactor, scene or 3D work, docs | `write` | new worktree `agent-work/<topic>` in the scratch folder, on `codex/<topic>`, from `origin/main` |

Split a large task into independent write runs with separate topics and files. Run them in parallel, never two on the same files. A write run does not see unpushed work.

Run the main folder's copy of the script for write runs. From a session worktree, Codex's worktree would be created inside yours.

Keep for yourself:

- Work that depends on this conversation and cannot be briefed in a page, and edits cheaper to make than to brief.
- Native crash investigation (debuggers, dumps, process memory, executables). OpenAI's content filter stopped both runs that tried it.
- Sound and video review. As of CLI 0.180.0, `codex exec` attaches images only (`-i`), and its audio feature is under development and off. Never enable development features. Sound, motion and feel stay a hands-on check for the user.

## Brief

Write it to `<scratchpad>/codex-<topic>/brief.md`. Codex sees nothing of this conversation. Include the goal, the user's decisions that bind the work, constraints, and what done looks like. Leave out project rules, which it reads in AGENTS.md, and the user's personal details.

Cost follows the number of turns, because each tool call resends the session. Save Codex the exploration:

- Name the files to change and to read, with functions or line ranges when you know them.
- State facts you already established: current values, the cause of a bug.
- Name the tests that cover the change, and say whether the full suite is needed at the end.
- For docs-only work, say: do not build or launch the app, run the checks once at the end.

## Model and effort

The user's rule (2026-12-31): use Astra when a smarter model would give a better result, and sol when the scope is clear. Judge the task itself, not its size.

| Work | Flags |
|---|---|
| Mechanical or bulk work with a clear rule (translation, renames, link fixes), web research, repo lookups | `--model gpt-6-luna` (effort defaults to `xhigh`, the user's choice) |
| Clear scope, small: well-specified fixes | `--effort medium` (default model `gpt-6.2-sol`) |
| Clear scope, larger: features with a settled spec, bugs with a known cause, tests, refactors, cross-module changes with settled interfaces, save code, reviews of a small diff against a spec | `--effort high` (default model) |
| Intelligence affects the result: open-ended design or implementation choices, bugs with an unknown cause, cross-module changes whose interfaces are not settled, reviews of a large change, architecture or a plan, procedural generation, Blender-authored 3D assets, or whenever sol already fell short | `--model gpt-6.3-astra --effort high` |

- The user allows luna freely because it is cheap. Use `xhigh` on sol or Astra only when the user asks. The runner rejects `low`, `max`, `ultra` and `persistent`; the last three multiply quota use, so only the user can choose them.
- New runs use Standard speed, whatever `~/.codex/config.toml` says. Pass `--fast` only when the user asks for it: it uses more quota, and the `usage` credits, computed at Standard rates, then read too low. The CLI cannot set the speed on `--resume`.
- Astra's credit rates are 4x sol's, but it draws only about 1.33x the plan usage per token (a 3x allowance, seen in the user's limits on 2026-12-15). If a run's `usage` line shows the 5-hour limit falling much faster than its plan credits suggest, the allowance may have ended: tell the user and return to sol.
- Rates are in `CREDIT_RATES` in the script, from the [pricing page](https://learn.chatgpt.com/docs/pricing). Models and their efforts are in `~/.codex/models_cache.json`.

## Run

```console
uv run .claude/skills/codex/scripts/codex-task.py --mode write --topic <topic> --landing <main-or-pr> --effort high --brief-file "<scratchpad>/codex-<topic>/brief.md" --out-dir "<scratchpad>/codex-<topic>/run1"
```

- Run it in the background and wait for the notification. Don't poll, and don't read `codex.log` unless the run failed.
- `--topic` and `--landing` belong to write mode only. `--out-dir` must be new or empty and outside the repo; use `run2`, `run3` for follow-ups.
- Give the user the header's `usage` with each result: estimated plan credits, and the 5-hour and weekly limits before and after. Compare runs by credits, not by `tokens used`. The limits are account-wide, so other Codex sessions move them too. Read and research runs report `no session log`. One 5-hour window held about 300 plan credits (2026-12-15).
- **Write follow-up:** same `--topic` and `--landing`, `--resume <session id from the header>`, and a brief with only the new instruction. The script refuses to resume past 150k tokens, because every turn resends the session: start a fresh run whose brief quotes the earlier findings. Use `--force-resume` only when that context cannot be briefed.
- **Read or research follow-up:** a new run that quotes the earlier answer.
- Codex commits and pushes through escalations that automatic review approves, so a report listing them is normal. Denied reads of the global Git ignore file and a warning about ignored `computer_use` settings are harmless.

## Images

```console
uv run .claude/skills/codex/scripts/codex-task.py --mode image --model gpt-6-luna --brief-file "<scratchpad>/codex-<topic>/brief.md" --out-dir "<scratchpad>/codex-<topic>/run1"
```

- Generate only what the task at hand needs. The brief gives each image a file name, what it shows, the style, the background (say "truly transparent" when it must be) and what it is for. Codex works outside the repo and does not see AGENTS.md, so the brief or the project's `image_rules` must hold every project rule that applies.
- Attach references, such as a screenshot that shows the project's style, or an image to edit with `--image <path>`, repeated for more. To revise a result, start a new run with that image attached; this mode has no `--resume`.
- Luna only writes the prompt and calls the image tool, so a stronger model is not needed. Allow 3 to 5 minutes per run.
- The `usage` credits leave out the images, which draw on the plan limits separately. Watch the 5-hour limit in the header: on 2026-12-31 it rose from 10% to 58% across two runs that made at least four images, though other Codex sessions ran at the same time. Before a batch of more than a few images, tell the user the count.
- Look at every image yourself with `Read` before using or sending it. A colored fringe around a transparent object can be the viewer ignoring alpha, so measure the alpha before calling it a flaw.
- Move what the task keeps to its place in the repo, and leave the rest in the scratchpad. The user still approves designs and reference images where a guide says so.

## Check

Trust the report's test results and quotes. Check what a decision or the user's next step rests on:

- **LANDED**: `git fetch`, then `git log --oneline origin/main -5` and the diff stat of the reported commits. Read the diff only where the report lists risks or "Beyond the brief" changes, or the stat touches code the brief did not name or the sensitive files CLAUDE.md lists. Then update the main folder as the project's Git rules say.
- **PR_READY**: confirm the PR targets `main` from `codex/<topic>` and give the user the link. Keep the worktree for follow-ups. Merge only when the user says so.
- **BLOCKED or NEEDS_DECISION**: relay it (an `AskUserQuestion` card for a decision), then resume with the answer.
- **research / read**: open the source or file:line behind the one or two claims a decision rests on.
- **Any Astra run**: read the diff behind every "Beyond the brief" item and compare the stat with the files the brief named. OpenAI says this model is more likely to act beyond the request.

Tell the user every player-visible "Beyond the brief" change, which points you checked, and that the rest is Codex's report, unchecked. Pass on its hands-on checklist.

## Clean up

Once the work is on `main` or abandoned, run `git worktree remove <worktree path from the header>` and `git branch -D codex/<topic>`. The script created them, so they are yours to remove. Leave other worktrees alone.

## Project settings

This folder holds no project content, so it can be copied to another repository as it is. The runner needs uv, Git, and a remote `origin` with a `main` branch. A project adapts it in the optional `.claude/codex-project.py`, whose `settings(root)` returns a dict with any of these keys:

| Key | Meaning | Default |
|---|---|---|
| `codex` | Path of the CLI | PATH, then the desktop app |
| `scratch` | Git-ignored folder for worktrees and session records | `.codex-task`, which ignores itself |
| `writable_dirs` | Folders outside the worktree that a write run may change | none |
| `write_rules` | Contract lines for write runs, such as test commands | none |
| `image_rules` | Contract lines for image runs | none |
| `held_changes` | Changes Codex must report instead of pushing, such as "a save format" | none |

After editing the runner, run `uv run .claude/skills/codex/scripts/codex-task.tests.py`.

## Troubleshooting

- `Codex CLI not found` or a sign-in error: the user opens the Codex desktop app and signs in.
- Usage limit reached: tell the user, take the reset time from the error (or assume 5 hours), keep the computer awake (`request_keep_awake`), and schedule a one-shot `CronCreate` for 5 minutes after the reset. Then resume with a new `--out-dir`, or start fresh past 150k tokens. The approval of the task covers this. The session and the app must stay open. The error reads `ERROR: You’ve hit your usage limit. Upgrade to Pro (…), visit … to purchase more credits or try again at 3:59 AM.`, in local time.
- `ERROR: Your workspace is out of credits. Add credits to continue.`: there is no reset time, so don't schedule a retry. The user adds credits, or the task comes back to Claude. The worktree and its commits stay intact.
- A sandbox or approval denial in the report: tell the user the exact command. Never add `--dangerously-bypass-approvals-and-sandbox`.
- A deprecation warning or rejected flag in `codex.log`: the CLI changed. Fix `cli_args` in the script (last checked with CLI 0.180.0, 2026-12-27).
