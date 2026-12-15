"""Enable this clone's versioned Git hooks without displacing other hooks."""

import sys

from tooling import ROOT, git


def install():
    configured = git(ROOT, "config", "--get", "core.hooksPath", check=False)
    if configured.returncode == 0:
        if configured.stdout.strip() == ".githooks":
            print("Git hooks already enabled.")
            return
        raise ValueError(f"Existing core.hooksPath is {configured.stdout.strip()!r}. Keep it and chain .githooks/pre-commit manually.")
    if configured.returncode != 1:
        raise ValueError(configured.stderr)
    directory = ROOT / git(ROOT, "rev-parse", "--git-path", "hooks").stdout.strip()
    existing = [p.name for p in directory.glob("*") if not p.name.endswith(".sample")]
    if existing:
        raise ValueError(f"Existing hooks in {directory}: {', '.join(existing)}. Review them before enabling .githooks.")
    if not (ROOT / ".githooks/pre-commit").is_file():
        raise ValueError("Missing .githooks/pre-commit. Check your checkout.")
    git(ROOT, "config", "--local", "core.hooksPath", ".githooks")
    print("Enabled .githooks for this clone and its linked worktrees.")


if __name__ == "__main__":
    try:
        install()
    except ValueError as error:
        sys.exit(f"install-hooks: {error}")
