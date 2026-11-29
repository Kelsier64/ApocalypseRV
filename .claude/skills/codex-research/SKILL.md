---
name: codex-research
description: Delegate web research to OpenAI Codex (GPT) through the Codex CLI that ships with the Codex desktop app, with live web search in a read-only sandbox. Use when the user asks to "use Codex / GPT / OpenAI" to search, look up or research something online, wants a second model's independent web research to cross-check Claude's own, or wants a long search task offloaded. Not for code edits in this repo or for image generation (agy covers images).
---

# Codex web research

Codex is signed in on this machine through its desktop app (`~/.codex/auth.json`); every run spends the user's ChatGPT quota. `scripts/agent/codex-research.ps1` does the whole call: it finds the newest bundled `codex.exe` (the folder name under `%LOCALAPPDATA%\OpenAI\Codex\bin\` changes on app updates), runs `codex exec` with `web_search="live"`, `-s read-only`, `--ephemeral`, inside an empty folder outside the repo, and sends the brief on stdin as UTF-8.

## Call

1. Write the brief to `<scratchpad>\codex-<topic>\brief.md` (see below).
2. Run, in the PowerShell tool:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/agent/codex-research.ps1 -BriefFile "<scratchpad>\codex-<topic>\brief.md" -OutDir "<scratchpad>\codex-<topic>\run1"
   ```

   Optional: `-Effort low|medium|high|xhigh` (default comes from `~/.codex/config.toml`), `-Model <slug>`. `-Locate` prints the binary path and exits.
3. A short question takes about a minute. For anything broader, use `run_in_background` and wait for the notification; don't poll.
4. Read `<OutDir>\answer.md`. The script prints the search queries Codex ran; `codex.log` has the full output.

`-OutDir` must be new or empty and outside the repository; the script refuses otherwise. Each run gets its own folder, so a follow-up is a new run whose brief carries the earlier answer.

## Brief

Codex sees nothing of this conversation. Write the brief in English unless the topic is local to another language, and include:

- The question, its scope and the time frame ("as of 2026-11", "since Godot 4.5").
- What counts as a good source (official docs, changelogs, papers, primary data) and what to avoid.
- Output shape: bullet findings, each with a source URL and date; mark anything unconfirmed; state conflicts between sources instead of picking one silently. Ask for the answer language the user wants.
- "Use live web search; do not read or change local files."

Never put the user's name, email, account details or private project content in a brief: it goes to OpenAI. Describe the project generically ("a Godot 4.7 first-person survival game") unless the user approves more.

## Reporting back

- Treat the answer as another agent's claims. Before presenting a key fact as true, check it: open the cited URL (the `web-fetch` agent) or confirm with your own WebSearch. Say which claims you checked.
- When the user wanted a cross-check, run your own search too and report where the two agree and differ.
- Name the model from `codex.log` (`model:` line) and the effort used.
- If the script exits non-zero, show the last log lines it printed.

## Troubleshooting

- "Codex CLI not found": the user must install or open the Codex desktop app once.
- Sign-in or quota errors in the log: the user signs in or checks their plan in the Codex app; you can't do it for them.
- The warning about `computer_use.windows.always_allowed_app_ids` comes from the user's `config.toml` and is harmless.
- Never add `--dangerously-bypass-approvals-and-sandbox` or a writable sandbox: research needs neither.
