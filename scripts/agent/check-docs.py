"""Check Markdown links and the docs layout, in all files or the supplied paths."""

import argparse
import subprocess
import sys
from pathlib import Path

from docs_check import check_docs
from tooling import ROOT, git_paths, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="Check another checkout")
    parser.add_argument("paths", nargs="*", type=Path)
    args = parser.parse_args()
    root = args.root.resolve()
    try:
        if args.paths:
            paths = {(path.resolve() if path.is_absolute() else (root / path).resolve()).relative_to(root).as_posix()
                     for path in args.paths}
        else:
            paths = git_paths(root, "ls-files", "--cached", "--others", "--exclude-standard", "--", "*.md", "docs")
        checked, problems = check_docs(paths, lambda name: (root / name).exists(),
                                       lambda name: (root / name).read_text(encoding="utf-8-sig"),
                                       explicit=bool(args.paths))
        for problem in problems:
            print(problem)
        print(f"Checked {checked} Markdown files: {len(problems)} problems.")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"check-docs: {error}", file=sys.stderr)
        return 1
    return int(bool(problems))


if __name__ == "__main__":
    sys.exit(main())
