---
name: rebase-origin-main
description: GitHub Copilot workflow for rebasing an IRIDA Next branch or pull request onto origin/main, resolving conflicts, validating changed files and tests, and force-pushing safely. Use when asked to rebase the current branch or a PR branch by number.
---

# Rebase Origin Main

Use this workflow for IRIDA Next when rebasing either:
- current branch (no PR number), or
- a PR branch in an isolated worktree (PR number provided).

## Required inputs

- Optional PR number.

## Hard rules

1. Keep operations non-interactive.
2. Run every terminal command through `AI_AGENT=1 devenv shell --`; command blocks below show command bodies and must be wrapped while preserving one shell session for multi-command blocks.
3. Always use `git --no-pager` for inspect/read commands.
4. Stop if the working tree is dirty before starting.
5. Rebase target is always `origin/main`.
6. Before any push, run the validation gate in the bounded, serial workflow
   below. Never run more than four commands concurrently; default to one
   validation command at a time and never run Rails unit and system tests
   together. Lint only files changed by the branch; do not run the
   repository-wide lint task because unrelated baseline offenses may exist.
7. Push rewritten history only with `git push --force-with-lease`.
8. If PR mode is used, remove temporary worktree after a successful push.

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
   - If `BRANCH` is `HEAD`, `main`, or `master`, stop and ask for an explicit feature branch.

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
   BASE_REPO="$(gh repo view --json name --jq '.name')"
   ```

2. Prepare local branch and push target:
   - Set `LOCAL_PR_BRANCH="pr-${PR_NUMBER}-${HEAD_REF//\//-}"`.
   - Refuse to overwrite an existing local temporary branch:

     ```bash
     if git show-ref --verify --quiet "refs/heads/${LOCAL_PR_BRANCH}"; then
       echo "Refusing to overwrite existing branch: $LOCAL_PR_BRANCH" >&2
       exit 1
     fi
     ```

   - If `HEAD_OWNER == BASE_OWNER` and `HEAD_REPO == BASE_REPO`:
     - `git fetch origin "${HEAD_REF}:${LOCAL_PR_BRANCH}"`
     - set `PUSH_REMOTE="origin"`.
   - Else:
     - Create or update temporary remote:

       ```bash
       FORK_REMOTE="pr-${PR_NUMBER}-fork"
       git remote add "$FORK_REMOTE" "https://github.com/${HEAD_OWNER}/${HEAD_REPO}.git" 2>/dev/null || git remote set-url "$FORK_REMOTE" "https://github.com/${HEAD_OWNER}/${HEAD_REPO}.git"
       git fetch "$FORK_REMOTE" "${HEAD_REF}:${LOCAL_PR_BRANCH}"
       ```

     - set `PUSH_REMOTE="$FORK_REMOTE"`.
   - Capture the remote head before rebasing:

     ```bash
     EXPECTED_HEAD_OID="$(git rev-parse "$LOCAL_PR_BRANCH")"
     ```

   - The explicit lease for the later push is `--force-with-lease="refs/heads/${HEAD_REF}:${EXPECTED_HEAD_OID}"`.

3. Create isolated worktree with project helper:

   ```bash
   REPO_ROOT="$(git rev-parse --show-toplevel)"
   WORKTREE_PATH="../irida-next-pr-${PR_NUMBER}-rebase"
   if [ -e "$WORKTREE_PATH" ] || [ -L "$WORKTREE_PATH" ]; then
     echo "Refusing to overwrite existing path: $WORKTREE_PATH" >&2
     exit 1
   fi
   bin/worktree "$WORKTREE_PATH" "$LOCAL_PR_BRANCH"
   ```

4. Bootstrap the new worktree before anything else runs in it. A fresh
   worktree has no installed gems/JS deps and inherits environment variables
   (e.g. `BUNDLE_PATH`) from the parent shell, which can point bundler at the
   wrong location; unset any inherited `BUNDLE_PATH`/`BUNDLE_GEMFILE` first:

   ```bash
   cd "$WORKTREE_PATH"
   unset BUNDLE_PATH BUNDLE_GEMFILE
   AI_AGENT=1 devenv shell -- bin/setup --skip-server
   ```

5. Start dependent background services (Postgres, Sapporo/WES) for this
   worktree; `db:test:prepare` and the test suite will fail with a connection
   error otherwise:

   ```bash
   AI_AGENT=1 devenv up -d
   AI_AGENT=1 devenv shell -- devenv tasks run repo:preflight
   ```

6. Rebase inside worktree:

   ```bash
   git fetch --prune origin main
   git rebase origin/main
   ```

7. If conflicts happen, run the conflict loop in [Conflict loop](#conflict-loop).

8. Run required checks inside worktree.

9. Push rebased PR branch:
     ```bash
     git push --force-with-lease="refs/heads/${HEAD_REF}:${EXPECTED_HEAD_OID}" "$PUSH_REMOTE" "HEAD:${HEAD_REF}"
     ```

10. Cleanup after successful push:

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
   GIT_EDITOR=true git rebase --continue
   ```

