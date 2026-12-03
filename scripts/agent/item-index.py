"""Print the current Godot item table or regenerate the item catalog."""

import argparse
import subprocess
import sys

from tooling import ROOT, godot_console, require_tool, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("filter", nargs="?", default="")
    parser.add_argument("--godot")
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    if args.write and args.filter:
        parser.error("Filtering is only supported when printing to stdout.")
    if not (ROOT / ".godot/global_script_class_cache.cfg").is_file():
        parser.error("Import the project in Godot or run uv run scripts/test.py before running the item index.")
    try:
        engine = godot_console(require_tool("godot", override=args.godot))
        result = subprocess.run([engine, "--headless", "--no-header", "--path", ROOT, "-s",
                                 "res://scripts/agent/item_index.gd", "--", args.filter],
                                stdout=subprocess.PIPE, encoding="utf-8")
        if result.returncode:
            return result.returncode
        if not result.stdout.strip():
            raise ValueError("Godot produced no item table.")
        if args.write:
            (ROOT / "docs/systems/item-catalog.md").write_text(result.stdout, encoding="utf-8", newline="\n")
        else:
            print(result.stdout, end="")
    except (OSError, ValueError) as error:
        print(f"item-index: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
