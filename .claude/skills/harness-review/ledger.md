# Harness review ledger

Read and updated by the [harness-review skill](SKILL.md). One row per proposal; keep each reason to one line.

- Last review: 2026-12-15 (focus: hooks)
- Changelog covered: 2.1.328 to 2.1.347
- Left unread: changelog 2.1.2xx to 2.1.327 (2026-09-15 to 11-30), the last third of the hooks reference, Anthropic engineering posts

| Date | Proposal | Decision | Reason |
|---|---|---|---|
| 2026-12-15 | SessionStart reports the latest CI run on main and makes an unreadable local report actionable | Adopted | Old-format report hid that the last full local run was 148 commits and 13 days behind |
| 2026-12-15 | SessionStart failure prints a notice on stdout and exits 0 so Claude sees it | Adopted | Exit 2 on SessionStart shows stderr to the user only; Claude lost live context silently |
| 2026-12-15 | Replace the `*commit*` bash prefilter with the hook `if` field | Dropped in audit | Saves ~90 ms per Bash call; `git -C <dir> commit` would miss and `if` is best-effort |
| 2026-12-15 | Stop hook quality gate | Dropped in audit | Commit gate already runs at task end; full tests take ~10 min; Stop loops reported |
| 2026-12-15 | PostToolUse GDScript parse check after `.gd` edits | Dropped in audit | ~1 s per edit; 76/1488 local runs hit parse errors, none since 2026-11-18 |
| 2026-12-15 | Run Anthropic's prompt audit inside the review; one research subagent on the last month of Anthropic posts and changelog features; drop community research | Adopted | Research found 0 adoptable items and missed the claude.dev/blog posts; the audit covers instruction text |
| 2026-12-15 | Unify visual verification on AGENTS.md: screenshots for visual changes, playgrounds only when asked or judged through play | Adopted | Prompt audit flagged CLAUDE.md and AGENTS.md disagreeing on visual-only changes |
