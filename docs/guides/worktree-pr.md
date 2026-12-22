# Worktree and pull request

Steps for a large change after the user picks a worktree over `main`. [CLAUDE.md](../../CLAUDE.md#git) says which changes qualify and when to ask.

- **Start.** Run `git fetch`, then `git worktree add .claude/worktrees/<topic> -b claude/<topic> origin/main`. Work and run Godot there (run the tools from that checkout; the first Godot run imports from scratch).
- **Finish.** Rebase onto a fresh `origin/main` before the first push, then `git push -u origin HEAD` and `gh pr create`. The body says what changed, the test results, and what was not verified. Give the user the link and stop.
- Follow-ups go to the same branch as new commits. After the first push, merge `origin/main` in instead of rebasing.
- Merge only when the user says so: `gh pr merge <n> --squash --delete-branch`. Then `git worktree remove` the worktree, `git branch -D` the local branch, and fetch.
