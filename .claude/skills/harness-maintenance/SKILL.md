---
name: harness-maintenance
description: Maintain ApocalypseRV agent instructions, project skills, hooks, delegation, and tool settings. Use when editing CLAUDE.md, AGENTS.md, .claude, .codex, .mcp.json, or shared checks under scripts/agent/.
---

# ApocalypseRV Harness Maintenance

<!-- claude-only: layout -->
Keep persistent Claude Code guidance in [CLAUDE.md](../../../CLAUDE.md), native hooks in `.claude/settings.json`, and the live Blender MCP configuration in `.mcp.json`. Keep project skills under `.claude/skills/`. Invoke them with `Skill` when the task calls for the workflow. Keep `lead`, `agy`, `codex`, and `harness-review` as project skills. `harness-review` runs only when the user asks for it (`/harness-review` or in words) and records decisions in the shared ledger.

Follow [Claude delegation](../../../CLAUDE.md#delegation) for the `AskUserQuestion` decision card, the `codex` skill, and `start_session`. Read Codex guidance when shared changes or a delegated task depend on it.
<!-- /claude-only -->

The [review ledger](../../../.claude/skills/harness-review/ledger.md) is shared. The two Codex-native workflows in `NATIVE` in [skill_sync.py](../../../scripts/agent/skill_sync.py) are edited under `.codex/skills/`. The sync check validates their presence and metadata. All other Codex skill files must come from the generator.

## Edit paired skills

Edit the canonical `SKILL.md` under `.claude/skills/`. Keep shared instructions in the Markdown body and a description that says when to use the skill. Put Claude-specific prose in standalone `<!-- claude-only: topic -->` and `<!-- /claude-only -->` blocks. For a Codex replacement, add a block with the same topic in the adjacent `codex.md`, using `<!-- codex-only: topic -->` and `<!-- /codex-only -->`. Use unique topics across the skill and its references. An empty Claude block provides an insertion point for a Codex-only paragraph. Claude reads the canonical skill directly, so it sees its own prose and the shared instructions.

Use linked `references/` files for conditional procedures and detailed background. The generator uses the [pair mapping](../../../scripts/agent/skill_sync.py), preserves each skill name, copies reference files, and adapts relative Markdown links between paired skills. After editing, run `uv run scripts/agent/sync-skills.py` and stage the source and generated changes together. Remove any obsolete generated files the command reports. [Git pre-commit](../../../.githooks/pre-commit) runs `check-staged.py` against the index. [Changes CI](../../../.github/workflows/changes.yml) compares the checked-out index with the PR or push base. [Skills CI](../../../.github/workflows/skills.yml) checks the checkout.

## Maintain the harness

- Put persistent rules, project layout, and working defaults in the agent entry points. Put a recurring mistake in the most specific applicable skill first. Write harness instructions in English. The [docs skill](../docs-maintenance/SKILL.md) covers project documentation.
- Put reusable tools under `scripts/` with a command-line entry point. Use [session-context.py](../../../scripts/agent/session-context.py) for live versions, counts, Git state, and executable discovery.
- Use hooks for rules that need enforcement. A failure should explain the correction. Claude's hooks in `.claude/settings.json` use uv to run `session-context.py`, `guard-edit.py`, and `check-staged.py`. The edit prefilter skips unrelated payloads. A check failure exits 2 to block the edit or commit.
- Codex has no project hooks. In Codex 0.172 its shell and file edits run through the `exec` tool, so `Bash` and `apply_patch` PreToolUse matchers never fired, and the SessionStart hook did not add context. [AGENTS.md](../../../AGENTS.md) therefore has Codex run `session-context.py` at the start and `check-staged.py` before each commit, which also catches Label3D/TextMesh in staged game files. Re-add a Codex hook only after a real Codex session shows it firing.
- Apply shared changes to both Claude's Hard Rules and Git sections and Codex's Project rules as applicable. [check-staged.py](../../../scripts/agent/check-staged.py) warns when a commit edits a shared section in only one file.

Run `uv run scripts/agent/check-docs.py <changed Markdown paths>` and search for stale names, paths and tool references. For Git hooks, run `uv run scripts/agent/git-hooks.tests.py`. For Claude hooks, run `uv run scripts/agent/hooks.tests.py`. It exercises Claude's hook commands, allowed and blocked payloads, failure exits, and latency. Check that session context prints from the root and a subdirectory. Verify new or renamed skills in a fresh session.
