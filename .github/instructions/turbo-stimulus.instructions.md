---
applyTo: "app/javascript/**,app/views/**,app/components/**,test/javascript/**"
---

# Turbo and Stimulus Guidelines

- Progressive enhancement: Stimulus for behavior, Turbo for navigation and updates.
- Prefetch is disabled app-wide (`data-turbo-prefetch="false"` in `app/components/layout_component.html.erb`); don't re-enable it per link without a reason.
- `app/javascript/controllers/index.js` is auto-generated — run `bin/rails stimulus:manifest:update` after adding/removing controllers.
- Clean up listeners/timers in `disconnect` so controllers survive Turbo navigation without duplicate handlers.
- Configure controllers via the values API.
- Use target accessors (`this.nameTarget(s)`) guarded by `this.hasNameTarget` instead of manual DOM queries.
