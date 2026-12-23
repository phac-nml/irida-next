---
applyTo: "app/assets/stylesheets/**/*.css,app/views/**/*.erb,app/components/**,test/components/**/*.erb"
---

# Tailwind CSS v4 Guidelines

## Configuration (CSS-based)

- Tailwind **v4**: there is no `tailwind.config.js`. Customize via `@theme` (design tokens as CSS variables) in `app/assets/stylesheets/application.tailwind.css`.
- `@plugin` loads plugins (e.g. `@plugin "flowbite/plugin"`); `@source` adds content paths (e.g. `@source "../../../node_modules/flowbite/**/*.js"`); `@source not` excludes directories; `@custom-variant` defines variants (e.g. dark mode).
- Built with `@tailwindcss/cli` (`pnpm run build:css`); unused styles are tree-shaken automatically — no purge config.

## Custom styles

- New utilities use `@utility` (works with all variants; may `@apply` existing utilities) — not `@layer utilities`.
- `@layer base` for base/reset styles, `@layer components` for component styles.

## Usage

- Mobile-first responsive design with breakpoint prefixes; Flexbox/Grid layouts; `container` with max-width constraints; Tailwind's spacing/typography scales consistently.
- Consistent button/form styling, validation states, and accessible labels; visible hover/focus states; transition utilities for interactive elements and Turbo Frame/Stream updates; styles must persist across Turbo navigation.

## Deprecated utilities (v4.2+)

- `inset-s-*`/`inset-e-*`, not `start-*`/`end-*`
- `outline-hidden`, not `outline-none` (when hiding outlines but keeping the property)
- `shadow-xs` for v3's `shadow-sm`
- `ring-3` for a 3px ring (v4 default is 1px)
- Important modifier goes last: `flex!`, not `!flex`
