---
name: user-flow-video
description: Record a short, reproducible 1920x1080 .webm walkthrough of an IRIDA Next user flow in the VS Code integrated browser, using seeded development data and Playwright's page.screencast API. Use when asked for a demo video, screen recording, or walkthrough of a feature or user flow.
argument-hint: "[the user flow to show, e.g. 'login through launching a workflow, ending on workflow executions']"
tools: bash, rg, glob, view, openBrowserPage, navigatePage, readPage, clickElement, hoverElement, typeInPage, handleDialog, runPlaywrightCode, screenshotPage, ask_user
---

# IRIDA Next user-flow video

Create a short `.webm` walkthrough of a real IRIDA Next user flow from a brief
natural-language request. The walkthrough must be reproducible, grounded in the
repository's current UI, recorded at 1920x1080, and safe to run against a local
development environment.

## Non-negotiable rules

- Use development seed data from `db/seeds.rb`, never Rails fixtures or
  invented records.
- Do not record secrets, private data, production data, or a real external
  service.
- Do not bypass authentication, authorization, or confirmation steps.
- Treat workflow submission, deletion, cancellation, uploads, and other
  mutations as side effects. Ask for explicit approval when the request does
  not clearly authorize them.
- Use accessible, stable locators (`getByRole`, `getByLabel`, exact visible
  names) instead of brittle CSS or generated IDs whenever possible.
