---
name: pr-branch-sync
description: Sync a local PR branch with its force-pushed upstream. Use when checking out, reviewing, re-reviewing, continuing, or updating a PR branch, or when git reports the branch and its upstream have diverged.
tools: bash
---

# PR Branch Sync (IRIDA Next)

Open PRs are rebased onto `main` and force-pushed, so a local PR branch must match upstream exactly. Never merge into it.

1. **Fetch and detect:** `git fetch origin`. The upstream was rewritten if `git merge-base --is-ancestor HEAD origin/<branch>` fails and `git status -sb` shows both `ahead` and `behind` (long `git status` says "have diverged"). `ahead` alone just means unpushed local commits.
2. **Check for local work** before any reset:
   - uncommitted changes: `git status --porcelain` → stash or commit them first; never discard them silently (ask if unsure).
   - local-only commits: `git cherry origin/<branch> HEAD` → each `+` line is a commit not upstream by patch-id.
3. **Update:**
   - No local work: `git reset --hard origin/<branch>` (or `gh pr checkout <n> --force`).
   - Local commits: `git rebase --onto origin/<branch> <old-upstream>`, where `<old-upstream>` is `git rev-parse origin/<branch>@{1}` (or from `git reflog origin/<branch>`). Resolve conflicts in favour of upstream, adapting your work.
   - Your own PR onto newer `main`, only if you alone work on the branch or its authors agreed to a rewrite (see the [contributor guide](../../../docs-site/docs/development/development_processes/pull_request_workflow.md)):
     1. `git fetch origin`, then `git rev-list HEAD..origin/<branch>` must print nothing. Any output is a remote-only commit someone else pushed: reconcile it first (bullets above).
     2. Record the head you checked: `<sha>` = `git rev-parse origin/<branch>`.
     3. `git rebase origin/main`, then `git push --force-with-lease=<branch>:<sha> origin <branch>`. A bare `--force-with-lease` would accept anything the fetch just pulled in. Never use `--force`.
4. **Never** create merge commits on PR branches, and never force-push someone else's PR branch unless explicitly asked.
5. **Reviewing:** fork PRs may have no `origin/<branch>`, or an unrelated branch with the same name, so use the PR's own refs from GitHub. Get the base branch and head SHA (`pull_request_read` or `gh pr view <n> --json baseRefName,headRefOid`). Then, before every review or re-review, run `git fetch --no-tags origin <base>` and `git fetch --no-tags origin pull/<n>/head`, and confirm `git rev-parse FETCH_HEAD` equals the head SHA. Review `git diff origin/<base>...FETCH_HEAD`. On re-reviews, `git range-diff origin/<base> <old-head> FETCH_HEAD` separates real changes from rebase churn; re-check earlier comments, since SHAs and line numbers move.
6. **Worktrees** (the usual case): run the fetch, checks and reset **inside the worktree that has the branch checked out** (find it with `git worktree list`). `git branch -f` fails for a branch checked out in another worktree ("cannot force update the branch … used by worktree").
