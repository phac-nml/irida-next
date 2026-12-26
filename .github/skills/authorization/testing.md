# Testing access control

Part of the [authorization skill](SKILL.md). Users and their access levels per group/project are in the [fixture cheat-sheet](../ci-and-testing/fixtures.md). Common choices: `john_doe` (owner of most), `ryan_doe` (guest), `joan_doe` (maintainer), `steve_doe` (no memberships), `user_bot_account0` (project uploader bot).

- **Policy tests** (`test/policies/`): `ProjectPolicy.new(record, user: users(:x)).apply(:rule?)` → `assert`/`assert_not`. Scopes: `policy.apply_scope(Project, type: :relation[, name: :named, scope_options: { … }])`. Cover allowed and denied users, and archived projects for rules covered by a policy's archived `pre_check` (see [policies.md](policies.md)).
- **Controller tests:** `sign_in users(:x)`, then request. Denied actions respond `assert_response :unauthorized`. Every new action gets at least one denied-user test (e.g. `ryan_doe` for writes, `steve_doe` for reads).
- **GraphQL tests** (`test/graphql/`): cover the token scopes (`read_api` can't mutate), a user without access (hidden object or `unauthorized` error), and a user with access.
- **Flags:** every Flipper flag is on in tests. Use `Flipper.disable(:global_groups)` etc. to cover the off path when a rule depends on a flag.