- Keep the recording under one minute, organized into a few clear chapters.
- Never hide a failed assertion. Keep the partial video and report the failure.
- Save the video and the Playwright script outside the tracked source tree (see
  [Output location](#output-location)).
- Work on macOS and Linux. Use repository-provided `devenv` commands and
  Playwright APIs; do not assume Homebrew, GNU-only flags, Windows paths, or
  platform-specific shell behavior.
- **Never install, download, or upgrade anything.** Every tool this skill needs
  comes from `devenv` (see [Prerequisites](#prerequisites)). If something is
  missing, report it and stop.

## Prerequisites

Everything below is provided by the repository; do not install substitutes.

| Need | Provided by |
| --- | --- |
| Ruby, Node, pnpm, Postgres, Sapporo (WES) | `devenv.nix` (`devenv up` / `devenv shell`) |
| `ffmpeg` and `ffprobe` for verifying the output | `ffmpeg-headless` in `devenv.nix` packages |
| Browser and recorder | VS Code's integrated browser tools (`openBrowserPage`, `runPlaywrightCode`, ...) |

- Run every shell command through devenv, as `AGENTS.md` requires:
  `AI_AGENT=1 devenv shell -- <command>`. This includes `ffprobe` and `ffmpeg`;
  a bare `ffprobe` may resolve to a different system build or not exist.
- Confirm the tools are present before starting, without installing anything:

  ```sh
  AI_AGENT=1 devenv shell -- ffprobe -version
  ```

- If `ffprobe`/`ffmpeg` are missing inside `devenv shell`, the devenv
  environment is stale or broken: tell the user to reload it (for example
  `direnv reload`, or re-enter `devenv shell`) and stop.
- If the browser tools are unavailable, tell the user they must be enabled in
  VS Code (`workbench.browser.enableChatTools`, or **Configure Tools** >
  **Built-in** > **Browser**) and stop.
- If `page.screencast.start()` fails because the recorder cannot find its own
  FFmpeg build, report that the integrated browser's recorder is missing a
  component and stop. Do not run `npx playwright install ffmpeg` or any other
  installer.

## Output location

Use the current chat session's storage directory when the harness provides
one. Otherwise use the git-ignored `tmp/` folder, one folder per run:

```text
tmp/user-flow-videos/<YYYYMMDD-HHMMSS>-<scenario-name>/
  <scenario-name>.webm
  <scenario-name>.js        # the exact script passed to runPlaywrightCode
  last-frame.png            # extracted during verification
```

Use absolute paths in `page.screencast.start({ path })`; the recorder does not
resolve paths relative to the repository.

## Input contract

The user provides a brief description, for example:

> Show the user flow from login through launching a new workflow using samples
> in any project. It should end on the workflow executions page.

Translate it into an explicit walkthrough contract and show it to the user:

1. Start state and entry URL.
2. Signed-in user and their access level in the chosen namespace.
3. Exact records: group, project, samples, pipeline, and any attachments or
   metadata.
4. Ordered user actions.
5. An assertion after each meaningful action.
6. Side effects and whether they are approved.
7. Final URL and visible end-state assertion.
8. Chapter titles and an estimated duration.

Do not record until this contract is unambiguous.

## Phase 1: clarify the request

Identify ambiguity that could change the path or result. Ask focused questions
with `ask_user` before doing more than read-only exploration when any of these
are unclear:

- Which base URL? Default: `http://localhost:${WEB_PORT:-3000}` (see
  `Procfile.dev`).
- Which seeded user? The user's access level changes what the UI shows.
- Which project and samples, when the request says "any"?
- Which pipeline, and which version?
- Does "launch" mean open the submission form, submit, or submit and wait for a
  status change?
- Is the final page the listing, the new execution, or another view?
- Are submission, cancellation, deletion, or other mutations approved?
- Should the video show a non-default locale?

If the user cannot answer a choice that does not change the outcome, choose the
smallest deterministic seeded path and state the choice before continuing.

## Phase 2: inspect the repository and seed data

Read enough current source to map the flow. At minimum inspect:

- `AGENTS.md` and relevant `.github/instructions/*` files.
- `config/routes.rb` and route files for the feature.
- Controllers, views/components, and Stimulus controllers for each step.
- The existing system test closest to the flow (`test/system/`), as evidence of
  working locators and expected behavior. Do not use its fixtures as data.
- `db/seeds.rb`.
- `config/authentication/auth_config.yml` and the local sign-in route.
- `config/pipelines/pipelines.json` when the flow involves a pipeline.

Seed facts to verify against the current `db/seeds.rb` before relying on them:

- Seeds only run in the development environment.
- Users `user0@email.com` through `user9@email.com`, all with the development
  password set in `db/seeds.rb`. It is a local-only seed password, so it may be
  typed on screen; say so in the contract.
- Group owners are `user0`-`user5`; `user6` is Maintainer, `user7` Analyst,
  `user8` Guest. Prefer an owner (for example `user0@email.com`) unless the flow
  is about a lower access level.
- Each subgroup holds projects named `Outbreak <year - 2>` and
  `Outbreak <year - 1>`, derived from the current year. Derive these names at
  runtime; never hardcode a year.
- Sample counts default to `DEFAULT_SAMPLE_COUNT` (100).
- Group-to-group links are chosen with `.sample`, so they differ between
  databases. Do not build a flow on access granted only through a group link.

Database commands, only against the local development database:

```sh
AI_AGENT=1 devenv shell -- bin/rails db:prepare
AI_AGENT=1 devenv shell -- bin/rails db:seed
```

Seeds use upserts, so `db:seed` does not undo records created by an earlier
recording (for example a submitted workflow execution). Do not reset, replant,
or reseed a database without telling the user first. If the database is not a
local development database, stop and ask for a safe target.

## Phase 3: start the app, then dry-run

1. Check whether the app already answers at the base URL (for example
   `curl -sf -o /dev/null http://localhost:3000/` through `devenv shell --`).
2. If it does not, check services with
   `AI_AGENT=1 devenv shell -- devenv processes status`. If Postgres or Sapporo
   are not running, ask the user to start them with `devenv up` (never run
   `devenv up` in the foreground yourself). Then start the app with
   `AI_AGENT=1 devenv shell -- devenv tasks run rails:up` as a background
   process. See the `devenv up` pitfall below if that task fails on readiness.
3. Flows that submit workflows also need Sapporo (WES) and the GoodJob worker,
   both started by the steps above.
4. Open a fresh page with `openBrowserPage`. Confirm the base URL is local or
   explicitly approved.
5. Set the viewport to 1920x1080 (see pitfalls), then sign in through the real
   UI with the chosen seeded user.
6. Walk the whole path without recording. Confirm every locator, Turbo
   transition, dialog, validation, authorization boundary, and the final
   assertion.
7. Return to the contract's start state before recording. Do not use direct
   database shortcuts to fake UI state.

If the app, browser, seed data, or authentication is unavailable, report the
blocking condition and stop rather than producing a misleading video.

### Known environment pitfalls

- **Viewport.** The integrated browser's default viewport is small and can
  render the main sidebar icon-only. Call
  `await page.setViewportSize({ width: 1920, height: 1080 })` in
  `runPlaywrightCode` before exploring and again at the top of the recording
  script, because VS Code's own emulation settings can resize the page between
  calls.
- **Sidebar collapse is also a saved per-user preference.** Even at
  1920x1080 the sidebar can render collapsed if an earlier session clicked
  "Toggle sidebar menu"; the setting persists across page loads and sign-ins.
  After navigating, check for something only the expanded sidebar shows (for
  example `getByRole("button", { name: "Settings" })`) and click
  "Toggle sidebar menu" if it is missing.
- **Devise sign-out is DELETE-only.** `GET /users/sign_out` returns 404. Sign
  out through the "Sign out" item in the account menu
  (`getByRole("button", { name: "Account menu" })`, reachable only with the
  sidebar expanded). Then load the sign-in route and confirm the empty sign-in
  form appears, not an "already signed in" message.
- **Confirmations are in-page dialogs.** `turbo_confirm` prompts are rendered by
  the app (`Turbo.config.forms.confirm` in `app/javascript/application.js`), so
  find and click their buttons by role. `handleDialog` is only for native
  browser dialogs.
- **An already-running `devenv up` can block the task runner.** If Postgres or
  Sapporo already run under another `devenv up` (check
  `AI_AGENT=1 devenv shell -- devenv processes status`), `devenv tasks run
  rails:up` or `repo:preflight` can fail on readiness even though the services
  are healthy, because readiness is tracked per process tree. Start the app
  directly with `AI_AGENT=1 devenv shell -- bin/dev` as a background process
  that lives only for this session.
- **Turbo re-renders shift accessibility refs.** After a turbo-stream response,
  refs from `readPage` can go stale. Inside `runPlaywrightCode`, prefer role and
  label locators; a stable DOM id such as `#project_namespace_attributes_name`
  is acceptable when no accessible name exists.

## Phase 4: write and run the recording script

Write the whole script before starting the screencast, and save a copy next to
the video. The script must:

- Use the `page` supplied by `runPlaywrightCode`.
- Set the viewport to 1920x1080 and pass the same `size` to
  `page.screencast.start()`.
- Call `page.screencast.showActions()` and `page.screencast.showChapter()` for
  visual context.
- Wait for observable UI state (`expect`-style waits, `waitForURL`, locator
  `waitFor`), not arbitrary sleeps, except a short final pause so the end
  state is readable.
- Assert the expected page, dialog, selected records, and final outcome.
- Stop the screencast in `finally`, so a failed assertion still leaves a
  partial `.webm`.

Use this structure, replacing the scenario-specific steps:

```js
const out = "<absolute output folder>/<scenario-name>.webm";

await page.setViewportSize({ width: 1920, height: 1080 });

await page.screencast.start({
  path: out,
  size: { width: 1920, height: 1080 },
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

Run the complete script in one `runPlaywrightCode` call so pauses between tool
calls do not appear in the video. Note the wall-clock time the call took.

### Screencast pitfalls

- **`stop()` can resolve without releasing the recorder.** The script can
  finish and report success while the recorder keeps running. Every later
  `runPlaywrightCode` action on that page is then appended to the same file,
  until some later `stop()` finally closes it. The tell: a later
  `page.screencast.start()` on that page fails with
  `Screencast is already started`. Always run the verification in Phase 5.
- **Probe the recorder right after recording.** Immediately after the real
  recording, run a throwaway `page.screencast.start()`/`stop()` to a dummy path
  in the output folder. If `start()` fails with "already started", treat the
  real file as contaminated.
- **Retry on a fresh page.** After a leaked or suspect recording, open a new
  page with `openBrowserPage` rather than reusing the old one.
- **Short release race.** Even after a clean `stop()`, an immediate `start()`
  can fail with `Screencast is already started` for 1-2 seconds. Add
  `await page.waitForTimeout(1500)` before a retried `start()`.
- Delete throwaway `.webm` files made while diagnosing before the real
  recording, so a stale file is not mistaken for the final video.

## Phase 5: verify the file

A passing script is not proof of a clean video. Check the file itself, using
the `ffprobe` and `ffmpeg` from devenv:

1. Duration should be close to the script's wall-clock run time (seconds, not
   minutes):

   ```sh
   AI_AGENT=1 devenv shell -- ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "<file>.webm"
   ```

2. Frame size must be exactly 1920x1080:

   ```sh
   AI_AGENT=1 devenv shell -- ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "<file>.webm"
   ```

3. Extract the last frame and look at it with `view`: it should show the
   contract's end state, with the full expanded sidebar and no padding,
   letterboxing, or cropped content. `-sseof` seeks from the end of the file:

   ```sh
   AI_AGENT=1 devenv shell -- ffmpeg -v error -y -sseof -1 -i "<file>.webm" -frames:v 1 "<folder>/last-frame.png"
   ```

If the duration is far too long, the size is wrong, or the last frame shows
something other than the end state, delete the file and re-record on a fresh
page. Do not trim or re-encode the video to hide the problem.

## Phase 6: hand off evidence

Return:

1. A link to the `.webm`.
2. A link to the exact Playwright script.
3. The seeded user, group, project, samples, and pipeline used.
4. Expected versus actual outcome.
5. The verified duration and frame size.
6. Any side effects created and their status (for example a submitted workflow
   execution that now exists in the development database).
7. Any failed assertion, partial recording, or unresolved limitation.

Do not claim success unless the recorded assertions and final page match the
walkthrough contract **and** the Phase 5 checks pass.

## Example decision path

For a request to show login through launching a workflow, ending on the
workflow-executions page:

1. Inspect the sign-in route and local authentication behavior.
2. Choose a seeded group owner, for example `user0@email.com`, and one of its
   `Outbreak <year - 1>` projects.
3. Choose a pipeline from `config/pipelines/pipelines.json` that the current
   views and system tests show can be launched from selected samples.
4. Ask whether "launch" authorizes final submission or only opening the
   samplesheet/submission dialog.
5. Select samples through the UI, choose the pipeline, fill only the required
   fields, and submit only when approved.
6. Assert the workflow-executions page and, if submission was approved, the
   newly created execution.
