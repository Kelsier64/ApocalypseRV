"""Run a delegated Codex task and keep its answer, submitted brief, and log.

The skill folder works in any repository. A project adds its own rules and paths in the
optional .claude/codex-project.py, described in the skill's Project settings section.
"""

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from uuid import UUID

from codex_cli import find_codex

# <repository>/.claude/skills/codex/scripts/codex-task.py
ROOT = Path(__file__).resolve().parents[4]
SETTINGS = ".claude/codex-project.py"
DEFAULTS = {"codex": None, "scratch": None, "writable_dirs": (), "write_rules": "", "image_rules": "", "held_changes": ""}
NOT_FOUND = "Codex CLI not found. Install or open the Codex desktop app, or put codex on PATH."

RESUME_TOKEN_LIMIT = 150_000

# Codex credits per million input, cached input and output tokens at Standard speed, from
# https://learn.chatgpt.com/docs/pricing (read 2026-12-27). Plan usage divides a model's rate by
# its PLAN_USAGE_MULTIPLIER: GPT-6.3 Astra gets 3x the plan usage of 6.2 Astra at the same rates,
# which the user's 5-hour windows on 2026-12-14/15 confirmed.
CREDIT_RATES = {
    "gpt-6.3-astra": (200, 10, 1000), "gpt-6.2-astra": (200, 10, 1000),
    "gpt-6.2-sol": (50, 2.5, 250), "gpt-6.1-sol": (50, 2.5, 250),
    "gpt-6.1-terra": (25, 1.25, 125), "gpt-6-luna": (2.5, 0.25, 12.5),
}
PLAN_USAGE_MULTIPLIER = {"gpt-6.3-astra": 3}

COMMON = """

---
Delegation contract (from the agent that sent this task):
- You are a delegate. The user is not available to answer questions during this run. Make reasonable choices, and list each assumption in your report.
- End with a final report under 300 words. It is the only part the sending agent reads, so put every result there.
- Keep turns few: every tool call resends this whole conversation. Start from the files the brief names, batch several reads into one command, and read beyond them only when the task needs it.
- Run long commands (tests, builds, imports) in the foreground with a timeout long enough for them to finish. Never start one in the background and poll its logs or result files."""

RESEARCH = """- Use live web search. Do not read or change local files.
- Report findings as bullets. Give each one a source URL, the source's date when shown, and a short verbatim quote (under 25 words) that supports it. Mark anything you could not confirm as unconfirmed, and name conflicts between sources instead of silently picking one."""

READ = """- Read-only task in this repository. Do not change, stage or commit anything.
- Back every claim about the code with a file:line reference. Mark guesses as guesses."""

IMAGE = """- Generate every image with the built-in image_gen tool (imagegen skill). Never use its API/CLI fallback or draw a substitute with code. If the tool is missing or refuses, say BLOCKED and quote the error.
- Attached images are the references the brief describes. Copy each final image into the current directory as PNG under the name the brief gives, and change nothing else on disk.
- Look at each result. When it misses the brief, change the prompt and try again, once per image and only for a clear miss: every image draws on the plan limits.
- Report for each image: file name, pixel size, whether it has real transparency, the final prompt, and remaining flaws."""

LAND_PR = """- The user chose worktree + PR. This choice governs landing for this session. Never push to main or merge the PR.
- When done and verified, commit and fetch origin. Rebase onto a fresh origin/main before the first push. If the topic branch has been pushed before, merge origin/main into it instead of rebasing.
- Push only the topic branch with git push -u origin HEAD:refs/heads/{branch}. Open the PR with gh pr create --base main --head {branch} and include what changed, test results, and what was not verified. Reuse the URL if that PR is already open. Return the PR URL and leave the worktree in place."""

LAND_MAIN = """- The user chose to land directly on origin/main without a PR.
- When done and verified: commit, git fetch, rebase onto origin/main, git push origin HEAD:main."""

WRITE = """- The user approved this delegation in the worktree {workdir} on branch {branch}. Do not create other worktrees or switch branches.
- Follow AGENTS.md: project rules, smallest tests that cover the change, one topic per commit with only its own paths staged.
{write_rules}{landing_contract}
- Do not push, and report instead, when a relevant test fails, a rebase or merge conflicts, or the task needs a design decision or a large architecture change{held_changes}.
- Report format:
  Status: {status_options}{pr_report}
  Commits: hash and subject of each
  Changed: files, one line each on what changed
  Beyond the brief: each behavior you changed that the brief did not ask for (to make tests pass or fix something you found), user-visible changes first (names, values, controls, UI text); otherwise "none"
  Tests: each command run and its pass/fail result
  Not verified: what still needs checking, including a hands-on checklist for the user when feel or visuals changed
  Risks: shared contracts, saved data formats or version constants touched; otherwise "none"
  Assumptions, and problems you recorded or left behind"""


