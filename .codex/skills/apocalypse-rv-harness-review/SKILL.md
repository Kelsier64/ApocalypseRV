---
name: apocalypse-rv-harness-review
description: Review ApocalypseRV's agent instructions, tools, hooks and workflows only when the user requests a harness audit, comparison or improvement review. Use the lead skill for routine discussion and the harness skill for settled edits.
---

# Review the harness

Use the [lead criteria](../apocalypse-rv-lead/SKILL.md#goal). Start with the user's focus. Review only, unless the user also authorizes changes. Do not start other agents for a routine review.

## Find evidence locally

1. Read the [shared ledger](../../../.claude/skills/harness-review/ledger.md). Check Codex and Both decisions and any relevant Claude findings. Reopen an adopted or rejected idea only with new evidence. Explain what changed.
2. Read recent fixes in Git and relevant entries in [ISSUES.md](../../../ISSUES.md). Look for a task that stalled, repeated work, a missed caller, misleading instructions or a check that failed to catch a real mistake. Compare direct and delegated instructions with the owning script. Read the other harness only for the requested comparison or a shared rule.
3. Measure the affected path. Use the existing session context, `uv run scripts/agent/sync-skills.py --check`, `git-hooks.tests.py`, `hooks.tests.py` or `codex-task.tests.py` under `scripts/agent/` as appropriate. Separate fixture results from real session behavior. Check the actual staged snapshot in a disposable repo. Distinguish hook discovery, trust, delivery and blocking. Avoid full game runs for instructions alone.

## Check current guidance

Use official OpenAI documentation for the relevant Codex surface. Check the [changelog](https://learn.chatgpt.com/docs/changelog) for relevant changes since the Codex coverage entry, including gaps, limited to the previous month. Verify a claim against the installed client when it affects a decision. Say which versions, sources and surfaces you could not check.

## Recommend and follow through

Report at most five proposals in the user's language, most useful first. Give a file and line, a measurement or an observed failure, a concrete edit, the gain, cost and verification plan. Briefly identify ideas discarded and why. Prefer a shared check over repeating instructions.

For decisions still open, use the available question tool with one choice per proposal (adopt, defer or reject). Respect earlier answers. A read-only review ends with recommendations. For authorized changes, use the [harness skill](../apocalypse-rv-harness/SKILL.md), test the affected path and record decisions in the same change. Append scope, outcome and a short reason to the shared ledger. Update only Codex coverage with the date, sources checked and gaps. Leave Claude coverage intact.
