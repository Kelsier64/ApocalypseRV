"""Check the skill renderer and CLI against isolated fixture trees."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from skill_sync import CLAUDE, CODEX, COMMAND, NATIVE, PAIRS, check_portable
from tooling import ROOT, utf8_console


class SkillSyncTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="skill sync ")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.scripts = self.root / "scripts/agent"
        self.scripts.mkdir(parents=True)
        for script in ("sync-skills.py", "skill_sync.py", "tooling.py", "engine.py"):
            shutil.copyfile(ROOT / "scripts/agent" / script, self.scripts / script)
        for path in NATIVE:
            self.write(path, f"---\nname: {Path(path).parent.name}\ndescription: Native skill\n---\n\nNative body.\n".encode())
        for old in PAIRS:
            self.write(f"{CLAUDE}/{old}/SKILL.md",
                       f"---\nname: {old}\ndescription: Shared description\n---\n\nShared body.\n".encode())
        self.source = f"{CLAUDE}/apocalypse-rv-image-to-3d"
        self.target = f"{CODEX}/apocalypse-rv-image-to-3d"

    def write(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def run_sync(self, *args, code=0):
        result = subprocess.run([sys.executable, self.scripts / "sync-skills.py", *args], cwd=self.root,
                                capture_output=True, text=True, encoding="utf-8", timeout=10)
        diagnostics = result.stdout + result.stderr
        self.assertEqual(result.returncode, code, diagnostics)
        return diagnostics

    def test_render_variants_links_and_references(self):
        skill = f"{self.source}/SKILL.md"
        source = (self.root / skill).read_bytes()
        block = (b"[Tests](../apocalypse-rv-tests/SKILL.md)\n\n"
                 b"<!-- claude-only: wait -->\nClaude tool.\n<!-- /claude-only -->\n"
                 b"<!-- claude-only: approval -->\nClaude approval.\n<!-- /claude-only -->\n")
        self.write(skill, (source + block).replace(b"\n", b"\r\n"))
        self.write(f"{self.source}/codex.md", b"<!-- codex-only: wait -->\nCodex tool.\n<!-- /codex-only -->\n")
        self.write(f"{self.source}/references/nested/profile.md",
                   b"[Tests](../../../apocalypse-rv-tests/SKILL.md#select)\n")
        self.write(f"{self.source}/references/attachment.bin", b"\0\r\n\xff")
        self.write(f"{CLAUDE}/agy/SKILL.md", b"Claude only")
        self.run_sync()
        target = (self.root / f"{self.target}/SKILL.md").read_bytes()
        header = f"---\n# Generated from {skill} by `{COMMAND}`.\n".encode()
        self.assertTrue(target.startswith(header))
        self.assertIn(b"name: apocalypse-rv-image-to-3d\ndescription: Shared description\n", target)
        self.assertIn(b"Shared body.\n[Tests](../apocalypse-rv-tests/SKILL.md)\n\nCodex tool.\n", target)
        self.assertNotIn(b"Claude tool.", target)
        self.assertNotIn(b"Claude approval.", target)
        self.assertNotIn(b"-only", target)
        self.assertFalse((self.root / f"{self.target}/codex.md").exists())
        reference = (self.root / f"{self.target}/references/nested/profile.md").read_bytes()
        self.assertTrue(reference.startswith(f"<!-- Generated from {self.source}/references/".encode()))
        self.assertIn(b"[Tests](../../../apocalypse-rv-tests/SKILL.md#select)\n", reference)
        self.assertEqual((self.root / f"{self.target}/references/attachment.bin").read_bytes(), b"\0\r\n\xff")
        self.assertTrue((self.root / f"{CLAUDE}/agy/SKILL.md").is_file())
        self.assertFalse((self.root / f"{CODEX}/agy").exists())

    def test_check_catches_missing_extra_and_changed_without_writing(self):
        self.run_sync()
        skill = f"{self.target}/SKILL.md"
        local = self.root / skill
        original = local.read_bytes()
        self.write(skill, original.replace(b"\n", b"\r\n"))
        self.run_sync("--check")
        self.write(skill, b"drift\n")
        extra = f"{self.target}/old.md"
        self.write(extra, b"obsolete\n")
        missing = f"{CODEX}/apocalypse-rv-tests/SKILL.md"
        (self.root / missing).unlink()
        problems = self.run_sync("--check", code=1)
        for path, status in ((skill, "changed"), (extra, "extra"), (missing, "missing")):
            self.assertIn(f"{path}: {status} generated skill file", problems)
        self.assertEqual(local.read_bytes(), b"drift\n")
        self.assertTrue((self.root / extra).exists())
        self.assertFalse((self.root / missing).exists())
        (self.root / extra).unlink()
        self.run_sync()
        self.run_sync("--check")

    def test_native_skills_survive_generation_and_are_checked(self):
        name = sorted(NATIVE)[0]
        path = self.root / name
        original = path.read_bytes()
        self.run_sync()
        self.run_sync("--check")
        self.assertEqual(path.read_bytes(), original)
        self.write(name, b"bad metadata\n")
        self.assertIn("expected name", self.run_sync("--check", code=1))
        path.unlink()
        self.assertIn("missing native", self.run_sync("--check", code=1))

    def test_invalid_markers_and_unused_fragments_fail(self):
        skill = self.root / self.source / "SKILL.md"
        original = skill.read_bytes()
        skill.write_bytes(original + b"<!-- claude-only: open -->\n")
        self.assertIn("unclosed claude-only block", self.run_sync(code=1))
        self.assertFalse((self.root / self.target).exists())
        skill.write_bytes(original)
        self.write(f"{self.source}/codex.md", b"<!-- codex-only: unused -->\nCodex tool.\n<!-- /codex-only -->\n")
        self.assertIn("missing claude-only blocks for unused", self.run_sync("--check", code=1))

    def test_unprefixed_skills_hold_no_project_content(self):
        def problems(text, folder="generic"):
            path = f"{CLAUDE}/{folder}/SKILL.md"
            tracked = {path, f"{CLAUDE}/{folder}/notes.md", "core/items.gd", "GOALS.md", "CLAUDE.md"}
            return check_portable(tracked, lambda name: text.encode() if name == path else b"")

        for text in ("Built for ApocalypseRV.", "Run Godot.", "Read core/items.gd.", "Look in `core/`.", "Update GOALS.md.",
                     "[Rules](../../../CLAUDE.md#git)", "[Other](../other/SKILL.md)"):
            with self.subTest(text=text):
                self.assertIn(f"{CLAUDE}/generic/SKILL.md:1: ", problems(text)[0])
                self.assertEqual(problems(text, "apocalypse-rv-tests"), [])
        for text in ("Follow CLAUDE.md.", "[Notes](notes.md#a)", "[Site](https://example.com/core/items.gd)", "The core rules.",
                     "Use .claude/settings.json and src/main.py."):
            with self.subTest(text=text):
                self.assertEqual(problems(text), [])


if __name__ == "__main__":
    utf8_console()
    unittest.main()
