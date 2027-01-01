"""Check that the codex skill's runner accepts this repository's settings."""

import importlib
import sys
import unittest

from tooling import ROOT

sys.path.insert(0, str(ROOT / ".claude/skills/codex/scripts"))
task = importlib.import_module("codex-task")


class CodexProjectTests(unittest.TestCase):
    def test_contract_holds_the_project_rules(self):
        self.assertEqual(task.ROOT, ROOT)
        settings = task.project_settings(ROOT)
        self.assertEqual(settings["scratch"], ".godot")
        self.assertTrue(settings["writable_dirs"])
        self.assertIn("readable text", settings["image_rules"])
        contract = task.write_contract(settings, ROOT, "codex/fixture", "pr")
        for text in ("scripts/test.py", ".codex/skills/apocalypse-rv-tests/SKILL.md", "ISSUES.md", "Godot", "generation_version"):
            self.assertIn(text, contract)
        self.assertTrue((ROOT / ".codex/skills/apocalypse-rv-tests/SKILL.md").is_file())


if __name__ == "__main__":
    unittest.main()
