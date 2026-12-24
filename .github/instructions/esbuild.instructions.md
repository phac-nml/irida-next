---
applyTo: "app/javascript/**,test/javascript/**,esbuild.config.mjs,vitest.config.js,package.json"
---

# esbuild & JavaScript Asset Guidelines

- **esbuild** (`esbuild.config.mjs`), not Import Maps (no `config/importmap.rb`). Add entry points to its `entryPoints` map (e.g. `application`, `active_admin`, workers); output goes to `app/assets/builds`, served by Propshaft.
- The `alias` map dedupes host packages (e.g. `@hotwired/stimulus`) against the `pathogen_view_components` gem's bundled JS — don't remove aliases without understanding the single-instance requirement they enforce.
- Stimulus controllers live in `app/javascript/controllers`.
- `pnpm` only: declare deps in `package.json`, install with `pnpm install`, keep `pnpm-lock.yaml` committed and in sync. `package.json` uses `^`/`~` ranges and the lockfile pins exact versions — don't rewrite ranges to exact versions.
- Build: `pnpm build` / `pnpm run build:js` (JS), `pnpm run build:css` (CSS), `pnpm run dev:js` (watch). Production (`NODE_ENV`/`RAILS_ENV=production`) minifies and drops sourcemaps.
- Vitest (`vitest.config.js`): `pnpm test:js`; `pnpm test:js:coverage` before a PR; follow `docs/testing/javascript.md`.
