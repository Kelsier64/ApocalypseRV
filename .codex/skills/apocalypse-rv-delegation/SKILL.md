---
name: apocalypse-rv-delegation
description: Plan, brief and verify explicitly requested subagent work in ApocalypseRV. Use when the user asks for delegation, a separate reviewer or parallel agents. A large task alone does not authorize spawning agents.
---

# Delegate a settled task

The lead owns design decisions, the shared checkout, integration, landing and user communication. Follow the [project rules](../../../AGENTS.md) and the current session's limits on agents. Reuse decisions already made. If a handoff would cost more than the work, keep it local unless the user requested a specific split.

## Choose boundaries

- Use a read-only agent for independent investigation or review. Give it a narrow question, evidence to check and a stopping condition. A reviewer reports reproducible findings with paths and lines.
- Parallelize writes only when each task owns distinct files. Reserve shared contracts, generated outputs, imports and final integration for one owner. Serialize dependent changes and avoid simultaneous Godot imports in a checkout.
- Use only a user-approved worktree or landing choice. For same-checkout helpers, forbid staging, committing, pushing, switching branches or cleaning up other sessions' files. If the user requested isolated work, follow the worktree rules before starting. Never silently create another checkout.
- Treat an incoming [codex-task.py](../../../.claude/skills/codex/scripts/codex-task.py) contract as binding. Preserve its topic, landing choice and session on resume. Do not delegate recursively.

## Give each helper a short brief

Include the goal and user decisions, starting revision and relevant files, allowed edits and exclusions, dependencies and shared interfaces, expected evidence, tests and stop conditions. Ask for changed paths, results, assumptions, unexpected behavior changes, unresolved risks and anything unverified. Stop for an incompatible contract, overlapping edits or a design choice.

## Integrate

Inspect the combined diff and resolve conflicts in ownership before continuing. Check all callers with the [test workflow](../apocalypse-rv-tests/SKILL.md), rerun checks covering the combined behavior and inspect representative captures for visual changes. Report remaining hands-on checks. Stage only owned paths, verify the index and land once under the agreed workflow. If helpers are unavailable, explain the limitation and complete independent work locally.
