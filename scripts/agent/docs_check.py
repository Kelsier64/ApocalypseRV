"""Check relative Markdown links and the repository's documentation layout."""

import posixpath
import re
from pathlib import PurePosixPath
from urllib.parse import unquote, urlsplit

FENCE = re.compile(r"^[ \t]{0,3}(\x60{3,}|~{3,}).*$", re.MULTILINE)
LINK = re.compile(r"\[[^\]]*\]\((<[^>\n]+>|[^)\s]+)(?:\s+[\"'][^\"']*[\"'])?\)")


def markdown_text(text):
    active = ""
    for line in text.splitlines():
        match = FENCE.match(line)
        if not active:
            if match:
                active = match[1]
            else:
                yield line
        elif match and match[1].startswith(active) and not line[match.end(1):].strip():
            active = ""


def check_docs(paths, exists, read, *, explicit=False):
    checked, problems = 0, []
    for name in sorted(paths):
        if not exists(name):
            if explicit:
                problems.append(f"MISSING FILE: {name}")
            continue
        if name.startswith("docs/"):
            reason = None
            if not re.match(r"^docs/(README\.md$|(systems|guides|plans|reference)/)", name):
                reason = "docs/ holds only README.md, systems/, guides/, plans/ and reference/"
            elif re.match(r"^docs/(systems|guides|plans)/", name) and not re.fullmatch(r"docs/[^/]+/[^/]+\.md", name):
                reason = "systems/, guides/ and plans/ hold Markdown files directly"
            elif re.match(r"^docs/plans/\d{4}-", name):
                reason = "name a plan by its topic, without a date"
            if reason:
                problems.append(f"MISPLACED: {name} ({reason}; see docs/README.md)")
        if not name.lower().endswith(".md"):
            continue
        checked += 1
        for match in LINK.finditer("\n".join(markdown_text(read(name)))):
            url = match[1].strip("<>")
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", url) or url.startswith(("#", "//")):
                continue
            target = unquote(urlsplit(url).path)
            relative = posixpath.normpath(str(PurePosixPath(name).parent / target))
            if target and not exists(relative):
                problems.append(f"BROKEN: {name} -> {url}")
    return checked, problems
