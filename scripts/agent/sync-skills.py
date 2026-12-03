# /// script
# dependencies = []
# ///
"""Generate the tracked Codex skills from their canonical Claude sources."""

import argparse
import sys

from skill_sync import CLAUDE, CODEX, PAIRS, check_skills, differences, render_skills
from tooling import ROOT, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check generated files without writing")
    args = parser.parse_args()
    folders = [ROOT / CODEX, *(ROOT / CLAUDE / old for old in PAIRS)]
    paths = {path.relative_to(ROOT).as_posix()
             for folder in folders for path in folder.rglob("*") if path.is_file() or path.is_symlink()}

    def read(path):
        return (ROOT / path).read_bytes()

    try:
        if args.check:
            problems = check_skills(paths, read)
        else:
            expected = render_skills(paths, read)
            problems = []
            for path, status in differences(expected, paths, read):
                output = ROOT / path
                if status == "extra":
                    problems.append(f"{path}: extra generated skill file; remove or move it out of {CODEX}/")
                elif output.is_symlink():
                    problems.append(f"{path}: replace the symlink with a regular generated skill file")
                else:
                    output.parent.mkdir(parents=True, exist_ok=True)
                    output.write_bytes(expected[path])
                    print(f"{path}: generated")
        if problems:
            print("\n".join(problems), file=sys.stderr)
            return 1
        print(f"Codex skills in sync ({len(PAIRS)} pairs).")
    except (OSError, ValueError) as error:
        print(f"sync-skills: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
