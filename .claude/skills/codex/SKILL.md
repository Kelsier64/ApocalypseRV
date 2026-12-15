---
name: codex
description: Delegate a task to OpenAI Codex (GPT) as a subagent through the Codex desktop app's CLI, so the work runs on the user's ChatGPT quota instead of Claude tokens. Load when a task discussed with the user is settled and you are about to offer Codex, when the user agrees to or asks to "use Codex / GPT / OpenAI", or before briefing, running or checking a Codex run. Fits self-contained tasks — features, bug fixes, tests, refactors, scenes and 3D integration, web research, repo exploration and review. Not for image generation (agy) or design decisions that belong to the user.
---

# Codex as a subagent

Codex is signed in through its desktop app (`~/.codex/auth.json`) and has its own harness in this repo (`AGENTS.md`, `.codex/`) with the same rules and Git workflow as CLAUDE.md. Your job is to route, brief and check, not to redo the work: every file you read and every diff you open spends the Claude tokens delegation exists to save.

`uv run scripts/agent/codex-task.py` does the whole call. It discovers the Codex CLI, sends the brief on stdin as UTF-8, appends a delegation contract for the mode (no questions to the user, a report under 300 words, mode rules and report format), and prints a one-line header plus Codex's final report.

## Ask first

The working loop: discuss the task with the user until it is settled, then ask, then delegate. Never start a Codex run on your own initiative. Once the task is settled, send one `AskUserQuestion` card that names the task and the mode ("Hand <task> to Codex in write mode?"). Offer two options: Codex, and doing it yourself. Put your recommendation first, using the table and the keep-for-yourself list below. Skip the card only when the user already said, for this task, which one does it. One yes covers that task and its follow-up runs, not later tasks.

## Route

| Task | Mode | Where Codex works |
|---|---|---|
| Web research, cross-checking a search | `research` | empty `--out-dir`, read-only, no repo |
| "Where is X, how does it connect to Y", reviewing a diff or a plan | `read` | repo root, read-only |
| Feature, bug fix, test, refactor, scene or 3D work, docs | `write` | worktree `.godot/agent-work/<topic>` on `codex/<topic>`, with the chosen landing path |

Recommend doing it yourself for work that depends on this conversation's context and cannot be briefed in a page, and for one-line edits cheaper to do than to brief. Design discussion, the user's decisions and the hands-on handoff always stay with you. Split a large task into independent write tasks with separate topics and files; run them in parallel, never two on the same files. Keep native crash investigation (attaching a debugger, reading dumps or process memory, parsing executables) for yourself: OpenAI's content filter stopped both 2026-12-01 Codex runs on issue #75 mid-task. Bisecting the trigger by measured exit codes and disabled systems worked without a debugger.

Keep sound and video review away from Codex. GPT-6.3 Astra understands audio and video natively (speech, music, sound effects, sound matched to on-screen motion), but only in the ChatGPT app and the Responses API. On 2026-12-12, CLI 0.177.1 `codex exec` attached images only (`-i`). `codex features list` had no video feature, and its one audio feature, `file_backed_tool_audio`, was under development and off. Never enable development features for a run. Sound, motion and game feel stay a hands-on check for the user. After a Codex CLI update, recheck `codex exec --help` and `codex features list` before changing this.

## Brief

Write it to `<scratchpad>\codex-<topic>\brief.md`. Codex sees nothing of this conversation, so include: the goal, the user's decisions that bind the work, constraints, and what done looks like. Don't repeat project rules; Codex reads AGENTS.md, and the script adds the contract. Never put the user's personal details in a brief.

Cost follows the number of Codex turns, because each tool call resends the whole session: in the 2026-11-29 runs, non-cached input was 3-5 times the output. Cut the exploration Codex would otherwise do:

- Name the files to change and the ones to read, with line ranges or function names when you know them.
- State the facts you already established (current values, the cause of a bug, which test covers it), so Codex does not rediscover them.
- Name the tests that cover the change, and say whether the full suite is needed at the end.

