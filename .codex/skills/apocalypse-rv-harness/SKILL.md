---
name: apocalypse-rv-harness
description: Maintain ApocalypseRV Codex instructions, project skills, hooks, and tool settings. Use when editing AGENTS.md, .codex/skills, .codex, or shared agent checks.
---

# ApocalypseRV Codex Harness

- Keep persistent Codex guidance in [AGENTS.md](../../../AGENTS.md), situational workflows in `.codex/skills/`, and native hooks and tool settings in `.codex/`. Put live versions, counts, and Git state in [session-context.py](../../../scripts/agent/session-context.py).
- Give each skill a description that says when to use it. Store conditional procedures in linked `references/` files. Keep skills self-contained with repo code and neutral project guides for shared facts.
- Keep executable project tools under `scripts/` with a normal command-line entry point. Put a recurring mistake in the most specific applicable skill first. Use a hook for a rule that needs enforcement and make its failure explain the correction.
- For a delegated write run, pass the user's choice as `--landing main` or `--landing pr` to [codex-task.py](../../../scripts/agent/codex-task.py). Resume with the same topic, session ID and landing choice. The wrapper checks a per-session record in the topic worktree's ignored `.godot/` directory. Start a fresh run with an explicit choice if that record is unavailable.
- `AGENTS.md` "Project rules" mirrors `CLAUDE.md` "Hard Rules" and "Git". Carry a change to one into the other when it applies to both. [check-staged.py](../../../scripts/agent/check-staged.py) warns when a commit changes one side only.
- Write harness instructions in English, player-facing text in English, and project docs in English, except `GDD.md` and `docs/plans/`, which are in Traditional Chinese for the user.

Run [check-docs.py](../../../scripts/agent/check-docs.py) on changed Markdown. Search affected guidance for stale skill names, paths, and tool references. For hook changes, run `uv run scripts/agent/hooks.tests.py`. It checks both launchers, blocked and allowed payloads, failure exit codes, and latency. Check that live context prints from the repo root and a subdirectory. Check new or renamed skill discovery in a fresh Codex chat.

When changing the delegation wrapper, run [codex-task.tests.py](../../../scripts/agent/codex-task.tests.py). It checks the generated instructions and resume validation offline.
