# Harness review ledger

Shared by [Claude](SKILL.md) and [Codex](../../../.codex/skills/apocalypse-rv-harness-review/SKILL.md). Update only your coverage entry. Keep one row per decision and use Claude, Codex or Both for scope.

## Claude coverage

- Last review: 2026-12-15 (focus: hooks)
- Changelog covered: 2.1.328 to 2.1.347
- Left unread: changelog 2.1.2xx to 2.1.327 (2026-09-15 to 11-30), the last third of the hooks reference, Anthropic engineering posts

## Codex coverage

- Last review: 2026-12-15 (project comparison and hooks)
- Read: local Codex 0.172.0, project history and the OpenAI hooks guide. The monthly changelog is still unread.

## Decisions

| Date | Scope | Proposal | Decision | Reason |
|---|---|---|---|---|
| 2026-12-22 | Claude | Cap repeated validation in CLAUDE.md: selected tests once after the last edit, full suite left to CI unless `apocalypse-rv-tests` calls for it | Adopted | [Opus 5.6 guide](https://claude.dev/blog/getting-the-most-out-of-opus-5-6/): the model checks more by default. Its "full suite once at the end" was not copied: a local full run takes 10 to 12 minutes and CI repeats it. |
| 2026-12-22 | Both | List mismatches between reference views and wrapper dimensions before modeling | Adopted | Same guide: better at reading drawings and finding inconsistencies between them |
| 2026-12-22 | Claude | Fresh-subagent critique with a blind old/new comparison, two rounds at most, before the final captures of a new building or major redesign | Deferred | Same guide. Try it once on the next new building, then decide whether it goes in the 3D scenes skill. |
| 2026-12-22 | Claude | Hide unrelated account skills with `skillOverrides`, turn off `includeGitInstructions`, shorten CLAUDE.md and the SessionStart test line | Adopted | A headless session start fell from about 50,800 to 45,900 tokens. Project `enabledPlugins` does not hide account-synced plugins. |
| 2026-12-16 | Both | Freeze loose prop roots for static scene review and check small prop fit directly | Adopted | The repair kit fell through the preview floor and produced 16 false collision hits. Freezing removed all hits. The probe tolerance is 0.25 m. |
| 2026-12-15 | Both | SessionStart reports the latest CI run on main and makes an unreadable local report actionable | Adopted | Old-format report hid that the last full local run was 148 commits and 13 days behind |
| 2026-12-15 | Claude | SessionStart failure prints a notice on stdout and exits 0 so Claude sees it | Adopted | Exit 2 on SessionStart shows stderr to the user only; Claude lost live context silently |
| 2026-12-15 | Claude | Replace the `*commit*` bash prefilter with the hook `if` field | Dropped in audit | Saves ~90 ms per Bash call; `git -C <dir> commit` would miss and `if` is best-effort |
| 2026-12-15 | Both | Stop hook quality gate | Dropped in audit | Commit gate already runs at task end; full tests take ~10 min; Stop loops reported |
| 2026-12-15 | Both | PostToolUse GDScript parse check after `.gd` edits | Dropped in audit | ~1 s per edit; 76/1488 local runs hit parse errors, none since 2026-11-18 |
| 2026-12-15 | Claude | Run Anthropic's prompt audit inside the review; one research subagent on the last month of Anthropic posts and changelog features; drop community research | Adopted | Research found 0 adoptable items and missed the claude.dev/blog posts; the audit covers instruction text |
| 2026-12-15 | Both | Unify visual verification on AGENTS.md: screenshots for visual changes, playgrounds only when asked or judged through play | Adopted | Prompt audit flagged CLAUDE.md and AGENTS.md disagreeing on visual-only changes |
| 2026-12-15 | Both | Git pre-commit and CI checks | Adopted | Check the actual index even for clients without agent hooks. |
| 2026-12-15 | Both | Share interface coverage rules and report additional behavior changes | Adopted | A filtered test missed a playground caller in f622ec6e. |
| 2026-12-15 | Codex | Local measurements first and one shared review ledger | Adopted | Prior external research duplicated effort and produced no adopted recommendations. |
| 2026-12-15 | Codex | Probe native hooks before enabling them | Adopted | A disposable project exposed three enabled but untrusted events. Verify delivery and enforcement separately. |
| 2026-12-15 | Codex | Explicit delegation with isolated ownership and integration checks | Adopted | Keep design decisions and final verification with the lead. |
