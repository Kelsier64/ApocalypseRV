"""Render paired skills from the same snapshot used by the staged checks."""

import posixpath
import re
from pathlib import PurePosixPath

COMMAND = "uv run scripts/agent/sync-skills.py"
CLAUDE = ".claude/skills"
CODEX = ".codex/skills"
# A skill without this prefix can be copied into another project as it is.
PREFIX = "apocalypse-rv-"
PAIRS = (*(PREFIX + name for name in ("tests", "playgrounds", "harness", "3d-scenes", "image-to-3d", "docs")), "lead")
# These two workflows use Codex-specific tools and have no shared body.
NATIVE = {f"{CODEX}/{PREFIX}{name}/SKILL.md" for name in ("harness-review", "delegation")}
INPUTS = (f"{CODEX}/", f"{CLAUDE}/")
TOOLS = {"scripts/agent/skill_sync.py", "scripts/agent/sync-skills.py"}
MARKER = re.compile(r"<!-- (?:((?:claude|codex)-only): ([a-z0-9-]+)|/((?:claude|codex)-only)) -->")


PROJECT_NAME = re.compile(r"apocalypse[\s_-]*rv|\bgodot", re.IGNORECASE)
LINK = re.compile(r"\]\(([^)#\s]+)")
PATH = re.compile(r"[\w.~-]+(?:/[\w.~-]+)*/?")
# Every project that uses these skills can have these.
COMMON_PATHS = re.compile(r"(?:CLAUDE\.md|AGENTS\.md|README\.md|\.gitignore|\.(?:claude|codex)(?:/.*)?)$")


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


def render_markdown(path, read, fragments, topics, *, name=None):
    text = markdown(read, path)
    notice = f"Generated from {path} by `{COMMAND}`."
    if name:
        opening, _, rest = text.partition("\n")
        frontmatter, delimiter, text = rest.partition("\n---\n")
        if opening != "---" or not delimiter or f"name: {name}" not in frontmatter.splitlines():
            raise ValueError(f"{path}: expected YAML frontmatter with 'name: {name}'")
        header = f"---\n# {notice}\n{frontmatter}\n---\n"
    else:
        header = f"<!-- {notice} -->\n"
    body = []
    for topic, content in sections(text, "claude", path):
        if topic is None:
            body.append(content)
        else:
            if topic in topics:
                raise ValueError(f"{path}: repeated claude-only topic {topic!r}")
            topics.add(topic)
            body.append(fragments.pop(topic, ""))
    return (header + "".join(body)).encode("utf-8")


def render_skills(paths, read):
    expected = {}
    for pair in PAIRS:
        source, target = f"{CLAUDE}/{pair}", f"{CODEX}/{pair}"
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
        expected[f"{target}/SKILL.md"] = render_markdown(skill, read, fragments, topics, name=pair)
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


def check_portable(tracked, read):
    """Report project content in skills whose name promises that they work in any project."""
    folders = {parent.as_posix() for path in tracked for parent in PurePosixPath(path).parents}
    problems = []
    for path in sorted(tracked):
        parts = path.split("/")
        if not path.startswith(f"{CLAUDE}/") or len(parts) < 4 or parts[2].startswith(PREFIX):
            continue
        home = "/".join(parts[:3])
        try:
            lines = normalize(read(path)).decode("utf-8").splitlines()
        except UnicodeDecodeError:
            continue
        for number, line in enumerate(lines, 1):
            found = [match[0] for match in PROJECT_NAME.finditer(line)]
            if is_markdown(path):
                for target in LINK.findall(line):
                    resolved = posixpath.normpath(posixpath.join(posixpath.dirname(path), target))
                    if ":" not in target and not f"{resolved}/".startswith(f"{home}/"):
                        found.append(target)
            for token in PATH.findall(line):
                name = token.rstrip("/.")
                if (("/" in token or "." in name) and not COMMON_PATHS.match(name)
                        and (name in tracked or name in folders)):
                    found.append(token)
            problems += [f"{path}:{number}: {text!r} belongs to this project" for text in dict.fromkeys(found)]
    if problems:
        problems.append(f"Skills without the {PREFIX} prefix must work when copied to another project. Move project content to "
                        f"CLAUDE.md, AGENTS.md, .claude/codex-project.py or a {PREFIX}* skill.")
    return problems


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
