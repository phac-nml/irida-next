---
name: rebase-origin-main
description: Rebase a branch onto origin/main with conflict resolution, lint and test validation, and force-with-lease push. Use when asked to rebase the current branch or a PR branch by number.
tools: bash, rg, view, apply_patch
model: sonnet
---

# Rebase Origin Main

Use this workflow for IRIDA Next when rebasing either:
- current branch (no PR number), or
- a PR branch in an isolated worktree (PR number provided).

## Required inputs

- Optional PR number.

## Hard rules

1. Keep operations non-interactive.
2. Always use `git --no-pager` for inspect/read commands.
3. Stop if the working tree is dirty before starting.
4. Rebase target is always `origin/main`.
5. Before any push, run all required checks:
   - `AI_AGENT=1 devenv shell -- devenv tasks run repo:lint`
   - `AI_AGENT=1 devenv shell -- bin/rails test`
   - `AI_AGENT=1 devenv shell -- pnpm test:js`
   - `AI_AGENT=1 devenv shell -- bin/rails test:system`
6. Push rewritten history only with `git push --force-with-lease`.
7. If PR mode is used, remove temporary worktree after a successful push.

## Preflight

1. Ensure current checkout is clean:

   ```bash
   git --no-pager status --porcelain
   ```

   - If output is not empty: stop and ask user to commit/stash first.

2. Refresh base branch:

   ```bash
   git fetch --prune origin main
   ```

## Mode A: no PR number (current branch)

1. Capture current branch:

   ```bash
   BRANCH="$(git rev-parse --abbrev-ref HEAD)"
   ```

2. Refuse default branches:
   - If `BRANCH` is `main` or `master`, stop and ask for an explicit feature branch.

3. Rebase:

   ```bash
   git rebase origin/main
   ```

4. If conflicts happen, run the conflict loop in [Conflict loop](#conflict-loop).

5. Run required checks from repo root.

6. Push:

   ```bash
   git push --force-with-lease origin "$BRANCH"
   ```

## Mode B: PR number provided (worktree)

1. Resolve PR metadata:

   ```bash
   PR_NUMBER="<number>"
   HEAD_REF="$(gh pr view "$PR_NUMBER" --json headRefName --jq '.headRefName')"
   HEAD_OWNER="$(gh pr view "$PR_NUMBER" --json headRepositoryOwner --jq '.headRepositoryOwner.login')"
   HEAD_REPO="$(gh pr view "$PR_NUMBER" --json headRepository --jq '.headRepository.name')"
   BASE_OWNER="$(gh repo view --json owner --jq '.owner.login')"
   ```

2. Prepare local branch and push target:
   - Set `LOCAL_PR_BRANCH="pr-${PR_NUMBER}-${HEAD_REF//\//-}"`.
   - If `HEAD_OWNER == BASE_OWNER`:
     - `git fetch origin "${HEAD_REF}:${LOCAL_PR_BRANCH}"`
     - push target is `origin HEAD:${HEAD_REF}`.
   - Else:
     - Create or update temporary remote:

       ```bash
       FORK_REMOTE="pr-${PR_NUMBER}-fork"
       git remote add "$FORK_REMOTE" "https://github.com/${HEAD_OWNER}/${HEAD_REPO}.git" 2>/dev/null || git remote set-url "$FORK_REMOTE" "https://github.com/${HEAD_OWNER}/${HEAD_REPO}.git"
       git fetch "$FORK_REMOTE" "${HEAD_REF}:${LOCAL_PR_BRANCH}"
       ```

     - push target is `$FORK_REMOTE HEAD:${HEAD_REF}`.

3. Create isolated worktree with project helper:

   ```bash
   REPO_ROOT="$(git rev-parse --show-toplevel)"
   WORKTREE_PATH="../irida-next-pr-${PR_NUMBER}-rebase"
   if [ -d "$WORKTREE_PATH" ]; then
     git worktree remove --force "$WORKTREE_PATH"
   fi
   bin/worktree "$WORKTREE_PATH" "$LOCAL_PR_BRANCH"
   ```

4. Rebase inside worktree:

   ```bash
   cd "$WORKTREE_PATH"
   git fetch --prune origin main
   git rebase origin/main
   ```

5. If conflicts happen, run the conflict loop in [Conflict loop](#conflict-loop).

6. Run required checks inside worktree.

7. Push rebased PR branch:
   - Same-repo PR:

     ```bash
     git push --force-with-lease origin "HEAD:${HEAD_REF}"
     ```

   - Fork PR:

     ```bash
     git push --force-with-lease "$FORK_REMOTE" "HEAD:${HEAD_REF}"
     ```

8. Cleanup after successful push:

   ```bash
   cd "$REPO_ROOT"
   git worktree remove --force "$WORKTREE_PATH"
   git branch -D "$LOCAL_PR_BRANCH"
   ```

   - If a temporary fork remote was created, remove it:

     ```bash
     git remote remove "$FORK_REMOTE"
     ```

## Conflict loop

When `git rebase ...` stops with conflicts:

1. List conflicted files:

   ```bash
   git --no-pager diff --name-only --diff-filter=U
   ```

2. For each file:
   - Inspect conflict markers.
   - Resolve markers (`<<<<<<<`, `=======`, `>>>>>>>`) preserving intended behavior.
   - Keep repository conventions and i18n/security rules intact.

3. Stage resolved files:

   ```bash
   git add <resolved-files>
   ```

4. Continue rebase:

   ```bash
   git rebase --continue
   ```

5. Repeat until rebase completes.
6. If resolution becomes uncertain or inconsistent, stop and run:

   ```bash
   git rebase --abort
   ```

   Then report why it was aborted.

## Validation gate

Run all commands below. If any command fails, do not push.

```bash
AI_AGENT=1 devenv shell -- devenv tasks run repo:lint
AI_AGENT=1 devenv shell -- bin/rails test
AI_AGENT=1 devenv shell -- pnpm test:js
AI_AGENT=1 devenv shell -- bin/rails test:system
```

## Required output

Report:
- mode used (`current-branch` or `pr-worktree`),
- branch rebased and target (`origin/main`),
- whether conflicts occurred and which files were resolved,
- each validation command with pass/fail,
- push destination,
- PR mode cleanup result.
