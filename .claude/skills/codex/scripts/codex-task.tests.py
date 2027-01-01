"""Check landing contracts and resume validation with an offline Codex double."""

import contextlib
import importlib
import io
import json
import subprocess
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

task = importlib.import_module("codex-task")


class CodexTaskTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="codex task fixture ")
        self.addCleanup(directory.cleanup)
        self.fixture = Path(directory.name).resolve()
        self.root = self.fixture / "repo"
        self.root.mkdir()
        self.scratch = ".codex-task"
        self.brief = self.fixture / "brief.md"
        self.brief.write_text('Fixture task with "quotes" and 草稿.', encoding="utf-8")
        self.identifier = str(uuid4())
        self.sessions = self.fixture / "sessions"
        self.sessions.mkdir()
        self.cli_calls = []
        self.rollout_events = []

    def run_task(self, name, *options, error=None):
        out = self.fixture / name
        output, stderr = io.StringIO(), io.StringIO()

        def fake_cli(command, *, stdin, stdout, **kwargs):
            self.cli_calls.append(command)
            self.assertIn(self.brief.read_bytes(), stdin.read())
            Path(command[command.index("-o") + 1]).write_text("fake Codex answer", encoding="utf-8")
            stdout.write(f"session id: {self.identifier}\ntokens used\n123\n".encode())
            if self.rollout_events:
                now = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
                with (self.sessions / f"rollout-fixture-{self.identifier}.jsonl").open("a", encoding="utf-8") as log:
                    for event in self.rollout_events:
                        log.write(json.dumps({"timestamp": now, **event}) + "\n")
            return subprocess.CompletedProcess(command, 0)

        with (patch.object(task, "find_codex", return_value="codex"),
              patch.object(task, "git", side_effect=lambda directory, *args: subprocess.CompletedProcess(
                  args, 0, stdout=f"codex/{directory.name}\n")),
              patch.object(task.subprocess, "run", side_effect=fake_cli),
              contextlib.redirect_stdout(output), contextlib.redirect_stderr(stderr)):
            code = task.main(["--brief-file", str(self.brief), "--out-dir", str(out), "--effort", "high", *options],
                             root=self.root, sessions=self.sessions)
        if error is not None:
            self.assertEqual(code, 1, output.getvalue())
            self.assertIn(error, stderr.getvalue())
            self.assertFalse(out.exists())
            return ""
        self.assertEqual(code, 0, stderr.getvalue())
        self.assertIn("fake Codex answer", output.getvalue())
        self.output = output.getvalue()
        return (out / "brief-sent.md").read_text(encoding="utf-8")

    def worktree(self, topic):
        directory = self.root / self.scratch / "agent-work" / topic
        directory.mkdir(parents=True)
        return directory

    def test_landings_and_resume(self):
        for landing in ("main", "pr"):
            with self.subTest(landing=landing):
                topic = f"fixture-{landing}"
                self.worktree(topic)
                options = ["--mode", "write", "--topic", topic]
                initial = self.run_task(f"{landing}-initial", *options, "--landing", landing)
                self.assertIn(f"worktree: {self.root / self.scratch / 'agent-work' / topic}", self.output)
                if landing == "main":
                    self.assertIn("git push origin HEAD:main", initial)
                    self.assertNotIn("gh pr create", initial)
                    self.assertNotIn("PR_READY", initial)
                else:
                    self.assertNotIn("HEAD:main", initial)
                    self.assertIn("Never push to main", initial)
                    self.assertIn(f"git push -u origin HEAD:refs/heads/codex/{topic}", initial)
                    self.assertIn(f"gh pr create --base main --head codex/{topic}", initial)
                    self.assertIn("PR: URL", initial)
                command = self.cli_calls[-1]
                self.assertEqual(command[command.index("--service-tier") + 1], "default")
                resumed = [*options, "--resume", self.identifier, "--force-resume"]
                self.assertEqual(self.run_task(f"{landing}-resumed", *resumed, "--landing", landing), initial)
                command = self.cli_calls[-1]
                resume = command.index("resume")
                self.assertEqual(command[resume + 1], self.identifier)
                self.assertIn("--approve-for-me", command[:resume])
                self.assertNotIn("--add-dir", command)
                self.assertNotIn("-c", command)
                self.assertNotIn("--service-tier", command)
                other = "main" if landing == "pr" else "pr"
                self.run_task(f"{landing}-mismatch", *resumed, "--landing", other, error=f"was started with --landing {landing}")
                self.run_task(f"{landing}-missing", *resumed, error="requires --landing main or --landing pr")

    def test_project_settings(self):
        self.scratch = "build cache"
        data = self.fixture / "user data"
        file = self.root / task.SETTINGS
        file.parent.mkdir()
        values = {"codex": "project codex", "scratch": self.scratch, "writable_dirs": [str(data)],
                  "write_rules": "- Run {the} checks.", "image_rules": "- No text.", "held_changes": "a file format"}
        file.write_text(f"def settings(root):\n    return {values!r}\n", encoding="utf-8")
        directory = self.worktree("fixture")
        options = ["--mode", "write", "--topic", "fixture", "--landing"]
        sent = self.run_task("main", *options, "main")
        self.assertIn("- Run {the} checks.\n- The user chose to land directly", sent)
        self.assertIn("large architecture change, or it would change a file format.", sent)
        self.assertEqual(self.cli_calls[-1][0], "project codex")
        self.assertEqual(self.cli_calls[-1][self.cli_calls[-1].index("--add-dir") + 1], str(data))
        self.assertTrue((directory / self.scratch / "codex-task-sessions" / f"{self.identifier}.landing").is_file())
        self.assertFalse((self.root / ".codex-task").exists())
        self.assertIn("a file format that the brief does not say the user approved", self.run_task("pr", *options, "pr"))
        self.assertIn("- No text.", self.run_task("image", "--mode", "image"))
        file.write_text("def settings(root):\n    return {'typo': 1}\n", encoding="utf-8")
        self.run_task("unknown", "--mode", "read", error="unknown settings typo")

    def test_default_scratch_is_ignored(self):
        directory = self.worktree("fixture")
        self.run_task("write", "--mode", "write", "--topic", "fixture", "--landing", "main")
        for checkout in (self.root, directory):
            self.assertEqual((checkout / ".codex-task/.gitignore").read_text(encoding="utf-8"), "*\n")

    def test_fast_is_opt_in(self):
        self.run_task("standard")
        self.run_task("fast", "--fast")
        tiers = [command[command.index("--service-tier") + 1] for command in self.cli_calls]
        self.assertEqual(tiers, ["default", "fast"])
        self.worktree("fast-resume")
        options = ["--mode", "write", "--topic", "fast-resume", "--landing", "main"]
        self.run_task("write", *options)
        self.run_task("resume", *options, "--resume", self.identifier, "--fast", error="--fast works only on a new run")

    def test_image_mode(self):
        reference = self.fixture / "reference image.png"
        reference.write_bytes(b"fixture")
        sent = self.run_task("image", "--mode", "image", "--image", str(reference))
        self.assertIn("built-in image_gen tool", sent)
        command = self.cli_calls[-1]
        self.assertEqual(command[command.index("-s") + 1], "workspace-write")
        self.assertEqual(Path(command[command.index("-C") + 1]), (self.fixture / "image").resolve())
        self.assertEqual(Path(command[command.index("-i") + 1]), reference.resolve())
        self.run_task("no-image", "--mode", "image", "--image", str(self.fixture / "none.png"), error="image not found")
        self.run_task("wrong-mode", "--mode", "read", "--image", str(reference), error="only supported in image mode")

    def test_requires_landing_and_known_session(self):
        options = ["--mode", "write", "--topic", "fixture-main"]
        self.worktree("fixture-main")
        self.run_task("missing", *options, error="requires --landing main or --landing pr")
        self.run_task("unrecorded", *options, "--landing", "main", "--resume", self.identifier,
                      error="no landing choice recorded")

    def test_resume_token_limit(self):
        self.worktree("fixture-main")
        options = ["--mode", "write", "--topic", "fixture-main", "--landing", "main"]
        self.run_task("initial", *options)
        usage = {"input_tokens": 200_000, "cached_input_tokens": 50_000, "output_tokens": 1}
        (self.sessions / f"rollout-fixture-{self.identifier}.jsonl").write_text(
            json.dumps({"payload": {"info": {"total_token_usage": usage}}}) + "\n", encoding="utf-8")
        self.run_task("over-limit", *options, "--resume", self.identifier, error="150,001 tokens")
        self.run_task("forced", *options, "--resume", self.identifier, "--force-resume")

    def test_usage_report(self):
        self.run_task("no-log", "--mode", "read")
        self.assertIn("usage: no session log", self.output)

        def tokens(total, cached, output, five_hour, weekly):
            return {"type": "event_msg", "payload": {"type": "token_count", "info": {"total_token_usage": {
                "input_tokens": total, "cached_input_tokens": cached, "output_tokens": output}},
                "rate_limits": {"primary": {"used_percent": five_hour, "resets_at": 1_000_000},
                                "secondary": {"used_percent": weekly, "resets_at": 2_000_000}}}}

        earlier = {"timestamp": "2026-01-01T00:00:00Z", **tokens(1_000_000, 900_000, 50_000, 1, 1)}
        (self.sessions / f"rollout-fixture-{self.identifier}.jsonl").write_text(json.dumps(earlier) + "\n", encoding="utf-8")
        # This run adds 300k uncached, 2.7M cached and 30k output tokens: 117 Astra credits, a third on the plan.
        self.rollout_events = [{"type": "turn_context", "payload": {"model": "gpt-6.3-astra"}},
                               tokens(2_000_000, 1_800_000, 60_000, 10, 2),
                               tokens(4_000_000, 3_600_000, 80_000, 14, 3)]
        self.run_task("astra", "--mode", "read")
        self.assertIn("usage: ~39.0 plan credits, 5h limit 10% -> 14%, weekly limit 2% -> 3%", self.output)


if __name__ == "__main__":
    unittest.main()