5. Repeat until rebase completes.
6. If resolution becomes uncertain or inconsistent, stop and run:

   ```bash
   git rebase --abort
   ```

   Then report why it was aborted.

## Validation gate

Run checks serially. Long Rails commands can generate substantial output and
consume significant resources; do not launch them in parallel. Capture each
command's output to a temporary log and print only a bounded tail so the agent
session remains responsive. Preserve logs long enough to report failures.

Run this from the repository root or the rebased PR worktree:

```bash
set -u -o pipefail
LOG_DIR="$(mktemp -d)"
trap 'rm -rf "$LOG_DIR"' EXIT

run_check() {
  name="$1"
  shift
  log="$LOG_DIR/$name.log"
  echo "== $name =="
  AI_AGENT=1 devenv shell -- "$@" >"$log" 2>&1
  status=$?
  tail -n 80 "$log"
  if [ "$status" -ne 0 ]; then
    echo "$name failed; full log: $log" >&2
    return "$status"
  fi
}

changed_files() {
  git diff --name-only --diff-filter=ACMR origin/main...HEAD -- "$@"
}

run_changed_lint() {
  name="$1"
  pattern="$2"
  shift 2
  log="$LOG_DIR/$name.log"
  files="$(changed_files "$pattern")"
  if [ -z "$files" ]; then
    echo "== $name: no changed files =="
    return 0
  fi
  echo "== $name =="
  printf '%s\n' "$files" |
    xargs -r -d '\n' env AI_AGENT=1 devenv shell -- "$@" >"$log" 2>&1
  status=$?
  tail -n 80 "$log"
  if [ "$status" -ne 0 ]; then
    echo "$name failed; full log: $log" >&2
    return "$status"
  fi
}

# Prerequisites. Stop before tests if either cannot complete.
run_check database-prepare bin/rails db:test:prepare || exit $?
run_check asset-build pnpm build || exit $?

# Lint only changed files. Keep this order; do not run concurrently.
run_changed_lint ruby-lint '*.rb' bundle exec rubocop --force-exclusion || exit $?
run_changed_lint erb-lint '*.erb' bundle exec herb lint || exit $?
run_changed_lint javascript-lint '*.js' pnpm exec eslint || exit $?
run_changed_lint javascript-format '*.js' pnpm exec prettier --check || exit $?
run_changed_lint stylesheet-format '*.css' pnpm exec prettier --check || exit $?

# Validation commands must not modify the worktree.
if [ -n "$(git status --porcelain)" ]; then
  echo "Validation changed files; inspect and stop before pushing." >&2
  git status --short
  exit 1
fi

run_check rails-test bin/rails test
run_check javascript-test pnpm test:js
run_check system-test bin/rails test:system
```

If a prerequisite fails, fix the environment or report the blocker; do not
continue with dependent tests. If a check fails, do not push. If a formatter
changes files, do not auto-revert them: inspect and ask whether they are
intentional before proceeding.

A `run_changed_lint` step reporting "no changed files" is a pass, not a
skip requiring follow-up (e.g. a docs-only PR with no `.rb`/`.erb`/`.js`/`.css`
changes legitimately no-ops every lint category); report it as such and move
on.

A failing `rails-test`, `javascript-test`, or `system-test` run is not
automatically a regression. Re-run only the specific failing test(s) once
(not the full suite) to check for flakiness before deciding:
- If the retry passes and the failure looks environment-related (timing,
  network, shared external state), treat it as flaky, note it in the report,
  and proceed.
- If it fails again or the failure is clearly tied to the rebase/changes,
  treat it as a real regression: do not push, and report the failure.
Do not retry more than once per failing test; a second failure is a stop.

## Required output

Report:
- mode used (`current-branch` or `pr-worktree`),
- branch rebased and target (`origin/main`),
- whether conflicts occurred and which files were resolved,
- each validation command with pass/fail (note any flaky-test retry and why),
- push destination,
- PR mode cleanup result.
