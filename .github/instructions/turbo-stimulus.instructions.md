---
applyTo: "app/javascript/**,app/views/**,app/components/**,test/javascript/**"
---

# Turbo and Stimulus Guidelines

Build with progressive enhancement: Stimulus for behavior, Turbo for navigation and updates.

## Turbo Drive

- Opt out with `data-turbo="false"`; use `data-turbo-action="replace"` to skip pushing history; mark assets `data-turbo-track="reload"`.
- `window`/`document` persist across navigations; hook into `turbo:before-visit`, `turbo:visit`, `turbo:load`.

## Turbo Frames

- `<turbo-frame id="unique_id">` scopes links/forms to that frame; `target="_top"` breaks out; `data-turbo-frame="id"` targets another frame.
- Lazy-load with `src` plus `loading="lazy"` for initially hidden content (modals, hidden sections); use `turbo:before-frame-render` for custom rendering/animation; consider per-frame cache lifetimes.

## Turbo Streams

- Actions: append, prepend, replace, update, remove, before, after, morph, refresh; target by `target` (id) or `targets` (selector).
- Respond to form submissions with `text/vnd.turbo-stream.html`; broadcasts use WebSocket/SSE. Keep stream templates reusable across delivery methods, with content wrapped in `<template>`:

```html
<turbo-stream action="append" target="messages">
  <template><div id="message_1">New content</div></template>
</turbo-stream>
```

## Refreshes & Prefetching

- Morphing: `<meta name="turbo-refresh-method" content="morph">`, `<meta name="turbo-refresh-scroll" content="preserve">`; exclude with `data-turbo-permanent`; `refresh="morph"` on frames.
- Prefetch is disabled for the main app layout (`data-turbo-prefetch="false"` in `app/components/layout_component.html.erb`); don't re-enable it per link without a reason.

## Stimulus

- Semantically named, single-responsibility controllers under `app/javascript/controllers`, imported via esbuild entry points; brief comment describing each controller's purpose.
- `app/javascript/controllers/index.js` is auto-generated — run `bin/rails stimulus:manifest:update` after adding/removing controllers.
- Configure via the values API/data attributes; use `connect`/`disconnect` correctly and clean up in `disconnect` so controllers survive Turbo navigation without duplicate handlers.
- Actions: declarative `data-action="controller#method"`, behavior-based names (`submit`, `toggle`), small focused methods, `preventDefault()` when needed.
- Targets: descriptive names; use target accessors (`this.nameTarget`, `this.nameTargets`) and guard with `this.hasNameTarget` instead of manual DOM queries.
- Respond to Turbo lifecycle events and enhance Turbo Stream output from Stimulus where needed.
