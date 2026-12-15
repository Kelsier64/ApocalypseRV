"""Exercise the versioned Git hook and the CI path in disposable clones."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from tooling import ROOT, git


class GitHooks(unittest.TestCase):
    def setUp(self):
        scratch = ROOT / ".godot"
        scratch.mkdir(exist_ok=True)
        folder = tempfile.TemporaryDirectory(prefix="git hook ", dir=scratch)
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        git(self.root, "init", "-q")
        git(self.root, "config", "user.name", "Hook fixture")
        git(self.root, "config", "user.email", "fixture@example.invalid")
        git(self.root, "config", "commit.gpgSign", "false")
        shutil.copytree(ROOT / ".githooks", self.root / ".githooks")
        shutil.copytree(ROOT / "scripts/agent", self.root / "scripts/agent",
                        ignore=shutil.ignore_patterns("__pycache__", "*.gd", "*.uid"))
        self.stage("player/item.gd", "extends Node\n")
        self.commit()

    def stage(self, name, text):
        path = self.root / name
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_text(text, encoding="utf-8")
        git(self.root, "add", "--", name)
        return path

    def script(self, name, *args, fails=None):
        result = subprocess.run([sys.executable, f"scripts/agent/{name}.py", *args], cwd=self.root,
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 1 if fails else 0, result.stdout + result.stderr)
        if fails:
            self.assertIn(fails, result.stderr)

    def commit(self, *args, fails=None):
        result = git(self.root, "commit", "-qm", "fixture", *args, check=False)
        self.assertEqual(result.returncode, 1 if fails else 0, result.stderr)
        if fails:
            self.assertIn(fails, result.stderr)

    def test_install_respects_other_hooks(self):
        hook = self.root / ".git/hooks/pre-push"
        hook.parent.mkdir(exist_ok=True)
        hook.write_text("#!/bin/sh\n", encoding="utf-8")
        self.script("install-hooks", fails="Existing hooks")
        git(self.root, "config", "core.hooksPath", "other")
        self.script("install-hooks", fails="Existing core.hooksPath")
        self.assertEqual(git(self.root, "config", "core.hooksPath").stdout.strip(), "other")

    def test_index_and_partial_commit(self):
        self.script("install-hooks")
        self.script("install-hooks")
        path = self.stage("player/item.gd", "var hint = Label3D.new()\n")
        path.write_text("extends Node\nvar clean = true\n", encoding="utf-8")
        self.commit(fails="Label3D/TextMesh")
        self.stage("note with spaces.md", "[missing](missing.md)\n")
        self.commit("--", "player/item.gd")
        self.commit(fails="BROKEN")
        self.stage("note with spaces.md", "[ok](player/item.gd)\n")
        self.commit()

    def test_ci_sees_entire_push_even_without_local_hooks(self):
        base = git(self.root, "rev-parse", "HEAD").stdout.strip()
        self.stage("player/item.gd", "var hint = TextMesh.new()\n")
        self.commit()
        self.stage("note.md", "[ok](player/item.gd)\n")
        self.commit()
        self.script("check-staged", "--base", "HEAD^")
        self.script("check-staged", "--base", base, fails="Label3D/TextMesh")
        self.stage("player/item.gd", "extends Node\n")
        self.commit()
        self.script("check-staged", "--base", base)


if __name__ == "__main__":
    unittest.main()
