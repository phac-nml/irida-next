---
applyTo: "app/javascript/**,test/javascript/**,esbuild.config.mjs,vitest.config.js,package.json"
---

# esbuild & JavaScript Asset Guidelines

## Bundling

- **esbuild** (`esbuild.config.mjs`), not Import Maps (no `config/importmap.rb`). Add entry points to its `entryPoints` map (e.g. `application`, `active_admin`, workers); output goes to `app/assets/builds`, served by Propshaft.
- `pnpm` only: declare deps in `package.json`, install with `pnpm install`, keep `pnpm-lock.yaml` committed and in sync.
- The `alias` map dedupes host packages (e.g. `@hotwired/stimulus`) against the `pathogen_view_components` gem's bundled JS — don't remove aliases without understanding the single-instance requirement they enforce.

## Code organization

- Code lives in `app/javascript` (subdirectories such as `controllers`, `utilities`, `workers`); Stimulus controllers in `app/javascript/controllers`; index files to export from directories; consistent module naming.
- Standard ESM imports (`import { Controller } from "@hotwired/stimulus"`), named exports, no globals; lazy-load with dynamic `import()` where useful (e.g. workers).

## Commands

- `pnpm build` / `pnpm run build:js` (JS), `pnpm run build:css` (CSS), `pnpm run dev:js` (watch). Production (`NODE_ENV`/`RAILS_ENV=production`) minifies and drops sourcemaps.
- Vitest (`vitest.config.js`) unit tests for controllers/utilities: `pnpm test:js`; `pnpm test:js:coverage` before a PR; follow `docs/testing/javascript.md`.

## Security

- `package.json` uses `^`/`~` ranges; the committed lockfile pins exact versions — keep it in sync rather than rewriting ranges to exact versions. Update dependencies for security patches.
- Restrict inline scripts with CSP nonces; validate external scripts/content before bundling.
