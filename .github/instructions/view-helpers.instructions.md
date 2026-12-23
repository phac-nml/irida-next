---
applyTo: "app/helpers/**,app/views/**,app/components/**,test/components/**/*.erb"
---

# Action View Helpers Guidelines

## Core

- Prefer Rails built-in helpers; keep custom helpers presentation-only, in dedicated, functionally grouped, properly namespaced modules (`app/helpers/*_helper.rb`), with comments only on complex ones.
- Follow semantic HTML; use security helpers for user content.

## Formatting

- Dates/times: localize with `l(...)`/`I18n.l`; use the `local_time` gem (`local_time`, `local_time_ago`) for timestamps rendered in the user's time zone; use `Time.current`, not `Time.now`.
- Numbers/text: `number_to_human_size` for file sizes, `number_with_delimiter`; `truncate`, `pluralize`, `simple_format`.

## Navigation, Assets, Forms, Layout

- `link_to` with path helpers; `button_to` for actions that change data; `current_page?` for nav highlighting.
- `image_tag` (with `alt`) instead of `<img>`.
- `form_with` with model binding; errors are styled via `field_with_errors`.
- `content_for`/`yield` for layout regions, `capture` for markup in variables, `render` with proper partial paths, `tag.*` for custom elements.

## Security

- `sanitize` user HTML (explicit `tags:` allowlist); `strip_tags`/`strip_links` to remove markup; `html_escape`/`h` for escaping.
- Escape JS with `escape_javascript`/`j`; use `json_escape` for JSON inside script tags.

## JavaScript & CSP

- Prefer Stimulus `data-controller`/`data-action` attributes over inline JS or inline event handlers (`onclick`).
- `javascript_include_tag` references esbuild output in `app/assets/builds` (see `esbuild.instructions.md`); use `javascript_path` for script paths.
- Every inline script needs a CSP nonce: `tag.script nonce: content_security_policy_nonce` (or `javascript_tag nonce: true`). Never disable CSP or use `unsafe-inline` as a workaround.
- Use Turbo Stream responses for dynamic updates and Stimulus for complex behavior.

## Testing

- Test complex custom helpers across inputs, including HTML escaping.
