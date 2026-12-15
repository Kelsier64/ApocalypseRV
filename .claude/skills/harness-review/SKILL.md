---
name: harness-review
description: Research official Anthropic and community guidance for Claude Code harnesses, audit this repository's harness against it, and propose prioritized improvements for the user to choose. Run only when the user asks for a harness review, by /harness-review or in words; never on your own initiative, and not for routine harness edits (harness-maintenance) or discussion (lead).
argument-hint: "[focus, e.g. hooks or skills]"
---

# Harness review

Find what Anthropic and experienced practitioners now recommend for a Claude Code harness, compare it with this repository, and propose the changes that would raise agent results here. Judge each proposal by the [lead skill's goal](../lead/SKILL.md#goal), not by conformance to a source. Edit nothing until the user approves.

Focus for this run: $ARGUMENTS (empty means the whole harness).

## 1. Read the ledger

Read [ledger.md](ledger.md): the date of the last review, the changelog range it covered, what it left unread, and every past proposal with its decision. Research the current docs, the focus, and only the last month of changes: what changed since the last review and what the last run left unread (ledger header), both cut off at one month back. On the first run (no last review), take the current docs as the baseline and the changelog of the last month. Do not raise a rejected or adopted proposal again unless a new source or a measured problem changes the case; say what changed.

## 2. Research in parallel

Start two subagents in one message, both with `model: "sonnet"`:

- `claude-code-guide` for official sources: the Claude Code docs (best practices, memory, skills, hooks, settings, permissions, subagents, MCP), the Claude Code changelog after the ledger's covered range, and Anthropic engineering posts on agents and context engineering.
- `general-purpose` for community practice: write-ups with concrete evidence (measurements, before and after, public repositories) from authors with a public track record.

Brief each with the ledger's header (date, covered range, what was left unread), the Claude Code version this session runs (the path of the running `claude.exe` holds it; `claude --version` may be an older CLI on PATH), the focus, every ledger proposal with its decision, and an inventory of this harness so they skip what is already done or decided. Build the inventory from each skill's `description`, the first docstring line of each `scripts/agent/*.py`, and one line each for `CLAUDE.md`, `AGENTS.md`, the hooks in `.claude/settings.json`, `.mcp.json` and `.codex/`. Ask for at most 12 findings, newest and most consequential first, each with the claim, the source URL and date, and the mechanism (why it helps). Community findings also say whether the official docs agree, contradict or are silent. Ask each to list what it did not read. No page dumps.

## 3. Audit this repository

Compare each finding with the harness as it runs: `CLAUDE.md`, `AGENTS.md`, `.claude/settings.json` and its hooks, `.claude/skills/` (descriptions, size, what loads when), `scripts/agent/`, `.mcp.json`, `ISSUES.md` and the user's memory index. Measure instead of guessing when a finding's value depends on it: file sizes, hook timings from `uv run scripts/agent/hooks.tests.py`, the git log.

Drop a finding the harness already covers, one that does not fit a solo Godot project with Codex as a second agent, and one whose cost exceeds what it pays. A change to a shared rule must also reach `AGENTS.md`; follow the [harness-maintenance skill](../harness-maintenance/SKILL.md).

## 4. Report

Report in the user's language, most important first, at most 7 proposals. For each:

- **Recommendation** with source links; mark community-only ones.
- **Current state** with `file:line` evidence.
- **Change**: the concrete draft text or diff.
- **Gain and cost**.

Then one line listing the findings you checked and dropped, with the reason. Then ask with `AskUserQuestion`, one single-select question per proposal, at most four questions per call (seven proposals take two calls). Options: Adopt with the draft in its preview, Defer, Reject. Previews do not show on multiSelect questions. A reason the user types under Other goes to the ledger; without one, record "no reason given".

## 5. Apply and record

Apply the adopted proposals with the harness-maintenance skill, routed by [CLAUDE.md Delegation](../../../CLAUDE.md#delegation); a large change gets the usual worktree card. Update the ledger: the date, the changelog range the research covered and what it left unread, each proposal as adopted, rejected or deferred, and each finding dropped in the audit (Dropped in audit) so later runs skip it, all with one-line reasons. Commit and push per [CLAUDE.md Git](../../../CLAUDE.md#git).