def parse_args(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("research", "read", "write", "image"), default="research")
    parser.add_argument("--brief-file", type=Path)
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--topic")
    parser.add_argument("--resume")
    parser.add_argument("--image", type=Path, action="append", default=[],
                        help="Reference image or edit target to attach; repeat for more. Image mode only")
    parser.add_argument("--model", default="gpt-6.2-sol",
                        help="Default gpt-6.2-sol; gpt-6.3-astra at high replaces sol at xhigh; gpt-6-luna defaults to xhigh effort")
    parser.add_argument("--effort", choices=("medium", "high", "xhigh"))
    parser.add_argument("--fast", action="store_true",
                        help="Fast speed, which uses more quota; only when the user asks. New runs only; default is Standard")
    parser.add_argument("--force-resume", action="store_true")
    parser.add_argument("--locate", action="store_true")
    parser.add_argument("--landing", choices=("main", "pr"))
    return parser.parse_args(argv)


def session_id(value):
    try:
        identifier = str(UUID(value))
    except (AttributeError, ValueError):
        return None
    return identifier if identifier == value.lower() else None


def session_tokens(sessions, identifier):
    path = next(sessions.rglob(f"rollout-*{identifier}.jsonl"), None)
    if path is None:
        return None
    usage = None
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            if '"total_token_usage"' in line:
                event = json.loads(line)
                info = (event.get("payload") or {}).get("info") or {}
                usage = info.get("total_token_usage") or usage
    if usage:
        return usage["input_tokens"] - usage["cached_input_tokens"] + usage["output_tokens"]
    return None


def run_usage(sessions, identifier, model, started):
    """Summarize plan usage of one run from its session log, counting only events after `started`."""
    path = next(sessions.rglob(f"rollout-*{identifier}.jsonl"), None) if identifier else None
    if path is None:
        return None
    before = after = None
    limits = {}
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            if '"token_count"' not in line and '"turn_context"' not in line:
                continue
            event = json.loads(line)
            payload = event.get("payload") or {}
            if event.get("type") == "turn_context":
                model = payload.get("model") or model
                continue
            if payload.get("type") != "token_count" or not event.get("timestamp"):
                continue
            stamp = datetime.fromisoformat(event["timestamp"].replace("Z", "+00:00"))
            total = (payload.get("info") or {}).get("total_token_usage")
            if stamp < started:
                before = total or before
                continue
            after = total or after
            for window in ("primary", "secondary"):
                limit = (payload.get("rate_limits") or {}).get(window) or {}
                if limit.get("used_percent") is None:
                    continue
                seen = limits.setdefault(window, {"start": limit["used_percent"], "resets_at": limit.get("resets_at"),
                                                  "reset": False})
                seen["end"] = limit["used_percent"]
                # resets_at drifts by seconds between events; a jump of more than 10 minutes is a new window.
                if limit.get("resets_at") and seen["resets_at"] and abs(limit["resets_at"] - seen["resets_at"]) > 600:
                    seen["reset"] = True
    if after is None:
        return None
    spent = {key: after[key] - (before or {}).get(key, 0) for key in ("input_tokens", "cached_input_tokens", "output_tokens")}
    parts = []
    rates = CREDIT_RATES.get(model)
    if rates:
        uncached = spent["input_tokens"] - spent["cached_input_tokens"]
        credits = (rates[0] * uncached + rates[1] * spent["cached_input_tokens"] + rates[2] * spent["output_tokens"]) / 1e6
        parts.append(f"~{credits / PLAN_USAGE_MULTIPLIER.get(model, 1):.1f} plan credits")
    else:
        parts.append(f"no credit rate for {model}")
    for window, name in (("primary", "5h limit"), ("secondary", "weekly limit")):
        if window in limits:
            seen = limits[window]
            parts.append(f"{name} {seen['start']:g}% -> {seen['end']:g}%" + (" (window reset during run)" if seen["reset"] else ""))
    return ", ".join(parts)


