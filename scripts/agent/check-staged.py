"""Check staged files or a pending agent git commit."""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from docs_check import check_docs
from edit_policy import WORLD_TEXT, game_file
from skill_sync import INPUTS as SKILL_INPUTS, TOOLS as SKILL_TOOLS, check_portable, check_skills
from tooling import ROOT, git, git_paths, utf8_console

TOKEN = re.compile(r"""(?:[^ \t\r\n;&|"'<>]+|"[^"]*"|'[^']*')+|[;&|\r\n]+""")
SEPARATOR = re.compile(r"^[;&|\r\n]+$")
BACKUP = re.compile(r"\.(blend\d+|log|zip|7z|rar|tmp|bak|orig)$", re.IGNORECASE)
EVIDENCE = re.compile(r"^docs/.*\.(png|jpe?g|webp|gif|mp4)$", re.IGNORECASE)
ADDITION = re.compile(r"^\+(?!\+\+)", re.MULTILINE)
# Set for a checkout's own checker, which then handles only that checkout's commits.
DELEGATED = "CHECK_STAGED_ROOT"
SHARED_SECTIONS = {"CLAUDE.md": {"Hard Rules", "Git"}, "AGENTS.md": {"Project rules"}}


def commands(command):
    """Read the usual git invocations without executing the proposed shell text."""
    segment = []
    for match in TOKEN.finditer(command):
        word = match[0]
        if SEPARATOR.fullmatch(word):
            if segment:
                yield segment
                segment = []
        else:
            segment.append(word.strip("\"'"))
    if segment:
        yield segment


def shell_path(cwd, value):
    """Join a cd or -C target; on Windows read Git Bash drive paths such as /c/Users as C:/Users."""
    drive = re.fullmatch(r"/([A-Za-z])(/.*)?", value)
    if drive and sys.platform == "win32":
        value = f"{drive[1]}:{drive[2] or '/'}"
    return cwd / value


def worktrees_with_commits(command, cwd):
    additions = []
    for words in commands(command):
        if words[0].lower() in {"cd", "set-location", "sl", "pushd", "push-location"} and len(words) > 1:
            cwd = shell_path(cwd, words[-1])
            continue
        if words[0] == "&" and len(words) > 1:
            words = words[1:]
        if Path(words[0].replace("\\", "/")).name.lower() not in {"git", "git.exe"}:
            continue
        directory = cwd
        args = words[1:]
        while args and args[0] in {"-C", "-c", "--no-pager"}:
            option = args.pop(0)
            if option == "--no-pager" or not args:
                continue
            value = args.pop(0)
            if option == "-C":
                directory = shell_path(directory, value)
        if not args or args[0] not in {"add", "commit"}:
            continue
        if args[0] == "add":
            additions.append((directory, args[1:]))
        else:
            yield directory, args[1:], list(additions)


def staged_paths(root, base):
    return git_paths(root, "diff", "--cached", *base, "--name-only", "--no-renames", "--diff-filter=ACDMRT")


def worktree_paths(root, commit_args, additions):
    pending = set()
    if "--" in commit_args:
        specs = commit_args[commit_args.index("--") + 1:]
        if specs:
            pending.update(git_paths(root, "ls-files", "--modified", "--", *specs))
    if any(arg == "--all" or re.fullmatch(r"-[a-zA-Z]*a[a-zA-Z]*", arg) for arg in commit_args):
        pending.update(git_paths(root, "diff", "--name-only", "--no-renames", "--diff-filter=ACDMRT"))
    for directory, args in additions:
        if not args:
            continue
        add_root = repo_root(directory)
        if add_root != root:
            continue
        # Git evaluates pathspecs relative to the directory where add runs.
        options, explicit = args, []
        if "--" in args:
            index = args.index("--")
            options, explicit = args[:index], args[index + 1:]
        specs = [arg for arg in options if not arg.startswith("-")] + explicit
        if not specs and not any(arg in {"-A", "--all", "-u", "--update"} for arg in options):
            continue
        prefix = git(directory, "rev-parse", "--show-prefix").stdout.rstrip("\n")
        specs = [f":(top){prefix}{spec}" if prefix and not spec.startswith(":") else spec for spec in specs]
        pending.update(git_paths(root, "ls-files", "--modified", "--", *specs))
        if not any(arg in {"-u", "--update"} for arg in options):
            pending.update(git_paths(root, "ls-files", "--others", "--exclude-standard", "--", *specs))
    return pending


def repo_root(directory):
    return Path(git(directory, "rev-parse", "--show-toplevel").stdout.rstrip("\n")).resolve()


def common_dir(root):
    return Path(git(root, "rev-parse", "--path-format=absolute", "--git-common-dir").stdout.rstrip("\n")).resolve()


def delegate(root, payload):
    """Check a commit in another checkout with that checkout's rules, as its Git hook does.

    Return None when this copy has to check it, otherwise the exit code. The Claude hook always starts the
    copy in the project folder, whose rules can be older than the change a worktree is committing.
    """
    only = os.environ.get(DELEGATED)
    if only:
        return None if Path(only) == root else 0
    if root == ROOT:
        return None
    if common_dir(root) != common_dir(ROOT):
        return 0  # Another repository, where this project's rules do not apply.
    checker = root / "scripts/agent/check-staged.py"
    if not checker.is_file():
        return None
    return subprocess.run([sys.executable, str(checker), "--hook"], input=payload, cwd=root,
                          env={**os.environ, DELEGATED: str(root)}).returncode


