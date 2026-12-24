---
name: pr-branch-sync
description: Sync a local PR branch with its force-pushed upstream. Use when checking out, reviewing, re-reviewing, continuing, or updating a PR branch, or when git reports the branch and its upstream have diverged.
tools: bash
---

# PR Branch Sync (IRIDA Next)

PR branches are often rebased onto `main` and force-pushed, so a local PR branch must match upstream exactly. Never merge a rewritten upstream into it (no `git pull`).

1. **Fetch and detect:** `git fetch origin`. The upstream was rewritten if `git merge-base --is-ancestor HEAD origin/<branch>` fails and `git status -sb` shows both `ahead` and `behind` (long `git status` says "have diverged"). `ahead` alone just means unpushed local commits.
2. **Check for local work** before any reset:
   - uncommitted changes: `git status --porcelain` → stash or commit them first; never discard them silently (ask if unsure).
   - local-only commits: `git cherry origin/<branch> HEAD` → each `+` line is a commit not upstream by patch-id.
3. **Update:**
   - No local work: `git reset --hard origin/<branch>` (or `gh pr checkout <n> --force`).
   - Local commits: `git rebase --onto origin/<branch> <old-upstream>`, where `<old-upstream>` is `git rev-parse origin/<branch>@{1}` (or from `git reflog origin/<branch>`). Resolve conflicts in favour of upstream, adapting your work.
   - Bringing in newer `main` (see the [contributor guide](../../../docs-site/docs/development/development_processes/pull_request_workflow.md)): on a shared branch, merge it (`git merge origin/main`, then a normal push) unless its authors agreed to a rewrite. Rebase only if you alone work on the branch or its authors agreed:
     1. `git fetch origin`, then record the upstream head: `<sha>` = `git rev-parse origin/<branch>`.
     2. `git rev-list HEAD..<sha>` must print nothing. Any output is a remote-only commit someone else pushed: reconcile it (bullets above), then start again at step 1.
     3. `git rebase origin/main`, then `git push --force-with-lease=<branch>:<sha> origin <branch>`. Pinning the recorded SHA means a later (even background) fetch can't widen the lease; a bare `--force-with-lease` would accept anything a fetch pulled in. Never use `--force`.
4. **Never** create merge commits to reconcile with a rewritten upstream (merging `main` into a shared branch is fine), and never force-push someone else's PR branch unless explicitly asked.
5. **Reviewing:** fork PRs may have no `origin/<branch>`, or an unrelated branch with the same name, so use the PR's own refs from GitHub. Get the base branch and head SHA (`pull_request_read` or `gh pr view <n> --json baseRefName,headRefOid`). Then, before every review or re-review, run `git fetch --no-tags origin <base>` and `git fetch --no-tags origin pull/<n>/head`, and confirm `git rev-parse FETCH_HEAD` equals the head SHA. Review `git diff origin/<base>...FETCH_HEAD`. On re-reviews, `git range-diff origin/<base> <old-head> FETCH_HEAD` separates real changes from rebase churn; re-check earlier comments, since SHAs and line numbers move.
6. **Worktrees** (the usual case): run the fetch, checks and reset **inside the worktree that has the branch checked out** (find it with `git worktree list`). `git branch -f` fails for a branch checked out in another worktree ("cannot force update the branch … used by worktree").
