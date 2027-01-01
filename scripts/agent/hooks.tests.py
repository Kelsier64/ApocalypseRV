"""Exercise Claude hook commands and the isolated Codex probe with synthetic events."""

import importlib
import json
import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

from skill_sync import CLAUDE, CODEX, NATIVE, PAIRS, render_skills
from tooling import ROOT, git, read_json, utf8_console


def configured_commands():
    result = {}
    for harness, file in {"Claude": ".claude/settings.json"}.items():
        events = read_json(ROOT / file)["hooks"]
        result[harness] = {
            name: handler["command"] for name, handler in zip(("context", "edit", "commit"), [
                events["SessionStart"][0]["hooks"][0], *[group["hooks"][0] for group in events["PreToolUse"]]
            ], strict=True)
        }
    return result


def bash_path():
    if os.name != "nt":
        return shutil.which("bash")
    git_root = Path(shutil.which("git")).parent.parent
    # Inside Git Bash, `git` resolves to mingw64/bin/git.exe, one level deeper.
    for candidate in (git_root / "bin/bash.exe", git_root / "usr/bin/bash.exe",
                      git_root.parent / "bin/bash.exe"):
        if candidate.is_file():
            return candidate
    raise RuntimeError(f"Git Bash not found under {git_root}")


class HookTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.commands = configured_commands()
        cls.bash = bash_path()
        cls.timings = {}

    @classmethod
    def tearDownClass(cls):
        print(f"\n{sys.platform} hook command latency, median per payload:")
        for (harness, hook, label), samples in sorted(cls.timings.items()):
            print(f"  {harness:6} {hook:8} {label:16} {statistics.median(samples):7.1f} ms (n={len(samples)})")

    def setUp(self):
        scratch = ROOT / ".godot"
        scratch.mkdir(exist_ok=True)
        directory = tempfile.TemporaryDirectory(prefix="hook fixture with spaces ", dir=scratch)
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        scripts = self.root / "scripts/agent"
        shutil.copytree(ROOT / "scripts/agent", scripts,
                        ignore=shutil.ignore_patterns("*.gd", "*.uid", "__pycache__"))
        for folder in ("world/terrain", "rv", "tests"):
            (self.root / folder).mkdir(parents=True)
        (self.root / ".godot-version").write_text("4.7.2", encoding="utf-8")
        for path, value in {"world/terrain/world_profile.gd": "const CURRENT_GENERATION := 20",
                            "rv/checkpoint.gd": "const VERSION = 8",
                            "rv/vehicle_snapshot.gd": "const VERSION = 6"}.items():
            (self.root / path).write_text(value, encoding="utf-8")
        (self.root / "docs-note.md").write_text("[Existing file](.godot-version)\n", encoding="utf-8")
        git(self.root, "init", "--quiet")
        git(self.root, "add", "--", ".godot-version", "docs-note.md")
        git(self.root, "-c", "user.name=Hook fixture", "-c", "user.email=fixture@example.invalid",
            "commit", "--quiet", "-m", "Fixture")

    def invoke(self, harness, hook, payload, *, label=None, no_uv=False):
        environment = os.environ.copy()
        environment["CLAUDE_PROJECT_DIR"] = self.root.as_posix()
        if no_uv:
            git_dir = Path(shutil.which("git")).parent
            paths = [git_dir, Path("/usr/bin"), Path("/bin")] if os.name != "nt" else [
                git_dir, Path(self.bash).parent, git_dir.parent / "usr/bin"
            ]
            # Set only the paths the launcher needs, omitting directories that have uv.
            paths = [path for path in paths if not shutil.which("uv", path=str(path))]
            if os.name != "nt":
                bins = self.root / "fixture-bin"
                bins.mkdir(exist_ok=True)
                for name in ("git", "cat"):
                    link = bins / name
                    if not link.exists():
                        link.symlink_to(shutil.which(name))
                paths = [bins]
            environment["PATH"] = os.pathsep.join(map(str, paths))
        command = [str(self.bash), "-c", self.commands[harness][hook]]
        cwd = self.root / "tests"
        started = time.monotonic()
        result = subprocess.run(command, cwd=cwd, input=json.dumps(payload).encode(), capture_output=True,
                                env=environment, timeout=30)
        if label:
            self.timings.setdefault((harness, hook, label), []).append((time.monotonic() - started) * 1000)
        return result

    def payloads(self, harness, filename="player/hook_probe.gd", addition="var label = Label3D.new()"):
        target = self.root / filename
        return {"cwd": str(self.root), "tool_input": {"file_path": str(target), "new_string": addition}}

    def assert_hook(self, result, code, contains=b""):
        diagnostics = (result.stdout + result.stderr).decode("utf-8", errors="replace")
        self.assertEqual(result.returncode, code, diagnostics)
        self.assertIn(contains, result.stdout + result.stderr, diagnostics)

    def test_unrelated_and_edit_denial(self):
        for harness in self.commands:
            with self.subTest(harness=harness):
                for _ in range(5):
                    allowed = self.payloads(harness, addition="var value = 1")
                    self.assert_hook(self.invoke(harness, "edit", allowed, label="allowed"), 0)
                    self.assert_hook(self.invoke(harness, "edit", self.payloads(harness), label="blocked"),
                                     2, b"adds Label3D/TextMesh")
                self.assert_hook(self.invoke(harness, "edit", self.payloads(harness, "tests/hook_probe.gd")), 0)
                unrelated = {"cwd": str(self.root), "tool_input": {"command": "git status"}}
                self.assert_hook(self.invoke(harness, "commit", unrelated), 0)

    def test_staged_docs_and_pending_add(self):
        path = self.root / "docs-note.md"
        path.write_text("[Missing](missing-target.md)\n", encoding="utf-8")
        git(self.root, "add", "--", "docs-note.md")
        # The contents in the index must be checked even after the local file is fixed.
        path.write_text("[Existing file](.godot-version)\n", encoding="utf-8")
        cwd = str(self.root / "tests")
        command = f'git -C "{self.root}" commit -m "docs"'
        for harness in self.commands:
            with self.subTest(harness=harness):
                payload = {"cwd": cwd, "tool_input": {"command": command}}
                for _ in range(5):
                    self.assert_hook(self.invoke(harness, "commit", payload, label="blocked"),
                                     2, b"BROKEN: docs-note.md -> missing-target.md")
        git(self.root, "add", "--", "docs-note.md")
        (self.root / "note with spaces.md").write_text("[Missing](another-missing.md)\n", encoding="utf-8")
        for harness in self.commands:
            self.assert_hook(self.invoke(harness, "commit", {"cwd": cwd, "tool_input": {"command": command}}), 0)
            roots = [str(self.root)]
            if sys.platform == "win32":
                # Git Bash writes C:/Users as /c/Users; the hook must not read it as C:/c/Users.
                roots.append("/" + self.root.drive[0].lower() + self.root.as_posix()[2:])
            for root in roots:
                pending = f'cd "{root}" && git add -- "note with spaces.md" && git commit -m "docs"'
                self.assert_hook(self.invoke(harness, "commit", {"cwd": cwd, "tool_input": {"command": pending}}),
                                 2, b"BROKEN: note with spaces.md -> another-missing.md")

    def test_launcher_failure(self):
        # Edit and commit gates block (exit 2). SessionStart cannot block, so it tells Claude on stdout instead.
        targets = {"context": "session-context", "edit": "guard-edit", "commit": "check-staged"}
        for hook, filename in targets.items():
            file = self.root / "scripts/agent" / f"{filename}.py"
            original = file.read_bytes()
            self.addCleanup(file.write_bytes, original)
            code = 0 if hook == "context" else 2
            for harness in self.commands:
                with self.subTest(harness=harness, hook=hook):
                    payload = self.payloads(harness) if hook == "edit" else {
                        "cwd": str(self.root), "tool_input": {"command": "git commit -m docs"}
                    }
                    for crashed in (False, True):
                        if crashed:
                            file.write_text('raise RuntimeError("fixture crashed")\n', encoding="utf-8")
                        result = self.invoke(harness, hook, payload, no_uv=not crashed)
                        self.assert_hook(result, code, b"fixture crashed" if crashed else b"uv")
                        if hook == "context":
                            self.assertIn(b"Live context unavailable", result.stdout)
                    file.write_bytes(original)

    def test_staged_skills_use_index_and_check_deletions(self):
        sources = {f"{CLAUDE}/{old}/SKILL.md": f"---\nname: {old}\ndescription: Fixture\n---\n\nShared text.\n".encode()
                   for old in PAIRS}
        sources[f"{CLAUDE}/apocalypse-rv-image-to-3d/references/profile.md"] = b"# Profile\n"
        for path in NATIVE:
            sources[path] = f"---\nname: {Path(path).parent.name}\ndescription: Native skill\n---\n\nNative body.\n".encode()
        for name, content in (sources | render_skills(sources, sources.__getitem__)).items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content)
        git(self.root, "add", "--", CLAUDE, CODEX)
        git(self.root, "-c", "user.name=Hook fixture", "-c", "user.email=fixture@example.invalid",
            "commit", "--quiet", "-m", "Skill fixtures")
        canonical = f"{CLAUDE}/apocalypse-rv-tests/SKILL.md"
        generated = f"{CODEX}/apocalypse-rv-tests/SKILL.md"
        reference = f"{CODEX}/apocalypse-rv-image-to-3d/references/profile.md"
        source = self.root / canonical
        output = self.root / generated
        original = source.read_bytes()
        original_output = output.read_bytes()
        source.write_bytes(original + b"\nShared fixture rule.\n")
        git(self.root, "add", "--", canonical)
        # Both worktree copies match while the index still contains the old copy.
        output.write_bytes(original_output + b"\nShared fixture rule.\n")
        cwd = str(self.root)
        commit = "git commit -m skills"
        for harness in self.commands:
            with self.subTest(harness=harness):
                self.assert_hook(self.invoke(harness, "commit", {"cwd": cwd, "tool_input": {"command": commit}}),
                                 2, f"{generated}: changed generated skill file".encode())
                pending = f"git add -- {generated} && {commit}"
                self.assert_hook(self.invoke(harness, "commit", {"cwd": cwd, "tool_input": {"command": pending}}), 0)
        source.write_bytes(original)
        output.write_bytes(original_output)
        git(self.root, "add", "--", canonical, generated)
        (self.root / reference).unlink()
        for harness in self.commands:
            with self.subTest(harness=harness):
                pending_delete = {"cwd": cwd, "tool_input": {"command": "git commit -am skills"}}
                self.assert_hook(self.invoke(harness, "commit", pending_delete),
                                 2, f"{reference}: missing generated skill file".encode())
        git(self.root, "add", "-u", "--", reference)
        for harness in self.commands:
            with self.subTest(harness=harness):
                payload = {"cwd": cwd, "tool_input": {"command": commit}}
                self.assert_hook(self.invoke(harness, "commit", payload),
                                 2, f"{reference}: missing generated skill file".encode())

    def test_commit_uses_the_rules_of_its_own_checkout(self):
        worktree = self.root / "other checkout"
        git(self.root, "worktree", "add", "--quiet", str(worktree), "-b", "other")
        foreign = self.root / "foreign"
        git(self.root, "init", "--quiet", str(foreign))
        for folder in (worktree, foreign):
            (folder / "note.md").write_text("[Missing](missing-target.md)\n", encoding="utf-8")
            git(folder, "add", "--", "note.md")

        def commit(folder):
            return self.invoke("Claude", "commit", {"cwd": str(folder), "tool_input": {"command": "git commit -m docs"}})

        # A checkout without its own checker still gets this copy's rules.
        self.assert_hook(commit(worktree), 2, b"BROKEN: note.md -> missing-target.md")
        self.assert_hook(commit(foreign), 0)
        checker = worktree / "scripts/agent/check-staged.py"
        checker.parent.mkdir(parents=True)
        checker.write_text('import sys\nprint("own rules", file=sys.stderr)\nsys.exit(2)\n', encoding="utf-8")
        self.assert_hook(commit(worktree), 2, b"own rules")
        checker.write_text("", encoding="utf-8")
        self.assert_hook(commit(worktree), 0)

    def test_codex_probe_fixture(self):
        probe = importlib.import_module("probe-codex-hooks")
        folder = probe.prepare(self.root)
        hooks = read_json(folder / ".codex/hooks.json")["hooks"]
        self.assertFalse((self.root / ".codex/hooks.json").exists())

        def invoke(event, tool=None, command=""):
            payload = {"hook_event_name": event, "tool_name": tool, "tool_input": {"command": command}}
            handler = hooks[event][0]["hooks"][0]["command"].split()
            return subprocess.run(handler, cwd=folder, input=json.dumps(payload), text=True,
                                  capture_output=True, check=True, timeout=15).stdout

        token = invoke("SessionStart").strip()
        self.assertRegex(token, r"SessionStart [a-f0-9]{12}$")
        invoke("PostCompact")
        for tool in ("Bash", "apply_patch"):
            self.assertEqual(invoke("PreToolUse", tool, "private arguments"), "")
            result = json.loads(invoke("PreToolUse", tool, "APRV_DENY_PROBE"))
            self.assertEqual(result["hookSpecificOutput"]["permissionDecision"], "deny")
        lines = (folder / "events.txt").read_text(encoding="utf-8").splitlines()
        self.assertEqual(lines, [token.split(": ")[1], "PostCompact", "Bash allow", "Bash deny",
                                 "apply_patch allow", "apply_patch deny"])

    def test_session_context(self):
        # Force missing executables even on hosts with every tool installed.
        (self.root / "tools.local.json").write_text(json.dumps({name: str(self.root / "no executable")
            for name in ("godot", "blender", "codex", "agy", "ffmpeg")}), encoding="utf-8")
        for harness in self.commands:
            with self.subTest(harness=harness):
                for _ in range(5):
                    result = self.invoke(harness, "context", {}, label="tools missing")
                    self.assert_hook(result, 0, b"- Machine:")
                    for text in (b"- Git: branch", b"- Versions in code:", b"- Automated checks:",
                                 b"- CI Godot tests on main:", b"- Last full local test run:", b"godot missing", b"codex missing",
                                 b"agy missing", b"ffmpeg missing", b"blender missing"):
                        self.assertIn(text, result.stdout)
                    self.assertEqual(b"ComfyUI" in result.stdout, os.name == "nt")


if __name__ == "__main__":
    utf8_console()
    unittest.main()
