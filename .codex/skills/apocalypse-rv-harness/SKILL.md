---
name: apocalypse-rv-harness
description: Maintain ApocalypseRV Codex instructions, project skills, hooks, and tool settings. Use when editing AGENTS.md, .codex/skills, .codex, or shared agent checks.
---

# ApocalypseRV Codex Harness

- Keep persistent Codex guidance in [AGENTS.md](../../../AGENTS.md), situational workflows in `.codex/skills/`, and native hooks and tool settings in `.codex/`. Put live versions, counts, and Git state in [session-context.ps1](../../../scripts/agent/session-context.ps1).
- Give each skill a description that says when to use it. Store conditional procedures in linked `references/` files. Keep skills self-contained with repo code and neutral project guides for shared facts.
- Keep executable project tools under `scripts/` with a normal command-line entry point. Put a recurring mistake in the most specific applicable skill first. Use a hook for a rule that needs enforcement and make its failure explain the correction.
- For a delegated write run, pass the user's choice as `-Landing main` or `-Landing pr` to [codex-task.ps1](../../../scripts/agent/codex-task.ps1). Resume with the same topic, session ID and landing choice. The wrapper checks a per-session record in the topic worktree's ignored `.godot/` directory. Start a fresh run with an explicit choice if that record is unavailable.
- `AGENTS.md` "Project rules" mirrors `CLAUDE.md` "Hard Rules" and "Git". Carry a change to one into the other when it applies to both. [check-staged.ps1](../../../scripts/agent/check-staged.ps1) warns when a commit changes one side only.
- Write harness instructions in English, player-facing text in English, and project docs in English, except `GDD.md` and `docs/plans/`, which are in Traditional Chinese for the user.

Run [check-docs.ps1](../../../scripts/agent/check-docs.ps1) on changed Markdown. Search affected guidance for stale skill names, paths, and tool references. For hook changes, exercise representative allowed and blocked payloads. Check that live context prints from the repo root and a subdirectory. Check new or renamed skill discovery in a fresh Codex chat.

When changing the delegation wrapper, run [codex-task.tests.ps1](../../../scripts/agent/codex-task.tests.ps1). It checks the generated instructions and resume validation offline.
