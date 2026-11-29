---
name: apocalypse-rv-docs
description: Maintain ApocalypseRV README.md, GDD.md, architecture.md, and project docs. Use when editing docs, when a design is decided or changed, when a code change makes a document stale, or when a plan starts or finishes.
---

# ApocalypseRV Docs

Use [docs/README.md](../../../docs/README.md) as the index. Give each fact one home and link to it elsewhere.

| Content | Location |
| --- | --- |
| Setup, controls, and terminal commands | `README.md` |
| Design intent, player-facing rules, undecided ideas (section 9) | `GDD.md` |
| Cross-module contracts, responsibilities, scene tree, and state ownership | `architecture.md` |
| One system's current features, tuning, and contracts | `docs/systems/<system>.md` |
| Authoring and operations workflows | `docs/guides/` |
| Open plans, pending playtests, and backlog | `docs/plans/` |
| Unfixed bugs and rebuild failures | `ISSUES.md` |
| Research, style targets, and concepts | `docs/reference/` |
| Asset provenance and rebuild parameters | The asset's own `README.md` |

System files use the sections `Features`, `Rules and values`, and `Implementation contracts`. Link source and playgrounds from the feature list. Add a new file and index row for a new top-level system.

- Read the matching system file before changing its code. Update stale rules, values, or contracts in the same change. Record settled design in the GDD and current implemented behavior in its system file.
- In [the plan index](../../../docs/plans/README.md), add work that still needs hands-on confirmation to [pending hands-on checks](../../../docs/plans/README.md#待人工驗收) and remove the row after the user confirms. Put deferred work under [backlog](../../../docs/plans/README.md#待辦). Use an undated plan file and a row under [active plans](../../../docs/plans/README.md#進行中) for multi-session work. When a plan finishes, move open items and remove the completed plan and its row.
- Add or extend an entry in [ISSUES.md](../../../ISSUES.md) for a bug left open. Remove its entry in the fixing commit.
- Write `GDD.md` and `docs/plans/` in Traditional Chinese, because the user reads them. Write every other doc (`docs/systems/`, `docs/guides/`, `docs/README.md`, `architecture.md`, `ISSUES.md`, READMEs) in English. Describe the current state. Replace stale sentences in place and link to code for changing values and versions. Keep test and playtest notes in the commit or PR, with full logs and captures under `.godot/`.

Run [check-docs.ps1](../../../scripts/agent/check-docs.ps1) with the changed Markdown paths. It checks relative links and the docs layout. Confirm behavioral claims against code.
