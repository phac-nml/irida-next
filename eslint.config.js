import { defineConfig } from "eslint/config";
import js from "@eslint/js";
import globals from "globals";
import prettierConfig from "eslint-config-prettier";

export default defineConfig([
  // Apply recommended rules
  js.configs.recommended,

  // Global ignores (similar to .prettierignore)
  {
    ignores: [
      "node_modules/**",
      "vendor/**",
      "coverage/**",
      "tmp/**",
      "log/**",
      "storage/**",
      "public/assets/**",
      "app/assets/builds/**",
      ".devenv/**",
      "docs-site/**", // Docusaurus has its own linting
      "vendor/javascript/**",
    ],
  },

  // Application JavaScript files (Stimulus controllers, utilities)
  {
    name: "app-javascript",
    files: [
      "app/javascript/**/*.js",
      "embedded_gems/**/app/javascript/**/*.js",
      "embedded_gems/**/app/assets/javascripts/**/*.js",
    ],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "module",
      globals: {
        ...globals.browser,
        // Hotwire/Turbo globals
        Turbo: "readonly",
        // Flowbite globals
        Tooltip: "readonly",
        Modal: "readonly",
        Drawer: "readonly",
        Dropdown: "readonly",
        Tabs: "readonly",
        Collapse: "readonly",
        Carousel: "readonly",
        Dismiss: "readonly",
        Popover: "readonly",
        // Node.js globals used in some files
        process: "readonly",
      },
    },
    rules: {
      "no-console": ["warn", { allow: ["error", "warn"] }],
      "prefer-const": "error",
      "no-var": "error",
      "no-unused-vars": ["warn", { argsIgnorePattern: "^_" }],
    },
  },

  // Standalone demo scripts (plain browser scripts outside the asset pipeline)
  {
    name: "demo-javascript",
    files: ["demos/**/*.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "script",
      globals: {
        ...globals.browser,
      },
    },
    rules: {
      "no-console": "off",
    },
  },

  // Standalone demo Node scripts (e.g. CLI scripts run outside the asset pipeline)
  {
    name: "demo-node-javascript",
    files: ["demos/**/*.mjs"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "module",
      globals: {
        ...globals.node,
      },
    },
    rules: {
      "no-console": "off",
    },
  },

  // Build configuration and Node.js files
  {
    name: "node-files",
    files: ["app/assets/config/**/*.js", "*.config.js", "*.config.mjs"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "module",
      globals: {
        ...globals.node,
      },
    },
    rules: {
      "no-console": "off",
    },
  },

  // Test JavaScript files (Vitest + Stimulus controller tests)
  {
    name: "test-javascript",
    files: ["test/javascript/**/*.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "module",
      globals: {
        ...globals.browser,
        // Vitest globals (enabled via vitest.config.js globals: true)
        describe: "readonly",
        it: "readonly",
        expect: "readonly",
        beforeEach: "readonly",
        afterEach: "readonly",
        beforeAll: "readonly",
        afterAll: "readonly",
        vi: "readonly",
        // Flowbite globals (may be stubbed in tests)
        Tooltip: "readonly",
        Modal: "readonly",
        Drawer: "readonly",
        Dropdown: "readonly",
      },
    },
    rules: {
      "no-console": ["warn", { allow: ["error", "warn"] }],
      "prefer-const": "error",
      "no-var": "error",
      "no-unused-vars": ["warn", { argsIgnorePattern: "^_" }],
    },
  },

  // Disable Prettier-conflicting rules (must be last)
  prettierConfig,
]);
