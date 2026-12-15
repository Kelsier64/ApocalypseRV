"""Render paired skills from the same snapshot used by the staged checks."""

import re
from pathlib import PurePosixPath

COMMAND = "uv run scripts/agent/sync-skills.py"
CLAUDE = ".claude/skills"
CODEX = ".codex/skills"
PAIRS = {
    "godot-tests": "apocalypse-rv-tests",
    "godot-playgrounds": "apocalypse-rv-playgrounds",
    "harness-maintenance": "apocalypse-rv-harness",
    "apocalypse-rv-3d-scenes": "apocalypse-rv-3d-scenes",
    "comfyui-image-to-3d": "apocalypse-rv-image-to-3d",
    "docs-maintenance": "apocalypse-rv-docs",
    "lead": "apocalypse-rv-lead",
}
# These two workflows use Codex-specific tools and have no shared body.
NATIVE = {f"{CODEX}/apocalypse-rv-{name}/SKILL.md" for name in ("harness-review", "delegation")}
INPUTS = (f"{CODEX}/", *(f"{CLAUDE}/{name}/" for name in PAIRS))
TOOLS = {"scripts/agent/skill_sync.py", "scripts/agent/sync-skills.py"}
MARKER = re.compile(r"<!-- (?:((?:claude|codex)-only): ([a-z0-9-]+)|/((?:claude|codex)-only)) -->")


def is_markdown(path):
    return path.lower().endswith(".md")


def normalize(data):
    return data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")


def sections(text, agent, path):
    """Yield shared lines and named agent blocks in source order."""
    active = None
    seen = set()
    for number, line in enumerate(text.splitlines(keepends=True), 1):
        stripped = line.strip()
        if stripped.startswith(("<!-- claude-only", "<!-- /claude-only", "<!-- codex-only", "<!-- /codex-only")):
            error = f"{path}:{number}: invalid {agent}-only marker"
            match = MARKER.fullmatch(stripped)
            if not match:
                raise ValueError(error)
            opening, name, closing = match.groups()
            if opening == f"{agent}-only" and active is None and name not in seen:
                active = name
                seen.add(name)
                lines = []
            elif closing == f"{agent}-only" and active is not None:
                yield active, "".join(lines)
                active = None
            else:
                raise ValueError(error)
        elif active is None:
            yield None, line
        else:
            lines.append(line)
    if active is not None:
        raise ValueError(f"{path}: unclosed {agent}-only block {active!r}")


def markdown(read, path):
    try:
        return normalize(read(path)).decode("utf-8")
    except UnicodeDecodeError as error:
        raise ValueError(f"{path}: expected UTF-8") from error


def render_markdown(path, read, fragments, topics, *, pair=None):
    text = markdown(read, path)
    notice = f"Generated from {path} by `{COMMAND}`."
    if pair:
        old, new = pair
        opening, _, rest = text.partition("\n")
        frontmatter, delimiter, text = rest.partition("\n---\n")
        pattern = rf"(?m)^name: {re.escape(old)}[ \t]*$"
        frontmatter, count = re.subn(pattern, f"name: {new}", frontmatter)
        if opening != "---" or not delimiter or count != 1:
            raise ValueError(f"{path}: expected YAML frontmatter with 'name: {old}'")
        header = f"---\n# {notice}\n{frontmatter}\n---\n"
    else:
        header = f"<!-- {notice} -->\n"
    body = []
    for name, content in sections(text, "claude", path):
        if name is None:
            body.append(content)
        else:
            if name in topics:
                raise ValueError(f"{path}: repeated claude-only topic {name!r}")
            topics.add(name)
            body.append(fragments.pop(name, ""))
    rendered = "".join(body)
    levels = len(PurePosixPath(path).relative_to(CLAUDE).parent.parts)
    link_prefix = "](" + "../" * levels
    for old, new in PAIRS.items():
        rendered = rendered.replace(f"{link_prefix}{old}/", f"{link_prefix}{new}/")
    return (header + rendered).encode("utf-8")


def render_skills(paths, read):
    expected = {}
    for old, new in PAIRS.items():
        source, target = f"{CLAUDE}/{old}", f"{CODEX}/{new}"
        skill = f"{source}/SKILL.md"
        if skill not in paths:
            raise ValueError(f"{skill}: missing canonical skill")
        companion = f"{source}/codex.md"
        fragments = {}
        topics = set()
        if companion in paths:
            for name, content in sections(markdown(read, companion), "codex", companion):
                if name is not None:
                    fragments[name] = content
                elif content.strip():
                    raise ValueError(f"{companion}: put Codex text inside named codex-only blocks")
        expected[f"{target}/SKILL.md"] = render_markdown(skill, read, fragments, topics, pair=(old, new))
        for reference in sorted(path for path in paths if path.startswith(f"{source}/references/")):
            output = target + reference.removeprefix(source)
            expected[output] = (render_markdown(reference, read, fragments, topics) if is_markdown(reference)
                                else read(reference))
        if fragments:
            raise ValueError(f"{companion}: missing claude-only blocks for {', '.join(sorted(fragments))}")
    return expected


def differences(expected, paths, read):
    actual = {path for path in paths if path.startswith(f"{CODEX}/")} - NATIVE
    for path in sorted(expected.keys() | actual):
        if path not in actual:
            yield path, "missing"
        elif path not in expected:
            yield path, "extra"
        else:
            data = read(path)
            if (normalize(data) if is_markdown(path) else data) != expected[path]:
                yield path, "changed"


def check_skills(paths, read):
    problems = [f"{path}: {status} generated skill file"
                for path, status in differences(render_skills(paths, read), paths, read)]
    if problems:
        problems.append(f"Run `{COMMAND}`, remove obsolete copies, and stage the results.")
    for path in sorted(NATIVE):
        if path not in paths:
            problems.append(f"{path}: missing native Codex skill")
            continue
        name = PurePosixPath(path).parent.name
        text = markdown(read, path)
        if not re.match(rf"^---\nname: {name}\ndescription: \S[^\n]*\n---\n\s*\S", text):
            problems.append(f"{path}: expected name {name}, one-line description and instructions")
    return problems
