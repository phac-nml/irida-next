---
applyTo: "app/helpers/**,app/views/**,app/components/**,test/components/**/*.erb"
---

# Action View Helpers Guidelines

- Custom helpers (`app/helpers/*_helper.rb`) are presentation-only.
- Timestamps: `local_time`/`local_time_ago` (`local_time` gem) to render in the user's time zone; localize dates with `l(...)`; use `Time.current`, not `Time.now`.
- `sanitize` user HTML only with an explicit `tags:` allowlist.
- Prefer Stimulus `data-controller`/`data-action` over inline JS or event handlers (`onclick`).
- Every inline script needs a CSP nonce: `tag.script nonce: content_security_policy_nonce` (or `javascript_tag nonce: true`). Never disable CSP or use `unsafe-inline` as a workaround.
