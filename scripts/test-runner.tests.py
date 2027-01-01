"""Exercise the runner without a Godot installation."""

import contextlib
import ctypes
import hashlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from agent import engine
from agent.tooling import find_tool, require_tool

SPEC = importlib.util.spec_from_file_location("godot_test_runner", Path(__file__).with_name("test.py"))
runner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runner)

ENGINE = r"""
import json
import subprocess
import sys
import time
from pathlib import Path

args = sys.argv[1:]
if args == ["--version"]:
    print("4.7.2.stable.double.runner-self-test")
    sys.exit(0)
log = Path(args[args.index("--log-file") + 1])
root = Path(args[args.index("--path") + 1])
mode = (root / "mode.txt").read_text()
log.with_suffix(".args").write_text(json.dumps(args))
if "-s" not in args:
    log.write_text("ERROR: broken import" if mode == "import" else "Import complete")
elif args[args.index("-s") + 1].endswith("main_scene_smoke.gd"):
    log.write_text("PASS: unrelated test" if mode == "smoke" else "PASS: WORLD_READY_FOR_PLAY")
elif mode == "timeout":
    child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
    (root / "descendant.pid").write_text(str(child.pid))
    time.sleep(60)
else:
    log.write_text({
        "pass": "ERROR: Failed to read the root certificate store.\nPASS: mock check",
        "script": "SCRIPT ERROR: intentional mock error\nPASS: misleading marker",
        "nomarker": "Finished without a marker",
        "empty": "",
        "exit": "PASS: misleading marker",
    }[mode])
    sys.exit(7 if mode == "exit" else 0)
"""


def process_running(pid):
    if os.name == "nt":
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.restype = ctypes.c_void_p
        kernel.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_ulong)]
        kernel.CloseHandle.argtypes = [ctypes.c_void_p]
        handle = kernel.OpenProcess(0x1000, False, pid)
        if not handle:
            return False
        try:
            code = ctypes.c_ulong()
            return bool(kernel.GetExitCodeProcess(handle, ctypes.byref(code)) and code.value == 259)
        finally:
            kernel.CloseHandle(handle)
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    stat = Path(f"/proc/{pid}/stat")
    if stat.is_file():
        # A reparented process can remain as a zombie briefly on Linux.
        return stat.read_text().rsplit(")", 1)[1].strip()[0] != "Z"
    return True


