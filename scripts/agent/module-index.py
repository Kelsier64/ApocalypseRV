"""List named game GDScript classes with their base class and first doc line."""

import argparse
import re

from tooling import ROOT, git_paths, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("filter", nargs="?", default="", help="Match the path or class name")
    query = parser.parse_args().filter.casefold()
    previous_area, count = "", 0
    for name in sorted(git_paths(ROOT, "ls-files", "--", "*.gd")):
        area = name.split("/")[0]
        if area in {"tests", "scripts", "art_source", "docs", ".claude"}:
            continue
        source = (ROOT / name).read_text(encoding="utf-8")
        declared = re.search(r"^class_name\s+(\w+)", source, re.MULTILINE)
        if not declared or (query not in name.casefold() and query not in declared[1].casefold()):
            continue
        base = re.search(r"^extends\s+(\S+)", source, re.MULTILINE)
        doc = re.search(r"^##[ \t]*(.+)$", "\n".join(source.splitlines()[:15]), re.MULTILINE)
        if area != previous_area:
            print(f"\n## {area}")
            previous_area = area
        base_name = base[1].strip('"') if base else ""
        print(f"{declared[1]} ({base_name}) {name}" + (f" - {doc[1].strip()}" if doc else ""))
        count += 1
    print(f"\n{count} classes")


if __name__ == "__main__":
    main()
