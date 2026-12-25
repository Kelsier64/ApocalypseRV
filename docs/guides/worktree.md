# Worktrees and pull requests

Steps for a session that works in its own worktree. [CLAUDE.md](../../CLAUDE.md#git) says when to use one and which changes may go through a PR.

## Start

1. In the main folder, run `git fetch`, then `git worktree add .claude/worktrees/<topic> -b claude/<topic> origin/main`.
2. Move the session there with `EnterWorktree` and its `path` parameter.
3. Edit, test and run Godot from that checkout. The first Godot run imports from scratch, which takes about a minute. When the user has to play unlanded work, give a launch command that starts from the worktree.

Uncommitted work in the main folder does not come along. If the task depends on it, wait until its session has landed it.

## Land on main

1. Commit in small steps and rebase onto a fresh `origin/main` often. `GDD.md` and `docs/plans/README.md` change many times a day, so keep edits there short.
2. Run `git fetch` and `git rebase origin/main`, run the relevant tests, then `git push origin HEAD:main`. If the push is rejected because `main` moved, repeat.
3. Update the main folder. A session inside a worktree is refused Git commands on other folders, so first leave with `ExitWorktree` and `action: "keep"`, then run `git merge --ff-only origin/main` in the main folder. If uncommitted or unpushed work there blocks it, leave that work alone and tell the user the main folder is behind.

## Land through a PR

- Rebase onto a fresh `origin/main` before the first push, then `git push -u origin HEAD` and `gh pr create`. The body says what changed, the test results, and what was not verified. Give the user the link and stop.
- Follow-ups go to the same branch as new commits. After the first push, merge `origin/main` in instead of rebasing.
- Merge only when the user says so: `gh pr merge <n> --squash --delete-branch`. Then fetch and update the main folder as above.

## Clean up

Remove only a worktree you created, once its work is on `origin/main` and the user needs no more changes or play from it.

1. Leave it with `ExitWorktree` and `action: "keep"`.
2. From the main folder, run `git worktree remove .claude/worktrees/<topic>`. If it refuses because of uncommitted files, look at them before doing anything else.
3. Run `git branch -d claude/<topic>`. After a squash merge, `-d` refuses; check that the PR is merged and use `-D`.
