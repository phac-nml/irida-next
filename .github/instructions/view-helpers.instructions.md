---
applyTo: "app/helpers/**,app/views/**,app/components/**,test/components/**/*.erb"
---

# Action View Helpers Guidelines

## Core

- Prefer Rails built-in helpers; keep custom helpers presentation-only, in dedicated, functionally grouped, properly namespaced modules (`app/helpers/*_helper.rb`), with comments only on complex ones.
- Follow semantic HTML; use security helpers for user content; consider caching for expensive rendering.

## Formatting

- Time: `time_ago_in_words` / `distance_of_time_in_words`; use `Time.current`, not `Time.now`; format dates consistently.
- Numbers: `number_to_currency`, `number_to_percentage`, `number_to_human_size` (file sizes), `number_with_delimiter`, `number_with_precision`.
- Text: `truncate`, `excerpt`, `word_wrap`, `pluralize`, `simple_format`.

## Navigation, Assets, Forms, Layout

- `link_to` with path helpers; `button_to` for actions that change data; `url_for` for dynamic URLs; `current_page?` for nav highlighting; `mail_to` for email links.
- `image_tag` (with `alt`) instead of `<img>`; `stylesheet_link_tag`, `audio_tag`/`video_tag`, `asset_path`.
- `form_with` with model binding; proper field helpers (`collection_select` for associations); handle errors via `field_with_errors`; form builders for consistent styling.
- `content_for`/`yield` for layout regions, `capture` for markup in variables, `render` with proper partial paths, `tag.*` for custom elements.

## Security

- `sanitize` user HTML (explicit `tags:` allowlist); `strip_tags`/`strip_links` to remove markup; `html_escape`/`h` for escaping.
- Escape JS with `escape_javascript`/`j`; use `json_escape` for JSON inside script tags.

## JavaScript & CSP

- Prefer Stimulus `data-controller`/`data-action` attributes over inline JS or inline event handlers (`onclick`).
- `javascript_include_tag` references esbuild output in `app/assets/builds` (see `esbuild.instructions.md`); use `javascript_path` for script paths.
- Every inline script needs a CSP nonce: `javascript_tag nonce: true` / `tag.script nonce: true`; `javascript_csp_nonce` gives the current nonce. Never disable CSP or use `unsafe-inline` as a workaround.
- Use Turbo Stream responses for dynamic updates and Stimulus for complex behavior.

## Performance & Testing

- Fragment-cache with `cache [record, …]`; use Russian Doll caching for nested content; `benchmark` slow sections; move expensive work to background jobs.
- Test complex custom helpers across inputs, including HTML escaping.