## Call

```console
uv run scripts/agent/codex-task.py --mode write --topic <topic> --landing <main-or-pr> --effort high --brief-file "<scratchpad>/codex-<topic>/brief.md" --out-dir "<scratchpad>/codex-<topic>/run1"
```

- Always use `run_in_background` and wait for the notification; waiting costs no tokens. Don't poll, don't read `codex.log` unless the run failed.
- Include the landing choice in the approval for a write run. Pass `--landing pr` for worktree + PR or `--landing main` for direct landing. Write mode requires the flag.
- `--out-dir` must be new or empty and outside the repo. Use `run2`, `run3` for follow-ups.
- The header line reports `usage` from the Codex session log: estimated plan credits for this run (OpenAI's credit rates, with GPT-6.3 Astra at a third for its 3x plan usage) and the 5-hour and weekly limits before and after. Tell the user that line with each result. Compare runs by credits, not by `tokens used` (non-cached input plus output): cached input made 60-68% of the credits in the 2026-12-15 runs, and Astra's rates are 4x sol's. One 5-hour window held about 300 plan credits on the user's Business seat (2026-12-15). The limits are account-wide, so a concurrent run or Codex Desktop session inflates them. Read and research runs are ephemeral and report `no session log`.
- For a write follow-up that needs the earlier context, pass the same `--topic` and `--landing`, plus `--resume <session id from the header>` and a brief with only the new instruction. If the saved landing choice is missing, start a fresh run with the user's choice. A resume resends the whole earlier session on every turn (a two-file follow-up to a 91-file translation brought the session from 324k to 442k tokens), so the script refuses to resume a session past 150k tokens. Start fresh with a brief that quotes what the earlier run found. Use `--force-resume` only when that context cannot be briefed. For research and read follow-ups, start a new run that quotes the earlier answer.
- Pick the model per run. The user allows `gpt-6-luna` freely because it is cheap:
  - `--model gpt-6-luna`: mechanical or bulk work with a clear rule (translation, renames, link and format fixes), web research and repo lookups. Its effort defaults to `xhigh` (the user's choice), so leave `--effort` off.
  - Default `gpt-6.2-sol`: code, tests, scenes, reviews and anything that needs judgment, at `medium` or `high`.
  - `--model gpt-6.3-astra --effort high`: OpenAI's most capable model (released 2026-12-11). Use it instead of sol at `xhigh`: cross-module or contract changes, hard bugs with an unknown cause, procedural-generation or save code, anything a wrong guess would make expensive. Also use it when the user names Astra, and offer it on the card where sol's quality already fell short (the user picked Astra for Blender-authored 3D assets after sol's graybox devices came out too crude, 2026-12-03). The user chose this split on 2026-12-15 as a trial: after about five Astra runs, show the user their `usage` lines and results against the earlier sol `xhigh` runs, and ask whether to keep, widen or drop it.
  - Why it pays: Astra's credit rates are 4x sol's, but GPT-6.3 Astra gets 3x the plan usage, so it draws about 1.33x sol per token, and OpenAI estimates about the same per message (18-150 against sol's 17-180 per 5 hours on Plus and Business). The user's 5-hour windows confirmed the third. No source states an end date for the 3x. If it ends, Astra costs 4x sol per token: tell the user and return to sol `xhigh`. Its context window is 272k tokens against sol's 500k.
  - `~/.codex/models_cache.json` lists each model's efforts. For 6.3 Astra it adds `low`, `max`, `ultra` (it delegates to its own subagents) and `persistent` (works for hours, up to a day), plus a Fast tier at higher usage. The runner accepts only `medium`, `high` and `xhigh`. The others multiply quota use, so only the user can choose them. One Astra `persistent` session in Codex Desktop used about 400 plan credits and 21% of the weekly limit (2026-12-15).
- With sol or Astra, `--effort` is required; pick it per run from the task's difficulty:
  - `medium`: small well-specified fixes, doc edits, and mechanical work that has to stay on sol. Extra effort only adds thinking time.
  - `high`: ordinary features, bug fixes with a known cause, tests, refactors in one system, reviews.
  - Harder than that: Astra at `high` (above). Use `xhigh`, on either model, only when the user asks for it.
- Wall time follows output volume. Split bulk work across parallel runs with disjoint files, and leave shared fix-ups (such as cross-file links) to one small final run. For docs-only work, say in the brief: no Godot or Blender, run the checks once at the end.
- The first Godot run in a new worktree imports the project from scratch: 47 s measured on 2026-11-29, against 37 s with a copied import cache, too little to be worth seeding.
- The contract tells Codex to run long commands in the foreground without polling, to test with `--test-filter`, and to run the full suite at most once at the end. A report that shows otherwise is a brief or contract problem; raise it.
- Git staging, commits and pushes leave the sandbox. Codex requests them and automatic review (`--approve-for-me`) approves them, so a report listing those escalations is normal. Denied reads of the global Git ignore file are harmless noise.

## Check (key points only)

Trust the report's test results and source quotes. Spend tokens only on what a decision or the user's next step rests on:

- **write, Status LANDED**: run `git log --oneline origin/main -5` and `git diff --stat <first>^..<last>` on the reported commits. Read the diff only where the report lists risks or "Beyond the brief" changes, the stat touches game code the brief did not name, or it touches save code, version constants (`generation_version`, `VERSION`), `core/` contracts or `core/save_scene_catalog.gd`. Then `git fetch` and `git merge --ff-only origin/main` here when this checkout has no unpushed commits.
- **write, Status PR_READY**. Verify the reported PR targets `main` from `codex/<topic>` and relay its link. Keep the worktree for follow-ups and merge only when the user approves.
- **write, BLOCKED or NEEDS_DECISION**: relay the blocker or the decision to the user (an `AskUserQuestion` card for a decision), then resume with the answer.
- **research / read**: check only the one or two claims a decision rests on (open the quoted source, or the cited file:line).
- Relay every player-visible "Beyond the brief" change to the user; Codex decided it without them.
- For a GPT-6.3 Astra run, always read the diff behind every "Beyond the brief" item, and compare the stat with the files the brief named. OpenAI's launch notes say this model is more likely than earlier ones to act beyond the request or continue past warnings.
- Tell the user which points you checked and that the rest is Codex's report, unchecked. Pass on its hands-on checklist as the playground handoff.

## Clean up

After a write task lands on `main`, its PR merges, or the task is abandoned, run `git worktree remove .godot/agent-work/<topic>` and `git branch -D codex/<topic>`. These are yours to remove because the script created them. Leave other worktrees alone.

## Troubleshooting

- `codex-task: Codex CLI not found`: the user must install or open the Codex desktop app once.
- Sign-in errors in the log: the user fixes them in the Codex app.
- Quota (usage limit) error in the log: tell the user, take the reset time from the error (fall back to 5 hours), call `request_keep_awake`, and schedule a one-shot `CronCreate` at the reset plus 5 minutes. On wake, resume the run with the same `--topic` and `--landing`, `--resume <session id>` and a new `--out-dir`; past 150k tokens, start a fresh run whose brief quotes the progress so far. The user's approval of the task covers this resume. This session and the app must stay open. The runner does not detect the error yet: record its exact text here the first time it appears, so `codex-task.py` can learn to parse it.
- Out-of-credits error in the log: `ERROR: Your workspace is out of credits. Add credits to continue.` (first seen 2026-12-11, gpt-6.2-astra, after 2,115 tokens; exit 1). It has no reset time, so don't schedule a retry. Tell the user: they add credits, or the task comes back to Claude. The worktree and its local commits stay intact for whoever continues.
- A sandbox or approval denial in the report: tell the user the exact command. Never add `--dangerously-bypass-approvals-and-sandbox`.
