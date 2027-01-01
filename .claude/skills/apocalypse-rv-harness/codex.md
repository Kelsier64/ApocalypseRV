<!-- codex-only: layout -->
Keep persistent Codex guidance in [AGENTS.md](../../../AGENTS.md), tool settings in `.codex/config.toml`, and project skills in `.codex/skills/`. Open Claude's entry point and settings when a shared change affects them.

For a delegated write run, pass the user's choice as `--landing main` or `--landing pr` to [codex-task.py](../../../.claude/skills/codex/scripts/codex-task.py). Resume with the same topic, session ID, and landing choice. The wrapper checks the per-session record in the topic worktree's ignored `.godot/` directory. Start a fresh run with the explicit landing choice if the record is unavailable. After modifying the wrapper, run `uv run .claude/skills/codex/scripts/codex-task.tests.py` for offline coverage of its instructions and resume validation. This project's rules for the wrapper are in [codex-project.py](../../../.claude/codex-project.py).
<!-- /codex-only -->