def staged_bytes(root, name):
    return subprocess.check_output(["git", "-C", str(root), "show", f":{name}"])


def shared_rule_warnings(root, files, read, pending, base):
    for name, sections in SHARED_SECTIONS.items():
        if name not in files or len(files.intersection(SHARED_SECTIONS)) == 2:
            continue
        source = read(name).splitlines()
        diff = git(root, "diff", *(("HEAD",) if name in pending else ("--cached", *base)),
                   "--no-renames", "--unified=0", "--", name).stdout
        touched = set()
        for match in re.finditer(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", diff, re.MULTILINE):
            start, count = int(match[1]), max(1, int(match[2] or 1))
            section = None
            for number, line in enumerate(source[:start + count - 1], start=1):
                if heading := re.match(r"^##\s+(.+?)\s*$", line):
                    section = heading[1]
                if number >= start and section in sections:
                    touched.add(section)
        if touched:
            other = next(item for item in SHARED_SECTIONS if item != name)
            yield f"{name} changes shared rules ({', '.join(sorted(touched))}) without {other}; mirror the change if it applies to both."


def check_staged(root, pending, base):
    changed = staged_paths(root, base) | pending
    index = git_paths(root, "ls-files", "--cached")
    deleted = {name for name in pending if not (root / name).exists()}
    visible = (index | pending) - deleted
    files = changed & visible
    blocked, warnings = [], []

    def exists(name):
        return name == "." or name in visible or any(path.startswith(name + "/") for path in visible)

    def read_bytes(name):
        if name in pending:
            return (root / name).read_bytes()
        return staged_bytes(root, name)

    def read(name):
        return read_bytes(name).decode("utf-8-sig", errors="replace")

    for name in sorted(files):
        if name.startswith(".godot/") or BACKUP.search(name):
            blocked.append(f"{name} (Godot cache, backup, log, or archive)")
            continue
        size = ((root / name).stat().st_size if name in pending else
                int(git(root, "cat-file", "-s", f":{name}").stdout)) / 2**20
        if size > 95:
            blocked.append(f"{name} ({size:.1f} MiB, over the repository's GitHub size limit)")
        elif size > 25:
            warnings.append(f"{name} ({size:.1f} MiB)")
        if game_file(name):
            if name not in index:
                additions = read(name)
            else:
                diff = git(root, "diff", *(("HEAD",) if name in pending else ("--cached", *base)),
                           "--no-renames", "--unified=0", "--", name).stdout
                additions = "\n".join(line[1:] for line in diff.splitlines() if ADDITION.match(line))
            if WORLD_TEXT.search(additions):
                blocked.append(f"{name} (adds Label3D/TextMesh; use screen-space UI or integrated artwork)")

    new_images = (git_paths(root, "diff", "--cached", *base, "--name-only", "--diff-filter=A") | (pending - index)) & files
    count = sum(bool(EVIDENCE.search(name)) for name in new_images)
    if count > 6:
        warnings.append(f"{count} new images under docs/; keep a few representative images and leave the rest in .godot/")
    doc_files = {name for name in files if name.lower().endswith(".md") or name.startswith("docs/")}
    _, doc_problems = check_docs(doc_files, exists, read, explicit=True)
    blocked.extend(doc_problems)
    if changed & SKILL_TOOLS or any(name.startswith(SKILL_INPUTS) for name in changed):
        blocked.extend(check_skills(visible, read_bytes))
        blocked.extend(check_portable(visible, read_bytes))
    warnings.extend(shared_rule_warnings(root, files, read, pending, base))
    return len(files), blocked, warnings


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--hook", action="store_true")
    mode.add_argument("--base", help="Compare the index with this revision instead of HEAD (CI)")
    args = parser.parse_args()
    try:
        if args.hook:
            raw = sys.stdin.buffer.read()
            payload = json.loads(raw.decode("utf-8-sig"))
            command = (payload.get("tool_input") or {}).get("command", "")
            cwd = Path(payload.get("cwd") or Path.cwd())
            commits = worktrees_with_commits(command, cwd)
        else:
            commits = [(Path.cwd(), [], [])]
        for directory, commit_args, additions in commits:
            root = repo_root(directory)
            if args.hook and (code := delegate(root, raw)) is not None:
                if code:
                    return 2
                continue
            base = ()
            if args.base:
                base = (git(root, "rev-parse", "--verify", "--end-of-options", args.base + "^{tree}").stdout.strip(),)
            count, blocked, warnings = check_staged(root, worktree_paths(root, commit_args, additions), base)
            if blocked:
                print("check-staged: fix the following before committing:\n" + "\n".join(blocked), file=sys.stderr)
                return 2 if args.hook else 1
            if warnings:
                message = "check-staged: review before committing:\n" + "\n".join(warnings)
                if args.hook:
                    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                     "permissionDecision": "ask", "permissionDecisionReason": message}}))
                else:
                    print(message)
            elif not args.hook:
                print(f"check-staged: {count} files OK.")
    except Exception as error:
        print(f"check-staged: {error}", file=sys.stderr)
        return 2 if args.hook else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
