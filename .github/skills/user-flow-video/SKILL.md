---
name: user-flow-video
description: Plan, verify, and record a deterministic IRIDA Next user-flow walkthrough from a brief request using seeded development data and Playwright.
tools: bash, rg, glob, view, openBrowserPage, readPage, clickElement, typeInPage, runPlaywrightCode, screenshotPage, ask_user
---

# IRIDA Next user-flow video

Create a short `.webm` walkthrough of a real IRIDA Next user flow from a brief
natural-language request. The walkthrough must be reproducible, grounded in the
repository's current UI, and safe to run against a local development
environment.

## Non-negotiable rules

- Use development seed data from `db/seeds.rb`, never Rails fixtures or invented
  records.
- Do not record secrets, private data, production data, or a real external
  service.
- Do not bypass authentication, CAPTCHA, authorization, or confirmation steps.
- Treat workflow submission, deletion, cancellation, uploads, and other
  mutations as side effects. Ask for explicit approval when the request does
  not clearly authorize them.
- Use accessible, stable locators (`getByRole`, `getByLabel`, and exact visible
  names) instead of brittle CSS or generated IDs whenever possible.
- Keep the recording under one minute and organize it into a few clear
  chapters.
- Never hide a failed assertion. Preserve a partial video and report the failure.
- Save the video and generated Playwright script in the current session's
  storage directory, not in the repository.
- Work on macOS and Linux. Use repository-provided `devenv` commands and
  Playwright APIs; do not assume Homebrew, GNU-only flags, Windows paths, or
  platform-specific shell behavior.

## Input contract

The user provides a brief description, for example:

> Show the user flow from login through launching a new workflow using samples
> in any project. It should end on the workflow executions page.

Translate the description into an explicit walkthrough contract:

1. Start state and entry URL.
2. Authenticated user and authorization context.
3. Exact records to use: namespace/group, project, sample count, pipeline, and
   any required attachments or metadata.
4. Ordered user actions.
5. Assertions after each meaningful action.
6. Side effects and whether they are approved.
7. Final URL and visible end-state assertion.
8. Appropriate chapter titles and an estimated duration.

Do not record until this contract is unambiguous.

## Phase 1: clarify the request

First identify ambiguity that could change the path or result. Ask focused
questions with `ask_user` before doing more than read-only exploration when any
of these are unclear:

- Which local environment and base URL should be used?
- Which seeded user should be used, and is its password safe to type into the
  local browser?
- Which project and samples should be selected when the request says “any”?
- Which workflow/pipeline should be launched?
- Does “launch” mean open the submission form, submit the workflow, or submit
  and wait for a status change?
- Is the final page the listing, the newly-created execution, or another
  workflow-executions view?
- Are submission, cancellation, deletion, or other mutations approved?
- Should the video show localized UI, or is the default locale acceptable?

If the user cannot answer a choice that is not material to the outcome, choose
the smallest deterministic seeded path and state the choice before continuing.

## Phase 2: inspect the repository and seed data

Read enough current source to map the requested flow. At minimum inspect:

- `AGENTS.md` and relevant `.github/instructions/*` files.
- `config/routes.rb` and route files related to the requested feature.
- Controllers, views/components, and Stimulus controllers for each step.
- Existing system tests for the nearest complete flow.
- `db/seeds.rb` and any seed data files referenced by it.
- `config/authentication/auth_config.yml` and the actual local login route.

Prefer existing system tests as behavioral evidence, but do not use their
fixtures as video data. Seed data must be selected from what `db/seeds.rb`
actually creates. For this repository, verify the current seed implementation
before relying on examples such as:

- Development users `user0@email.com` through `user9@email.com`.
- The development password configured in `db/seeds.rb`.
- Groups and projects generated from the current year.
- Seeded sample counts, attachments, and pipeline identifiers.

When a seed value depends on the current year or an environment variable,
derive it at runtime instead of hardcoding a stale value.

Use repository commands only, with the required cross-platform form:

```sh
AI_AGENT=1 devenv shell -- bin/rails db:prepare
AI_AGENT=1 devenv shell -- bin/rails db:seed
```

Do not reset, mutate, or reseed a shared database without telling the user.
If the database is not a local development database, stop and ask for a safe
target.

## Phase 3: prepare and dry-run

1. Open a fresh visible browser page with `openBrowserPage` when no reusable
   page is available.
2. Confirm the page is visible and the base URL is local or explicitly
   approved.
3. Sign in through the real UI using the approved seeded account.
4. Explore the requested path without recording.
5. Confirm every locator, Turbo/navigation transition, dialog, form validation,
   authorization boundary, and final assertion.
6. Reset to a known seed-backed start state before recording. Do not use
   fixtures or direct database shortcuts to fake UI state.

If the app, browser, seed data, or authentication is unavailable, report the
blocking condition and stop rather than producing a misleading video.

### Known environment pitfalls

