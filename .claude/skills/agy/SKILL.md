---
name: agy
description: Drive Google Antigravity CLI (agy, Gemini) to generate images — reference images, textures, concept art, icons — which Claude and local ComfyUI cannot. Load before any image generation. Use agy for other work (a review, a second opinion, comparing models) only when the user names agy, Antigravity or Gemini; otherwise reviews and parallel tasks follow the Delegation table in CLAUDE.md. Not for controlling the Antigravity desktop IDE.
---

# Antigravity CLI (agy)

agy is a separate agent CLI.
You drive it in **print mode**: one prompt in, one JSON result out. It runs as a separate agent: it can read and edit files and run commands in its own workspace, so give it scope on purpose.

**Scope.** Its job here is images: follow [reference images](../../../docs/guides/image-to-3d-workflow.md#reference-images) for the tested call (`--mode auto` in an empty folder outside the repo) and the checks on the result. The sections below are the general calling rules. Use the read-only and review patterns only when the user named agy or Gemini for that task.

## Locate the binary

Use the agy executable shown on the SessionStart machine line. Run `uv run scripts/agent/session-context.py` if the line is unavailable. In the commands below substitute the displayed path for `<agy executable>`.

## Core call

Run from the directory agy should treat as its workspace.

Save the full UTF-8 prompt as a file, then pass it on stdin. Run this line in the Bash tool from the repository root for read-only work.

```bash
"<agy executable>" --mode plan --settings .claude/skills/agy/read-only-settings.json --output-format json --print-timeout 600s < "<scratchpad>/brief.md"
```

Check the exit code, `response`, and `denied_actions`. An empty response or a denied action can occur even when `status` says SUCCESS. Keep `conversation_id` for `--conversation` follow-ups. For long calls, use `run_in_background` and wait for the exit notification.

## Read-only work

`--mode plan` blocks every shell command, and a denial tells agy not to try another route, so it stops with an empty answer. It can still read files by path, but cannot list or search on its own.

`read-only-settings.json` (next to this file) allows single plain `git grep|ls-files|log|show|diff|status` commands, with no pipes, `;`, redirects, line breaks or `$()`. It denies flags that write files, run programs or read outside the repo. Rules are full-string regex matches. This covers tracked files only. Start every read-only brief with:

> Read-only task. To list or search, run single plain git commands such as `git ls-files <dir>` and `git grep -n <pattern> -- <path>`; no pipes, `;` or redirects. Read files with your file-reading tool. Any other shell command will be denied.

## Choosing a mode (pick the least power that does the job)

| Goal | Flags |
|---|---|
| Question, research, review, second opinion (read-only) | `--mode plan --settings .claude/skills/agy/read-only-settings.json` |
| Let it edit files, but ask before risky commands | `--mode accept-edits` |
| Fully autonomous in a throwaway dir or worktree | `--mode auto` (add `--sandbox` to restrict terminal) |

Never pass `--dangerously-skip-permissions` unless the user explicitly asks for it in this conversation.
In print mode there is no human to approve prompts, so if agy stalls or reports a permission refusal, tell the user rather than escalating flags on your own.

If agy will edit files in the user's repo, prefer pointing it at a separate git worktree or a copy, then review its diff yourself before anything is kept.

## Useful flags

- `--model <slug>`: list slugs with `"<agy executable>" models`. The default comes from `model` in `~/.gemini/antigravity-cli/settings.json` (currently `gemini-4-hydrogen-medium`).
- `--settings <json or path>`: settings for this run only, merged with the saved ones and never written back.
- `--effort low|medium|high|xhigh|max`
- `--add-dir <path>`: give it extra directories (repeatable).
- `--conversation <id>`: continue a previous print-mode conversation (follow-up questions).
- `--json-schema '<schema or path>'`: force a structured result, read from `structured_output`.
- `--output-format stream-json`: NDJSON events, for watching progress.

## Patterns

**Second opinion / review**. Begin the prompt with the read-only preamble above and ask for the specific finding or review. Call agy using the same command as in [Core call](#core-call).

**Compare models**: run the same `--mode plan` prompt with two `--model` values and summarize differences.

**Delegate a self-contained task**: give a full brief (goal, files, constraints, what "done" looks like). agy does not see this conversation.

## Reporting back

- Treat agy's output as another agent's claims: verify key facts (open the files, run the tests) before telling the user something is true.
- Quote or summarize its `response`; mention which model and mode were used.
- If `status` isn't SUCCESS, or the call timed out, say so and show the error.

## Troubleshooting

- "Please sign in": the user must run `agy` interactively in their own terminal and finish Google sign-in. You can't do the sign-in for them.
- Update: `"<agy executable>" update`. Version: `"<agy executable>" --version`.
