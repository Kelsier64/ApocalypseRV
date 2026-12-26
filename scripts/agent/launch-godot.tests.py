"""Exercise the launcher's import check without a Godot installation."""

import contextlib
import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import import_cache

SPEC = importlib.util.spec_from_file_location("launch_godot", Path(__file__).with_name("launch-godot.py"))
launcher = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(launcher)

IMPORTED = ".godot/imported/hum.wav-" + "a" * 32
# Stands in for Godot: records the run and, unless told to fail, caches the one class and the one asset.
ENGINE = f"""
import hashlib, sys
from pathlib import Path
root = Path(sys.argv[sys.argv.index("--path") + 1])
with (root / ".godot/runs").open("a") as runs:
    runs.write("run ")
if (root / "fail").exists():
    sys.exit(3)
(root / ".godot/global_script_class_cache.cfg").write_text(
    'list=[{{"class": &"Lamp",\\n"path": "res://props/lamp.gd"\\n}}]')
(root / ".godot/imported").mkdir(exist_ok=True)
(root / "{IMPORTED}.sample").touch()
(root / "{IMPORTED}.md5").write_text(hashlib.md5((root / "hum.wav").read_bytes()).hexdigest())
"""


class ImportCheck(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        subprocess.run(["git", "init", "-q", self.root], check=True)
        self.put(".gitignore", ".godot/\n")
        self.put("props/lamp.gd", "@tool\nclass_name Lamp\nextends Node\n")
        self.put("plain.gd", "extends Node\n# class_name Comment\n")
        self.put("art_source/.gdignore", "")
        self.put("art_source/tool.gd", "class_name Ignored\n")
        self.put("hum.wav", "one")
        self.put("hum.wav.import", f'[deps]\nsource_file="res://hum.wav"\ndest_files=["res://{IMPORTED}.sample"]\n')
        self.put("engine.py", ENGINE)

    def put(self, path, text):
        (self.root / path).parent.mkdir(parents=True, exist_ok=True)
        (self.root / path).write_text(text, encoding="utf-8")

    def stale(self):
        return import_cache.stale_entries(self.root)

    def refresh(self, *engine_args):
        errors = io.StringIO()
        with contextlib.redirect_stderr(errors):
            launcher.refresh_imports([sys.executable, self.root / "engine.py"], engine_args, self.root)
        return errors.getvalue()

    def runs(self):
        path = self.root / ".godot/runs"
        return len(path.read_text().split()) if path.is_file() else 0

    def touch_later(self, path):
        later = (self.root / f"{IMPORTED}.md5").stat().st_mtime + 60
        os.utime(self.root / path, (later, later))

    def test_imports_once(self):
        self.assertEqual(self.stale(), ["hum.wav", "Lamp"])
        self.assertIn("hum.wav, Lamp", self.refresh("res://main.tscn"))
        self.assertEqual(self.stale(), [])
        self.assertEqual(self.refresh("res://main.tscn"), "")
        self.assertEqual(self.runs(), 1)

    def test_runs_that_need_no_check(self):
        for argument in ("--import", "--editor", "-e", "--version"):
            self.assertEqual(self.refresh(argument), "")
        self.assertEqual(self.runs(), 0)

    def test_moved_and_new_classes(self):
        self.refresh()
        self.put("props/horn.gd", "class_name Horn extends Node\n")
        self.assertEqual(self.stale(), ["Horn"])
        (self.root / "props/horn.gd").unlink()
        (self.root / "props/lamp.gd").rename(self.root / "lamp.gd")
        self.assertEqual(self.stale(), ["Lamp"])

    def test_only_changed_content_counts(self):
        self.refresh()
        self.touch_later("hum.wav")
        self.touch_later("props/lamp.gd")
        self.assertEqual(self.stale(), [])
        self.put("hum.wav", "two")
        self.touch_later("hum.wav")
        self.assertEqual(self.stale(), ["hum.wav"])

    def test_reports_what_an_import_leaves(self):
        self.put("props/horn.gd", "class_name Horn\n")
        self.assertIn("did not pick up Horn.", self.refresh())

    def test_failed_import_stops_the_launch(self):
        self.put("fail", "")
        with self.assertRaisesRegex(ValueError, "exit code 3"):
            self.refresh()


class HiddenRuns(unittest.TestCase):
    def test_nobody_hears_a_hidden_run(self):
        run = ["res://main.tscn", "--", "--capture"]
        self.assertEqual(launcher.silenced(run), ["--audio-driver", "Dummy", *run])

    def test_sound_that_was_asked_for_stays(self):
        for run in (["--audio-driver", "WASAPI", "res://main.tscn"], ["--write-movie", "review.avi", "res://main.tscn"]):
            self.assertEqual(launcher.silenced(run), run)


if __name__ == "__main__":
    unittest.main()
