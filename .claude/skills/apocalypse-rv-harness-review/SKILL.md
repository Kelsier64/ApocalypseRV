---
name: apocalypse-rv-harness-review
description: Run Anthropic's prompt audit on this repository's instructions, research the last month of Anthropic guidance and Claude Code features, measure the hooks and scripts the audit skips, and propose prioritized improvements for the user to choose. Run only when the user asks for a harness review, by /apocalypse-rv-harness-review or in words; never on your own initiative, and not for routine harness edits (apocalypse-rv-harness) or discussion (lead).
argument-hint: "[focus, e.g. hooks or skills]"
---

# Harness review

Find what would raise agent results in this repository's Claude Code harness and propose those changes. Judge each proposal by the [lead skill's goal](../lead/SKILL.md#goal), not by conformance to a source. Edit nothing until the user approves.

Focus for this run: $ARGUMENTS (empty means the whole harness).

## 1. Read the ledger

Read [ledger.md](ledger.md). Use the Claude coverage entry for the research window. Check Claude and Both decisions and any Codex findings that affect shared tools. Research the current docs, the focus, and only the last month of changes: what changed since the last review and what the last run left unread (ledger header), both cut off at one month back. On the first run (no last review), take the current docs as the baseline and the changelog of the last month. Do not raise a rejected or adopted proposal again unless a new source or a measured problem changes the case; say what changed.

## 2. Research, then audit the instructions

First start one `claude-code-guide` subagent with `model: "sonnet"` in the background. Its sources:

- Anthropic posts from the last month on agent harnesses (instructions, skills, hooks, subagents, verification, context) on `claude.dev/blog`, `claude.com/resources/articles` and `anthropic.com/engineering`. Read each relevant post in full.
- New hook, settings, skill and subagent features in the Claude Code changelog after the ledger's covered range.

Brief it with the ledger's header, the Claude Code version this session runs (the path of the running `claude.exe` holds it; `claude --version` may be an older CLI on PATH), the focus, every ledger proposal with its decision, and an inventory of this harness so it skips what is already done or decided. Build the inventory from each skill's `description`, the first docstring line of each `scripts/agent/*.py`, and one line each for `CLAUDE.md`, `AGENTS.md`, the hooks in `.claude/settings.json`, `.mcp.json` and `.codex/`. Tell it the prompt audit below covers dated wording in the instruction files, so it reports features and practices instead. Ask for at most 12 findings, newest and most consequential first, each with the claim, the source URL and date, and the mechanism (why it helps), and a list of what it did not read. No page dumps.

While it runs, invoke the bundled `claude-api` skill with the argument `prompt-audit` and follow its guide yourself (it allows no subagent). It covers `CLAUDE.md`, `AGENTS.md` and the skills, reads no settings, hook or MCP files, and runs nothing. Skip it when the focus excludes instruction text, such as `hooks`.

## 3. Measure what the audit skips

Compare each research finding with the harness as it runs, and measure what the prompt audit does not read: the hooks in `.claude/settings.json` (timings from `uv run scripts/agent/hooks.tests.py`, the output of `uv run scripts/agent/session-context.py`), the checks in `scripts/agent/`, `.mcp.json`, `.codex/config.toml`, `ISSUES.md`, the user's memory index, and the git log of harness fixes. Measure instead of guessing when a finding's value depends on it.

Drop a finding the harness already covers, one that does not fit a solo Godot project with Codex as a second agent, and one whose cost exceeds what it pays. A change to a shared rule must also reach `AGENTS.md`; follow the [apocalypse-rv-harness skill](../apocalypse-rv-harness/SKILL.md).

## 4. Report

Report in the user's language, most important first, at most 7 proposals drawn from the research, the measurements and the prompt audit's findings that warrant a change. For each:

- **Recommendation** with its source: a link, a measurement, or the audit pattern.
- **Current state** with `file:line` evidence.
- **Change**: the concrete draft text or diff.
- **Gain and cost**.

Then one line listing the findings you checked and dropped, with the reason, and the audit's flagged items that need the user's decision. Then ask with `AskUserQuestion`, one single-select question per proposal, at most four questions per call (seven proposals take two calls). Options: Adopt with the draft in its preview, Defer, Reject. Previews do not show on multiSelect questions. A reason the user types under Other goes to the ledger; without one, record "no reason given".

## 5. Apply and record

Apply the adopted proposals with the apocalypse-rv-harness skill, routed by [CLAUDE.md Delegation](../../../CLAUDE.md#delegation); a large change gets the usual PR card. Update only the Claude coverage entry and append rows scoped to Claude or Both. Include the date, the changelog range the research covered and what it left unread, each proposal as adopted, rejected or deferred, and each finding dropped in the audit (Dropped in audit) so later runs skip it, all with one-line reasons. Commit and push per [CLAUDE.md Git](../../../CLAUDE.md#git).
