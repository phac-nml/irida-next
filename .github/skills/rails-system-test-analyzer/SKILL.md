---
name: rails-system-test-analyzer
description: Analyzes IRIDA Next's Rails system tests (test/system/*_test.rb) to identify which ones only exercise server-rendered content and could be converted to faster ActionDispatch::IntegrationTest controller tests. Use when optimizing the test suite, reviewing system tests for speed, or when asked whether a system test needs a real browser.
disable-model-invocation: true
---

# Rails System Test Analyzer

Determine whether each system test in `test/system/` truly requires Capybara/Playwright
browser rendering, or only verifies server-rendered HTML and could become a faster
`ActionDispatch::IntegrationTest` controller test.

## Core principle

System tests should ONLY be used when the behavior under test requires a real browser:
Stimulus/Turbo interactions, client-side state, or browser-only features (drag-and-drop,
file preview, etc.). If a test only checks server-rendered HTML, form submissions, and
redirects, it belongs in `test/controllers/`.

**This repo leans heavily on Hotwire and `Pathogen::*` ViewComponents.** Many components
embed Stimulus controllers inside their own templates, invisible from the page's view
code — a plain grep for `data-controller` in `app/views` is not enough. Step 3 below
handles this.

## Step 1: Identify system tests

If a specific file/path was given, analyze that. Otherwise:

```bash
find test/system -name "*_test.rb" -type f
```

This repo uses minitest (`ActionDispatch::SystemTestCase`), not RSpec — there is no
`spec/system`.

## Step 2: Trace the code path per test

For each test case:

1. Extract test actions: `visit`, `click_on`, `click_link`, `click_button`, `fill_in`,
   `select`, `check`, `uncheck`, `choose`, `attach_file`.
2. Map `visit some_path` to a controller action via `config/routes.rb`.
3. From the controller action, find: the view template, partials rendered (`render`),
   layouts, and helpers (`app/helpers/`).
4. Note every `render Pathogen::...` (or other `app/components/**/*.rb`) call in that
   path — these need the extra check in Step 3.

## Step 3: JavaScript detection

### 3a. App-level JS (same as any Rails app)

Scan the view/partial/layout/helper chain for:

**Stimulus/Hotwire (REQUIRES system test):**
`data-controller=`, `data-action=`, `data-*-target=`, `<turbo-frame`, `<turbo-stream`,
`data-turbo-method=`, `data-turbo-confirm=`, `data-turbo-frame=`

**Traditional JS (REQUIRES system test):**
`<script>` with logic, `onclick=`/`onchange=`/`onsubmit=`, `javascript:` links

**Capybara JS assertions (suggests JS dependency):**
`have_css`/`have_selector` with `wait:`, `accept_alert`, `accept_confirm`,
`dismiss_confirm`, `execute_script`, `evaluate_script`, `within_window`

### 3b. Pathogen component JS (the part upstream Rails apps don't need)

A page can use a `Pathogen::*` component that injects Stimulus behavior without any
literal `data-controller` text in `app/views`. Check component usage against this list
before concluding "no JavaScript":

**Always interactive (Stimulus-backed, KEEP if rendered on the page):**
- `Pathogen::Disclosure` (`pathogen--disclosure`) — expand/collapse state
- `Pathogen::Sidebar` (`pathogen--sidebar`) — collapse/expand, persisted open state
- `Pathogen::Tabs` (`pathogen--tabs`) — tab switching, optional URL sync
- `Pathogen::Toolbar` (`pathogen--toolbar`) — responsive reflow of toolbar items
- `Pathogen::DataGridComponent` / `data_grid/*` (`pathogen--data-grid`) — interactive grid behavior
- `Pathogen::Avatar` (`pathogen--avatar`) — broken-image fallback handling
- `Pathogen::Tooltip` (`pathogen--tooltip`) — hover/focus-triggered tooltip

**Conditionally interactive (check the call site):**
- `Pathogen::Link` / `Pathogen::Button` only add `pathogen--tooltip` when rendered with
  a `tooltip:` (or similar tooltip-enabling) argument. Without it, they render as plain
  `<a>`/`<button>` and don't require a browser on their own.

**Presentational (no JS; safe to ignore for this analysis):**
- `Pathogen::Badge`, `Pathogen::BaseButton`, `Pathogen::ConditionalWrapper`,
  `Pathogen::Typography::*`, `Pathogen::Form::Switch`, `Pathogen::Form::RadioButton`

**Unlisted or custom `Pathogen::*`/`app/components/*` component?** Resolve the gem path
and grep its templates directly instead of guessing:

```bash
bundle show pathogen_view_components
grep -rn "data-controller\|data:\s*{.*controller\|'controller'\s*=>" \
  "$(bundle show pathogen_view_components)/app/components/pathogen/<component>*"
```

For app-local components, grep `app/components/` the same way.

## Step 4: Classify each test

**KEEP AS SYSTEM TEST if:**
- Any JavaScript detected in Step 3a, or an always/conditionally-interactive Pathogen
  component is used with its JS-enabling option, or a JS-specific Capybara matcher is used
- Test verifies dynamic content updates or client-side validation
- Test involves file upload previews or other browser-only features

**CONVERT TO CONTROLLER TEST if:**
- No JavaScript in the code path (including Pathogen components per 3b)
- Only tests server-rendered content, redirects, flash messages, or presence of static
  elements
- Form submissions without JS enhancement

When in doubt, recommend keeping as a system test.

## Step 5: Report

For each test file:

```
## [test_file_name.rb]

### Test: "test description"
- **Code path**: UsersController#create -> views/users/new.html.erb -> Pathogen::Tabs
- **JavaScript detected**: None / [list findings, including Pathogen components]
- **Recommendation**: CONVERT / KEEP
- **Confidence**: High / Medium / Low
- **Reason**: [brief explanation]

[If CONVERT, provide a controller test skeleton]
```

## Controller test conversion template

This repo uses minitest fixtures, not factories:

```ruby
# test/controllers/[controller]_test.rb

class [Controller]Test < ActionDispatch::IntegrationTest
  test "[original test name]" do
    user = users(:one)

    get new_user_path
    assert_response :success

    post users_path, params: { user: { name: "Test" } }

    assert_redirected_to user_path(User.last)
    follow_redirect!
    assert_select "h1", "Test"
  end
end
```

## Summary

At the end, provide:

```
## Summary

- Total system tests analyzed: X
- Tests requiring system test (JS detected, incl. Pathogen components): Y
- Tests convertible to controller tests: Z

### Quick wins (high confidence conversions)
1. test_file.rb - test_name

### Needs review (medium confidence)
1. ...
```

## Important notes

- Always read the actual test, view, controller, and (when used) `Pathogen::*` component
  source — don't guess.
- Check JS inherited from layouts, not just the direct view.
- Some Turbo features work without JS (progressive enhancement); don't flag `<turbo-frame>`
  alone as proof of required JS if the test only checks the initial server-rendered state.
- Provide actionable, copy-pasteable controller test code for every CONVERT recommendation.