- **Viewport collapses the sidebar.** The default browser viewport (e.g.
  580x635) renders the main sidebar in an icon-only/collapsed state with no
  accessible nav text in the snapshot. Explicitly set
  `await page.setViewportSize({ width: 1152, height: 648 })` (matching the
  Phase 4 recording size) before relying on sidebar link text or recording —
  this shows the full nav (Members, Samples, Files, Settings submenu, etc.)
  with no cramped/collapsed elements, and means the viewport does not need to
  be resized again before recording.
- **The screencast capture surface has a real maximum size well below what
  `page.setViewportSize`/`innerWidth`/`page.viewportSize()` report.** Setting
  the viewport to e.g. 1920x1080 makes every Playwright/JS-level API honestly
  report 1920x1080, but the actual recorded frame still only renders real
  content in the top-left ~1135x622 region and silently pads the rest of the
  canvas with flat gray (not scaled/stretched content, not cropped — just
  padding). This was confirmed by direct probing: a `page.screencast.start()`
  with no `size` option defaults to 800x600 and only fills content up to
  about 800x450 (padding the bottom ~150px); requesting 1280x720 still pads
  the right/bottom edges; requesting exactly **1152x648** fills the entire
  canvas edge-to-edge with no padding at all. **1152x648 is the verified
  real maximum** — do not request a larger screencast `size` than this,
  regardless of what the page's viewport is set to. `ffmpeg -vf cropdetect`
  is *not* reliable for detecting this padding when the page background is
  dark (e.g. this app's navy theme): cropdetect only recognizes near-black
  borders, and a mid-gray pad against a dark navy background can register as
  "no crop needed". Verify framing by extracting an actual frame
  (`ffmpeg -vf "select=eq(n\,N)" -vframes 1 -update 1 out.png`) and viewing
  it, not by trusting cropdetect or JS-reported viewport dimensions.
- **Devise sign-out is DELETE-only.** `GET /users/sign_out` 404s. Signing out
  must go through the real "Sign out" link/button in the account-menu
  dropdown (a `data-turbo-method="delete"` link), not a direct URL navigation.
  After clicking it, re-verify the session actually ended (e.g. navigate to
  the login route and confirm the empty sign-in form appears, not a "You are
  already signed in" flash) before trusting the page is logged out — a single
  click can appear to navigate without actually ending the session. The
  account-menu trigger is `page.getByRole("button", { name: "Account menu" })`
  (the sidebar must be expanded for it to be reachable, see below).
- **Sidebar collapse state is a persisted per-user preference, not a
  viewport-size effect.** Even at a roomy viewport, the project/main sidebar
  can render collapsed to icon-only (hiding link text like "Settings",
  "Members", and the "Account menu" button) if a previous session in the same
  browser/profile left it collapsed — clicking "Toggle sidebar menu" persists
  across page loads and signs-in. Defensively check for a link/button that
  only exists in the expanded state (e.g. `getByRole("button", { name:
  "Settings" })`) after navigating, and click "Toggle sidebar menu" to expand
  it if not visible, rather than assuming a fixed viewport guarantees an
  expanded sidebar.
- **An already-running `devenv up` can block the task runner.** If Postgres/
  Sapporo are already running under a different `devenv up` invocation (check
  `devenv processes status`), `devenv tasks run rails:up` /
  `repo:preflight` can fail with a dependency-readiness error even though the
  processes themselves are healthy, because readiness tracking is scoped to
  the invoking process tree. Work around this by starting the app directly
  with `AI_AGENT=1 devenv shell -- bin/dev` (background, not detached — it
  only needs to live for the current session) instead of going through
  `devenv tasks run`.
- **Stable selectors for this app's common flows:** prefer
  `page.getByRole(...)` locators, but note generated-ID form fields (e.g.
  `#project_namespace_attributes_name`) are acceptable and more reliable than
  accessibility refs when a page re-renders in place after a turbo-stream
  response, since refs shift but stable DOM ids do not.

## Phase 4: write the complete recording script

Write the whole Playwright script before starting the screencast. The script
must:

- Use the page supplied by the browser integration.
- Set the viewport to `1152x648` before recording (don't record at the small
  default browser viewport, which collapses the sidebar), and record the
  screencast at that same `1152x648` size. This is the verified real maximum
  the screencast capture surface can fill edge-to-edge — see "The screencast
  capture surface has a real maximum size" above. Do not request a larger
  screencast `size` (e.g. 1920x1080 or even 1280x720); both leave the actual
  rendered content confined to the top-left of the canvas with the remainder
  silently padded in flat gray, even though `page.setViewportSize` and
  `innerWidth` will falsely report the larger size as honored.
- Call `page.screencast.showActions()` and
  `page.screencast.showChapter()` for concise visual context.
- Wait for observable UI state, not arbitrary long sleeps, except for a short
  final pause so the end state is readable.
- Assert the expected page, dialog, selected records, and final outcome.
- Wrap recording in `try/finally` so `page.screencast.stop()` always runs.
- Keep the partial `.webm` if an assertion fails.
- Treat the script reporting success as necessary but not sufficient: always
  verify the output file afterward per "`stop()` can report success without
  actually releasing the recorder" below before handing it off.

Use this structure, replacing the scenario-specific steps:

```js
await page.setViewportSize({ width: 1152, height: 648 });

await page.screencast.start({
  path: "<session folder>/<scenario-name>.webm",
  size: { width: 1152, height: 648 },
});

try {
  await page.screencast.showActions();
  await page.screencast.showChapter("Sign in");
  // Real UI actions and assertions.

  await page.screencast.showChapter("Complete the requested flow");
  // Real UI actions and assertions.

  await page.screencast.showChapter("Verify the result");
  // Final URL and visible end-state assertion.
  await page.waitForTimeout(1200);
} finally {
  await page.screencast.stop();
}
```

Run the complete script in one `runPlaywrightCode` call so pauses between
tool calls do not appear in the video. Use a timeout appropriate to the
workflow, while keeping the overall recording concise.

### Screencast mechanics pitfalls

- **Missing ffmpeg binary.** `page.screencast.start()` can fail with
  `Executable doesn't exist at .../ffmpeg-<revision>` if the browser
  automation tool's own Playwright cache (e.g.
  `~/Library/Caches/ms-playwright`) lacks the ffmpeg build it needs. This
  cache is independent of this repository's Nix/devenv-managed Playwright
  install — fixing it is *not* covered by the "don't run
  `pnpm exec playwright install`" rule in `AGENTS.md`, which is about this
  project's own Playwright test dependencies, not the harness's browser tool.
  Find the required revision from the error message, then install exactly
  that revision, e.g.:
  ```sh
  npx -y playwright@1.55.0 install ffmpeg
  ```
  (`playwright-core`'s `browsers.json` pins ffmpeg revisions per release; a
  mismatched `npx playwright install ffmpeg` with the wrong/default npx
  version can download the wrong revision and not fix the error — check
  `https://raw.githubusercontent.com/microsoft/playwright/v<version>/packages/playwright-core/browsers.json`
  for the revision the error names if unsure which Playwright version to pin.)
- **`stop()` can report success without actually releasing the recorder —
  this is the most important pitfall in this section.** A `page.screencast
  .stop()` call inside the script's `finally` block can resolve normally (and
  the script can finish and report success) while the underlying recorder
  keeps running in the background. If that happens, every subsequent
  `runPlaywrightCode` action on that page — unrelated exploration, resetting
  seed data, viewport changes, a later unrelated screencast attempt — gets
  silently appended to the *same* output file, because it was never actually
  closed. The video then looks like: the real flow recorded correctly, played
  correctly in real time, followed by several more minutes of unrelated
  "random" activity, because closing never truly happened until some later
  `stop()` call (often one made for an unrelated reason) finally flushed and
  released it. The symptom that reveals this: a subsequent `screencast
  .start()` on the same page fails with `Screencast is already started` even
  though you already called (and got a success result from) `stop()`.
  **Mitigation — always verify after recording, every time:**
  1. Immediately after the script reports success, check the resulting
     file's duration with
     `ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1 <file>`
     (prefix with `AI_AGENT=1 devenv shell --`) and confirm it is close to
     the script's actual wall-clock run time (a handful of seconds, not
     minutes). A duration far longer than expected means content leaked in
     after the real flow — delete the file and re-record from a clean page.
  2. As a stronger check, immediately attempt a throwaway
     `page.screencast.start()`/`stop()` on a dummy path right after the real
     recording: if `start()` fails with "already started", the real
     recording's `stop()` did not actually release and the file is suspect —
     treat it as contaminated.
  3. If a recording is known to have leaked (or you are not sure), the
     safest fix is to open a **fresh page** (`openBrowserPage`) for the retry
     rather than reusing the same page object, since a fresh page starts with
     no screencast state to race against.
  4. Separately from the leak above, calling `start()` immediately after a
     *genuinely* completed `stop()` can still intermittently fail with
     `Screencast is already started` for a shorter, more ordinary race reason
     (the recorder needs roughly 1-2 seconds to fully release). Add
     `await page.waitForTimeout(1500)` before a retried `start()` to absorb
     this.
- Delete any short test/throwaway `.webm` produced while diagnosing the above
  before running the real recording, so a stale partial file is not mistaken
  for the final video.

## Phase 5: hand off evidence

Return:

1. A link to the `.webm`.
2. A link to the exact Playwright script.
3. The seed user/project/sample/pipeline choices.
4. Expected versus actual outcome.
5. Any side effects created and their status.
6. Any failed assertion, partial recording, or unresolved limitation.

Do not claim success unless the recorded assertions and final page match the
walkthrough contract, **and** the output file's duration has been verified to
match the expected run time (see "`stop()` can report success without
actually releasing the recorder" in Phase 4) — a passing script is not by
itself proof the `.webm` is clean.

## Example decision path

For a request to show login through launching a workflow and ending on the
workflow-executions page:

1. Inspect the login route and local authentication behavior.
2. Choose a seeded development user with access to a seeded project.
3. Choose a project with seeded samples and the pipeline verified by the
   current routes, views, and system tests.
4. Ask whether “launch” authorizes final submission or only opening the
   samplesheet/submission UI.
5. Select samples through the UI, choose the pipeline, complete only the
   required fields, and submit only when approved.
6. Assert the workflow-executions page and the expected newly-created or
   queued execution if submission was approved.

