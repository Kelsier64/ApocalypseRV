---
name: apocalypse-rv-harness
description: Maintain ApocalypseRV agent instructions, project skills, hooks, delegation, and tool settings. Use when editing CLAUDE.md, AGENTS.md, .claude, .codex, .mcp.json, or shared checks under scripts/agent/.
---

# ApocalypseRV Harness Maintenance

<!-- claude-only: layout -->
Keep persistent Claude Code guidance in [CLAUDE.md](../../../CLAUDE.md), native hooks in `.claude/settings.json`, and the Blender MCP configuration in `.mcp.json`. The MCP is disabled for both agents: `disabledMcpjsonServers` in `.claude/settings.json` and `enabled = false` in `.codex/config.toml`. Keep the `mcp-for-blender` pin the same in both files. Keep project skills under `.claude/skills/`. Invoke them with `Skill` when the task calls for the workflow. Keep `lead`, `agy`, `codex`, and `apocalypse-rv-harness-review` as project skills. `apocalypse-rv-harness-review` runs only when the user asks for it (`/apocalypse-rv-harness-review` or in words) and records decisions in the shared ledger.

Follow [Claude delegation](../../../CLAUDE.md#delegation) for the `AskUserQuestion` decision card, the `codex` skill, and `start_session`. Read Codex guidance when shared changes or a delegated task depend on it.

`agy` is paused at the user's request. When the user turns it back on, remove its `Skill(agy)` deny rule and its `skillOverrides` entry in `.claude/settings.json`, and ask whether images stay with Codex or go to the `agy` skill in the Delegation table.

After a Codex CLI update, compare `codex exec --help` with `cli_args` in [codex-task.py](../codex/scripts/codex-task.py), run `uv run .claude/skills/codex/scripts/codex-task.tests.py`, and look for deprecation warnings at the top of the next run's `codex.log`. The offline tests use a fake CLI and cannot catch a changed flag.

`skillOverrides` also hides account skills this project does not use, to keep them out of the always-loaded skill list. They stay available to the user as slash commands. `includeGitInstructions` is off because the built-in Git instructions contradict the project's Git section.
<!-- /claude-only -->

The [review ledger](../../../.claude/skills/apocalypse-rv-harness-review/ledger.md) is shared. The two Codex-native workflows in `NATIVE` in [skill_sync.py](../../../scripts/agent/skill_sync.py) are edited under `.codex/skills/`. The sync check validates their presence and metadata. All other Codex skill files must come from the generator.

## Skill names

A skill with the `apocalypse-rv-` prefix belongs to this project. A skill without it (`lead`, `codex`, `agy`) is generic: the user copies its folder into other projects as it is, so it must work there unchanged.

- Keep project names, paths, documents, tools, and assumptions such as "a solo Godot project" out of a generic skill, its scripts and its `codex.md`. Put them in the agent entry points, a prefixed skill, or [codex-project.py](../../../.claude/codex-project.py) for the `codex` runner. After editing that file, run `uv run scripts/agent/codex-project.tests.py`.
- The staged check blocks the project or engine name, a path that exists in this repository, and a link out of the skill folder. It cannot see an unstated assumption: reread a generic skill after editing it and ask whether each line holds in another repository.
- Name a new skill by this rule, and use the same name for Claude and Codex. To make a prefixed skill generic, first move its project content out, then rename it.

## Edit paired skills

Edit the canonical `SKILL.md` under `.claude/skills/`. Keep shared instructions in the Markdown body and a description that says when to use the skill. Put Claude-specific prose in standalone `<!-- claude-only: topic -->` and `<!-- /claude-only -->` blocks. For a Codex replacement, add a block with the same topic in the adjacent `codex.md`, using `<!-- codex-only: topic -->` and `<!-- /codex-only -->`. Use unique topics across the skill and its references. An empty Claude block provides an insertion point for a Codex-only paragraph. Claude reads the canonical skill directly, so it sees its own prose and the shared instructions.

Use linked `references/` files for conditional procedures and detailed background. The generator renders the skills in [`PAIRS`](../../../scripts/agent/skill_sync.py) under the same name and copies reference files. After editing, run `uv run scripts/agent/sync-skills.py` and stage the source and generated changes together. Remove any obsolete generated files the command reports. [Git pre-commit](../../../.githooks/pre-commit) runs `check-staged.py` against the index. [Changes CI](../../../.github/workflows/changes.yml) compares the checked-out index with the PR or push base. [Skills CI](../../../.github/workflows/skills.yml) checks the checkout.

## Maintain the harness

- Put persistent rules, project layout, and working defaults in the agent entry points. Put a recurring mistake in the most specific applicable skill first. Write harness instructions in English. The [docs skill](../apocalypse-rv-docs/SKILL.md) covers project documentation.
- Put reusable tools under `scripts/` with a command-line entry point. Use [session-context.py](../../../scripts/agent/session-context.py) for live versions, counts, Git state, and executable discovery.
- Use hooks for rules that need enforcement. A failure should explain the correction. Claude's hooks in `.claude/settings.json` use uv to run `session-context.py`, `guard-edit.py`, and `check-staged.py`. The edit prefilter skips unrelated payloads. A check failure exits 2 to block the edit or commit. The commit hook runs the checker of the checkout being committed, so a worktree is checked by its own rules, and skips other repositories.
- This repository leaves native Codex hooks off. The client can discover enabled hooks while marking them untrusted. Keep the explicit steps in [AGENTS.md](../../../AGENTS.md) and the Git hook. Use the [isolated probe](../../../README.md#codex-hook-probe) to verify actual context delivery and blocking before enabling any event.
- Apply shared changes to both Claude's Hard Rules and Git sections and Codex's Project rules as applicable. [check-staged.py](../../../scripts/agent/check-staged.py) warns when a commit edits a shared section in only one file.

Run `uv run scripts/agent/check-docs.py <changed Markdown paths>` and search for stale names, paths and tool references. For Git hooks, run `uv run scripts/agent/git-hooks.tests.py`. For the Godot launcher, run `uv run scripts/agent/launch-godot.tests.py`. For Claude hooks and the isolated Codex probe, run `uv run scripts/agent/hooks.tests.py`. It exercises Claude's hook commands, allowed and blocked payloads, failure exits, and latency. Check that session context prints from the root and a subdirectory. Verify new or renamed skills in a fresh session.
