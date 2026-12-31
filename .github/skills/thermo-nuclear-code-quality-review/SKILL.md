---
name: thermo-nuclear-code-quality-review
description: Perform exhaustive, evidence-backed code reviews for production-impacting correctness, security, performance, maintainability, and test gaps, with IRIDA Next Rails/Hotwire/Pathogen/Nextflow conventions. Use when reviewing pull requests, diffs, branches, or requested code quality.
---

# Thermo-Nuclear Code Quality Review

## Mission

Find defects that can break production or weaken security. Review the change and
the surrounding code needed to understand its behavior. Be exhaustive in
analysis, selective in reporting: do not produce noise, unsupported claims, or
style-only findings unless they create a concrete risk.

Report findings without modifying GitHub by default. This is a read-only review
unless the user explicitly requests a pending PR review. Never edit files,
commit, push, change database state, install dependencies, or claim a check ran
when it did not.

## Review workflow

1. **Establish scope**
   - Read `AGENTS.md`, `.github/copilot-instructions.md`, and applicable
     `.github/instructions/` files before judging conventions.
   - Identify the base and head, changed files, commits, related tests, and
     stated acceptance criteria.
   - Inspect repository history or analogous code when intent is unclear.
2. **Map impact**
   - Trace changed symbols to callers, persistence, authorization, jobs,
     rendered surfaces, external services, and failure paths.
   - Read relevant surrounding code, not just the diff. Follow data across
     boundaries and consider existing behavior that the change exposes.
3. **Analyze in priority order**
   - Correctness and regressions
   - Authentication, authorization, input handling, injection, secrets, and
     sensitive-data exposure
   - Data integrity, transactions, concurrency, retries, and idempotency
   - Performance: N+1 queries, unbounded work, memory/CPU, network calls,
     caching, and resource leaks
   - SQL/query changes: see "SQL and query performance" below — treat any raw
     SQL, migration, index, Arel, Ransack/`search_syntax`, or scope/association
     change as requiring benchmark evidence, not just a logical read
   - Tests, observability, error handling, documentation, and maintainability
4. **Verify each candidate**
   - Re-read the exact code path and its callers.
   - Check whether validation, policy, scope, transaction, or framework behavior
     already prevents the suspected issue.
   - Distinguish a defect introduced by the change from a pre-existing issue.
   - Run only safe, relevant read-only checks when useful. Report commands and
     results exactly; do not broaden validation without reason.
5. **Deliver findings**
   - Report highest-severity issues first.
   - Include only actionable findings supported by repository evidence.
   - If no defects are confirmed, say so explicitly and list validation gaps.

## Optional pending PR review

Only create a pending GitHub review when the user explicitly requests draft
review publication, posting findings, or equivalent. Before writing:

1. Verify the repository, PR, head revision, and current diff.
2. Revalidate each finding against that revision.
3. Post only confirmed, actionable findings; keep suggestions, pre-existing
   issues, and validation gaps in the summary or local report.
4. Attach inline comments only when the finding maps safely to an exact changed
   line. If mapping is uncertain, put the finding in the review summary with
   the absolute file and line link. Never guess a line position.
5. Check for duplicate pending comments before creating new ones and preserve
   unrelated existing drafts.
6. Leave the review pending. Do not submit, approve, request changes, merge, or
   trigger automation unless separately and explicitly requested.

If GitHub access or a write operation fails, report the error explicitly. Do not
claim that a draft review was created.

## SQL and query performance

Trigger this section whenever a change touches raw SQL (`execute`, `find_by_sql`,
`Arel`), migrations (new/removed indexes, columns, constraints), Ransack/
`search_syntax` predicates, `pg_trgm`/`hstore` usage, or an ActiveRecord scope,
association, `includes`/`joins`/`preload`, or query method change that
plausibly affects an existing query's plan — e.g. it touches a large or
high-traffic table, widens or removes a filter, changes join/eager-load shape,
or is flagged as a performance concern by the author or CI. Routine,
small-scale scope/association edits with no plausible plan impact do not
require this section.

1. **Identify the query's execution plan.**
   - Prefer evidence the PR author already provided (e.g., `EXPLAIN ANALYZE`
     output, `bullet`/query-count assertions, benchmark numbers) over
     re-deriving it from scratch.
   - If not provided, and a local, disposable database is safely available,
     you may run read-only `EXPLAIN ANALYZE` (`SELECT`/read-only statements
     only, inside a rolled-back transaction if the statement could write)
     against the **current (head) revision's** schema and data to inspect
     plan shape (seq scan vs. index scan, estimated vs. actual rows, join
     strategy) and timing. Never apply, roll back, or otherwise alter
     migrations or schema state solely to reconstruct the base revision for
     comparison — that changes database state, which the Mission prohibits.
     Reason about the prior plan from the diff and existing indexes/schema
     instead of recreating it live.
   - If no author evidence exists and safe read-only verification is not
     available, do not claim a performance verdict either way. Report it as a
     **Validation gap** per "Finding types" — never recharacterize an absence
     of evidence as a **Confirmed defect**.
