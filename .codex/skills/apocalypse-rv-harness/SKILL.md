---
name: apocalypse-rv-harness
description: Maintain ApocalypseRV Codex instructions, project skills, hooks, and tool settings. Use when editing AGENTS.md, .codex/skills, .codex, or shared agent checks.
---

# ApocalypseRV Codex Harness

- Keep persistent Codex instructions in `AGENTS.md`, reusable workflows in `.codex/skills/`, and native hooks and tool settings in `.codex/`.
- `AGENTS.md` "Project rules" mirrors `CLAUDE.md` "Hard Rules" and "Git". Carry a change to one into the other when it applies to both; `check-staged.ps1` warns when a commit changes one side only.
- Keep executable project tools under `scripts/`. Give each tool a normal command-line entry point so agents, developers, and CI can run it independently.
- Keep Codex guidance self-contained. Use project code and neutral guides for shared facts. Scope broad searches to the relevant game directories and Codex harness files.
- Keep Markdown instructions in English, player-facing text in English, and project docs in Traditional Chinese.

Run `scripts/agent/check-docs.ps1` on changed Markdown. For hook changes, run each configured command with representative allowed and blocked payloads. Check that live context prints from the repo root and from a subdirectory. Open a fresh Codex chat to check discovery and approve repo hooks if the client prompts.