def validate_resume(args, workdir, session_dir, sessions):
    identifier = session_id(args.resume)
    if not identifier:
        raise ValueError("--resume needs the session ID from the Codex header.")
    if not workdir.is_dir():
        raise ValueError(f"worktree to resume is missing: {workdir}")
    landing_file = session_dir / f"{identifier}.landing"
    if not landing_file.is_file():
        raise ValueError(f"no landing choice recorded for session {identifier} on topic {args.topic}. "
                         "Check the topic and session ID, or start a fresh run with --landing.")
    recorded = landing_file.read_text(encoding="utf-8").strip()
    if recorded not in {"main", "pr"}:
        raise ValueError(f"invalid landing choice recorded for session {identifier}. Start a fresh run with --landing.")
    if recorded != args.landing:
        raise ValueError(f"session {identifier} was started with --landing {recorded}. Resume with the same choice.")
    if not args.force_resume:
        spent = session_tokens(sessions, identifier)
        if spent is not None and spent > RESUME_TOKEN_LIMIT:
            raise ValueError(f"session {identifier} has already used {spent:,} tokens (limit {RESUME_TOKEN_LIMIT:,}). "
                             "Start a fresh run or pass --force-resume.")
    return identifier


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, encoding="utf-8",
                          errors="replace", check=True)