class RunnerTests(unittest.TestCase):
    def setUp(self):
        scratch = runner.ROOT / ".godot"
        scratch.mkdir(exist_ok=True)
        directory = tempfile.TemporaryDirectory(prefix="runner fixture with spaces ", dir=scratch)
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / "tests").mkdir()
        for name in ("test_alpha.gd", "test_bravo.gd"):
            (self.root / "tests" / name).touch()
        (self.root / ".godot").mkdir()
        (self.root / ".godot/global_script_class_cache.cfg").touch()
        (self.root / ".godot-version").write_text("4.7.2")
        self.mock = self.root / "mock-engine.py"
        self.mock.write_text(ENGINE, encoding="utf-8")

    def test_discovers_installer_godot(self):
        with patch.dict(os.environ, {"GODOT_EXE": "", "GODOT4": sys.executable, "GODOT": ""}):
            self.assertEqual(find_tool("godot", root=self.root), Path(sys.executable).resolve())

    def test_rejects_an_official_engine(self):
        engine.check_version(self.root, "4.7.2.stable.double.custom_build.ed1daf0bf")
        with self.assertRaisesRegex(ValueError, "project's Godot build"):
            engine.check_version(self.root, "4.7.2.stable.official.ed1daf0bf")

    @unittest.skipUnless(os.name == "nt", "The project only builds Godot for Windows")
    def test_downloads_the_project_engine_once(self):
        archive = io.BytesIO()
        with zipfile.ZipFile(archive, "w") as files:
            files.writestr("godot.exe", "engine")
        manifest = {"release": "test-1", "repository": "owner/name", "archive": "engine.zip", "sha256": "0" * 64}
        path = self.root / engine.MANIFEST
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps(manifest))
        cache = self.root / "cache"
        none_set = {name: "" for name in ("GODOT_EXE", "GODOT4", "GODOT")}
        with (patch.dict(os.environ, none_set), contextlib.redirect_stdout(io.StringIO()),
              patch.object(engine, "home", side_effect=lambda release: cache / release),
              patch.object(engine.urllib.request, "urlopen",
                           side_effect=lambda *args, **options: io.BytesIO(archive.getvalue())) as download):
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                require_tool("godot", root=self.root)
            self.assertEqual(list(cache.iterdir()), [])
            manifest["sha256"] = hashlib.sha256(archive.getvalue()).hexdigest()
            path.write_text(json.dumps(manifest))
            self.assertIsNone(find_tool("godot", root=self.root))
            for _ in range(2):
                self.assertEqual(require_tool("godot", root=self.root).read_text(), "engine")
            self.assertEqual(download.call_count, 2)

    def test_selection(self):
        cases = [
            (None, False, False, ["test_alpha.gd", "test_bravo.gd", "main-scene"]),
            (["test_bravo.gd,test_alpha.gd", "test_a*.gd"], False, False, ["test_alpha.gd", "test_bravo.gd"]),
            (["test_bravo.gd"], True, False, ["test_bravo.gd", "main-scene"]),
            (None, False, True, ["main-scene"]),
        ]
        for filters, smoke, only, expected in cases:
            self.assertEqual(runner.select_checks(self.root, filters, smoke, only), expected)
        for filters, only, message in [
            (["test_alpha.gd", "missing*"], False, "No tests discovered"),
            (["test_alpha.gd,"], False, "cannot be empty"),
            ([], False, "At least one"),
            (["test_alpha.gd"], True, "cannot be combined"),
        ]:
            with self.subTest(filters=filters), self.assertRaisesRegex(ValueError, message):
                runner.select_checks(self.root, filters, False, only)

    def test_shards_cover_every_check_once(self):
        checks = [f"test_{number}.gd" for number in range(7)] + ["main-scene"]
        self.assertEqual(runner.take_shard(checks, None), checks)
        for count in (1, 3, 8):
            parts = [runner.take_shard(checks, (index, count)) for index in range(1, count + 1)]
            self.assertEqual(sorted(sum(parts, [])), sorted(checks))
            self.assertLessEqual(max(map(len, parts)) - min(map(len, parts)), 1)
        with self.assertRaisesRegex(ValueError, "holds none"):
            runner.take_shard(checks, (9, 9))
        self.assertEqual(runner.parse_args(["--shard", "2/3"]).shard, (2, 3))
        for text in ("0/3", "4/3", "2", "a/b"):
            with self.subTest(text=text), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                runner.parse_args(["--shard", text])

    def run_mock(self, mode, *arguments, failure=None):
        (self.root / "mode.txt").write_text(mode)
        root = self.root / ".godot/test-logs"
        before = set(root.glob("*/results.json"))
        args = runner.parse_args(["--timeout-seconds", "3", *arguments])
        checks = runner.take_shard(
            runner.select_checks(self.root, args.test_filter, args.smoke, args.smoke_only), args.shard)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            if failure is None:
                runner.run_suite(self.root, [sys.executable, self.mock], args, checks)
            else:
                with self.assertRaisesRegex(ValueError, failure):
                    runner.run_suite(self.root, [sys.executable, self.mock], args, checks)
        after = set(root.glob("*/results.json")) - before
        self.assertEqual(len(after), 1)
        self.assertIn("Slowest checks:", output.getvalue())
        return json.loads(after.pop().read_text(encoding="utf-8"))

    def test_success_and_real_time(self):
        report = self.run_mock("pass")
        self.assertEqual([row["name"] for row in report["results"]], ["import", "test_alpha", "test_bravo", "main-scene"])
        self.assertTrue(all(row["status"] == "PASS" for row in report["results"]))
        args = Path(report["results"][1]["log"]).with_suffix(".args").read_text()
        self.assertIn('"--fixed-fps", "60"', args)
        report = self.run_mock("pass", "--test-filter", "test_alpha.gd", "--real-time", "--skip-import")
        self.assertTrue(report["metadata"]["real_time"])
        self.assertFalse(report["metadata"]["import"])
        self.assertNotIn("--fixed-fps", Path(report["results"][0]["log"]).with_suffix(".args").read_text())

    def test_shard_report(self):
        report = self.run_mock("pass", "--shard", "1/2")
        self.assertEqual([row["name"] for row in report["results"]], ["import", "test_alpha", "main-scene"])
        self.assertEqual(report["metadata"]["mode"], "shard-1-of-2")

    def test_stops_on_failures(self):
        for mode, detail, status in [
            ("exit", "Exit code 7", "FAIL"),
            ("script", "SCRIPT ERROR:", "FAIL"),
            ("nomarker", "Missing PASS marker", "FAIL"),
            ("empty", "Empty engine log", "FAIL"),
            ("timeout", "Exceeded 3 seconds", "TIMEOUT"),
        ]:
            with self.subTest(mode=mode):
                report = self.run_mock(mode, "--skip-import", failure="test_alpha failed")
                self.assertEqual(len(report["results"]), 1)
                self.assertEqual(len(report["selected"]), 3)
                self.assertEqual(report["results"][0]["status"], status)
                self.assertIn(detail, report["results"][0]["detail"])
        descendant = int((self.root / "descendant.pid").read_text())
        deadline = time.monotonic() + 2
        while process_running(descendant) and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertFalse(process_running(descendant), "Timeout left a live descendant")

    def test_import_and_smoke(self):
        for options in ([], ["--keep-going"]):
            report = self.run_mock("import", *options, failure="import failed")
            self.assertEqual([row["name"] for row in report["results"]], ["import"])
        report = self.run_mock("smoke", "--smoke-only", "--skip-import", failure="main-scene failed")
        self.assertEqual(report["results"][0]["detail"], "Missing PASS marker")

    def test_keep_going(self):
        report = self.run_mock("exit", "--keep-going", failure="2 checks failed: test_alpha, test_bravo")
        self.assertEqual([row["name"] for row in report["results"]], ["import", "test_alpha", "test_bravo", "main-scene"])
        self.assertEqual([row["status"] for row in report["results"]], ["PASS", "FAIL", "FAIL", "PASS"])
        self.assertTrue(report["metadata"]["keep_going"])


if __name__ == "__main__":
    unittest.main()