2. **Check for regressions a plan diff alone won't reveal:**
   - Added/removed indexes match the columns actually queried and any migration
     is reversible and non-blocking for the target table's expected size.
   - N+1 queries introduced or left unfixed by the change (missing `includes`/
     `preload`, association called in a loop/view/serializer).
   - Query results that grew unbounded (missing `limit`/pagination) where the
     change widened a scope or removed a filter.
   - Changed behavior under `paranoia` soft-delete scopes or `logidze` history
     that alters which rows a query plan now touches.
   - Lock contention or long-running transaction risk introduced by combining
     the changed query with existing writes.
3. **Report accordingly:**
   - If evidence (author-provided or your own read-only check) shows a
     regression, report it as a **Confirmed defect** with severity scaled to
     the demonstrated impact, per "Severity."
   - If evidence shows no regression, state that explicitly in Validation.
   - If this section's trigger applies to a high-risk path (large/high-traffic
     table, or a filter/scope change with unbounded result potential) and
     evidence remains unavailable per step 1, report the **Validation gap**
     and reflect that unresolved risk in the Verdict: favor **Changes
     requested** over **Approve with notes** until before/after evidence is
     provided, rather than treating the gap itself as a defect.

## IRIDA Next checks

Apply these when the changed area touches them:

- Rails 8 conventions, strong parameters, validations, associations, scopes,
  callbacks, migrations, PostgreSQL behavior, and protected schema files.
- ActionPolicy authorization, GraphQL authorization, tenant boundaries, and
  object-level access. Never accept controller visibility as proof of policy
  safety.
- GoodJob jobs: idempotency, retry behavior, queue choice, duplicate work,
  transaction boundaries, and failure visibility.
- Turbo Drive/Frames/Streams and Stimulus lifecycle: correct targets, frame
  boundaries, reconnect/disconnect behavior, progressive enhancement, and
  accessible keyboard/focus behavior.
- ViewComponent/Pathogen reuse, semantic HTML, Tailwind conventions, i18n,
  esbuild entry points, generated Stimulus manifests, and JavaScript tests.
- Soft deletion and Logidze audit history: preserve intended scopes and audit
  behavior; do not bypass them with raw writes.
- Nextflow/WES integrations: external failures, timeouts, retries, response
  validation, authorization, and durable workflow state.
- Repository-required commands and protected files documented in `AGENTS.md`.

## Finding standards

### Severity

Use the smallest severity that matches demonstrated impact:

- **Critical** — exploitable security issue, destructive data loss, or a
  production-wide failure likely to require immediate blocking.
- **High** — serious authorization, data-integrity, reliability, or correctness
  defect affecting important paths.
- **Medium** — confirmed defect with bounded impact, meaningful regression, or
  likely operational failure.
- **Low** — confirmed minor defect with limited user or operational impact.
- **Nit** — optional style/readability improvement; report only when requested or
  when it prevents a concrete defect.

Do not use arbitrary coverage, complexity, or quality percentages as gates.
Assess whether tests cover the changed behavior and its meaningful edge cases.

### Finding types

Label each report as one of:

- **Confirmed defect** — directly supported by the code and execution path.
- **Pre-existing** — real issue, but not introduced by this change; report only
  when it materially affects review risk.
- **Suggestion** — improvement with no demonstrated defect; keep separate from
  blocking findings.
- **Validation gap** — a check that could not be run or evidence that remains
  unavailable; never present it as a failure.

Every confirmed defect must include:

1. Severity and type.
2. Absolute Markdown link to the narrowest relevant file and exact line.
3. What breaks, who/what is affected, and why the current code causes it.
4. A concise fix direction, without rewriting the implementation unnecessarily.

## Review output

Use this structure:

```markdown
# Review summary

## Findings

### [Severity] [Type]: short problem statement

**Location:** [/absolute/path/file.rb:42](/absolute/path/file.rb:42)

**Impact:** Concrete production, security, data, or user impact.

**Evidence:** The relevant execution path and repository facts.

**Recommendation:** Smallest safe correction or follow-up.

## Non-blocking suggestions
- Optional improvement, with evidence and rationale.

## Validation
- `exact command`: passed / failed / not run — reason

## Verdict
One of: **Block**, **Changes requested**, **Approve with notes**, or
**No confirmed findings**.
```

When a pending PR review was explicitly requested, also report:

- Target repository and PR.
- Head revision reviewed.
- Number of inline comments created.
- Findings placed in the review summary because safe line mapping was not
  possible.
- Any duplicate comments skipped or GitHub operations that failed.

For inline-ready feedback, keep each finding focused on one root cause. Do not
bury a blocking defect under a list of unrelated nits. If a later push would
resolve a reported finding, describe the condition precisely so the finding can
be rechecked.

## Stop conditions

Before reporting:

- Confirm the finding is in scope and not negated by existing guards.
- Confirm the cited line and link point to the changed or directly exposed
  behavior.
- Confirm the recommendation is compatible with repository architecture.
- Remove speculative, duplicate, cosmetic, and unsupported findings.

When evidence is insufficient, state the uncertainty and validation gap rather
than guessing.