def project_settings(root):
    path = root / SETTINGS
    if not path.is_file():
        return DEFAULTS
    spec = importlib.util.spec_from_file_location("codex_project", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    values = module.settings(root)
    unknown = values.keys() - DEFAULTS.keys()
    if unknown:
        raise ValueError(f"{SETTINGS}: unknown settings {', '.join(sorted(unknown))}.")
    return DEFAULTS | values


def scratch_folder(checkout, settings):
    """Return the folder for worktrees and session records, which Git must ignore."""
    if settings["scratch"]:
        return checkout / settings["scratch"]
    folder = checkout / ".codex-task"
    folder.mkdir(exist_ok=True)
    (folder / ".gitignore").write_text("*\n", encoding="utf-8")
    return folder


def rules(text):
    return text.strip() + "\n" if text.strip() else ""


# The PR is where the user reviews a held change. Without this, a 2026-12-03 PR run held a
# version bump the user had already approved.
HOLD_PR = (" that the brief does not say the user approved; push an approved one to the topic branch"
           " and list it under Risks")


def write_contract(settings, workdir, branch, landing):
    held = f", or it would change {settings['held_changes']}" if settings["held_changes"] else ""
    return WRITE.format(workdir=workdir, branch=branch, write_rules=rules(settings["write_rules"]),
                        landing_contract=LAND_PR.format(branch=branch) if landing == "pr" else LAND_MAIN,
                        held_changes=held + (HOLD_PR if held and landing == "pr" else ""),
                        status_options=("PR_READY" if landing == "pr" else "LANDED") + " | BLOCKED | NEEDS_DECISION",
                        pr_report="\n  PR: URL (required for PR_READY)" if landing == "pr" else "")


def cli_args(args, workdir, answer, writable_dirs):
    if args.mode == "write":
        command = ["exec", "--approve-for-me", "-C", str(workdir)]
        for path in map(Path, writable_dirs):
            path.mkdir(parents=True, exist_ok=True)
            command += ["--add-dir", str(path)]
        if args.resume:
            # `exec resume` has no sandbox flags of its own, so they go before the subcommand.
            command += ["resume", args.resume]
    elif args.mode == "image":
        # Keeps the session, unlike the read-only modes, so the usage line works.
        command = ["exec", "-s", "workspace-write", "-C", str(workdir)]
        for path in args.image:
            command += ["-i", str(path.resolve())]
    else:
        command = ["exec", "-s", "read-only", "-C", str(workdir), "--ephemeral"]
    if not args.resume:
        # Explicit, so a Fast setting in the user's config.toml does not apply. Resume rejects this flag.
        command += ["--service-tier", "fast" if args.fast else "default"]
    return [*command, "--web-search", "live", "--skip-git-repo-check", "-o", str(answer),
            "-m", args.model, "--effort", args.effort, "-"]


def run(args, root, sessions, settings):
    if args.mode == "write":
        if not args.landing:
            raise ValueError("write mode requires --landing main or --landing pr, including when resuming.")
        if not re.fullmatch(r"[a-z0-9][a-z0-9-]{1,40}", args.topic or ""):
            raise ValueError("write mode needs --topic: lowercase letters, digits and dashes.")
        workdir = scratch_folder(root, settings) / "agent-work" / args.topic
        branch = f"codex/{args.topic}"
        session_dir = workdir / (settings["scratch"] or ".codex-task") / "codex-task-sessions"
        if args.resume:
            args.resume = validate_resume(args, workdir, session_dir, sessions)
    elif args.landing or args.resume:
        raise ValueError("--landing and --resume are only supported in write mode.")
    if args.image and args.mode != "image":
        raise ValueError("--image is only supported in image mode.")
    for path in args.image:
        if not path.is_file():
            raise ValueError(f"image not found: {path}")
    if args.fast and args.resume:
        raise ValueError("--fast works only on a new run; the CLI cannot set the speed when resuming.")

    codex = settings["codex"] or find_codex()
    if not codex:
        raise ValueError(NOT_FOUND)
    if not args.brief_file or not args.brief_file.is_file():
        raise ValueError(f"brief file not found: {args.brief_file}")
    if not args.out_dir:
        raise ValueError("--out-dir is required.")
    args.effort = args.effort or ("xhigh" if args.model == "gpt-6-luna" else None)
    if not args.effort:
        raise ValueError("--effort medium|high|xhigh is required: pick it for this task.")

    output = args.out_dir.resolve()
    if output.is_relative_to(root):
        raise ValueError(f"--out-dir must be outside the repository ({root}). Use the session scratchpad.")
    if output.exists() and (not output.is_dir() or any(output.iterdir())):
        raise ValueError(f"--out-dir must be empty or new: {output}")

    if args.mode == "write":
        if not workdir.is_dir():
            git(root, "fetch", "--quiet", "origin")
            git(root, "worktree", "add", "--quiet", str(workdir), "-b", branch, "origin/main")
            print(f"Created worktree {workdir} on {branch}.")
        if git(workdir, "branch", "--show-current").stdout.strip() != branch:
            raise ValueError(f"expected worktree {workdir} on branch {branch}.")
        contract = write_contract(settings, workdir, branch, args.landing)
    elif args.mode == "read":
        workdir, contract = root, READ
    else:
        workdir, contract = output, (IMAGE + "\n" + rules(settings["image_rules"])).rstrip() if args.mode == "image" else RESEARCH

    output.mkdir(parents=True, exist_ok=True)
    brief = args.brief_file.read_text(encoding="utf-8-sig").rstrip() + COMMON + "\n" + contract
    sent = output / "brief-sent.md"
    sent.write_text(brief, encoding="utf-8", newline="\n")
    answer, log = output / "answer.md", output / "codex.log"
    started = datetime.now(timezone.utc)
    with sent.open("rb") as prompt, log.open("wb") as transcript:
        code = subprocess.run([codex, *cli_args(args, workdir, answer, settings["writable_dirs"])], cwd=workdir,
                              stdin=prompt, stdout=transcript, stderr=subprocess.STDOUT).returncode
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    header = [line for line in lines if line.startswith(("model: ", "reasoning effort: ", "session id: "))]
    identifier = next((session_id(line.removeprefix("session id: ").strip())
                       for line in header if line.startswith("session id: ")), None)
    if args.mode == "write" and not args.resume:
        if identifier:
            scratch_folder(workdir, settings)
            session_dir.mkdir(parents=True, exist_ok=True)
            (session_dir / f"{identifier}.landing").write_text(args.landing, encoding="utf-8")
        elif not code:
            print("Codex did not print a valid session ID. This run cannot be resumed through codex-task.py.", file=sys.stderr)
    tokens = next((lines[i + 1].strip() for i in range(len(lines) - 2, -1, -1)
                   if lines[i].startswith("tokens used")), "unknown")
    searches = sum(line.startswith("web search: ") for line in lines)
    try:
        usage = run_usage(sessions, identifier, args.model, started) or "no session log"
    except (OSError, ValueError, KeyError, TypeError) as error:
        usage = f"unreadable session log ({error})"
    print(f"Codex {args.mode} | {' | '.join(header)} | tokens used: {tokens} | usage: {usage} "
          f"| web searches: {searches} | log: {log}" + (f" | worktree: {workdir}" if args.mode == "write" else ""))
    result = answer.read_text(encoding="utf-8") if answer.is_file() else ""
    if code or not result.strip():
        print(f"Codex failed (exit {code}). Last log lines:\n" + "\n".join(lines[-20:]))
        return code or 1
    print(result)
    return 0


def main(argv=None, *, root=ROOT, sessions=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    args = parse_args(argv)
    try:
        settings = project_settings(root)
        if args.locate:
            codex = settings["codex"] or find_codex()
            if codex is None:
                raise ValueError(NOT_FOUND)
            print(codex)
            return 0
        sessions = sessions or Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex") / "sessions"
        return run(args, root, sessions, settings)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        detail = (getattr(error, "stderr", None) or "").strip()
        print(f"codex-task: {error}" + (f"\n{detail}" if detail else ""), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
