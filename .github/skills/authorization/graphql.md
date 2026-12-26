# GraphQL authorization

Part of the [authorization skill](SKILL.md). `Types::BaseObject`, `Resolvers::BaseResolver` and `Mutations::BaseMutation` include `ActionPolicy::GraphQL::Behaviour`. `IridaSchema.execute` sets `Current.token` from the request context.

## Layers

1. **API access (token scopes):** `GraphqlPolicy#query?` passes for a session user, or for an active token with the `api` or `read_api` scope. `#mutate?` passes for a session user, or for an active token with the `api` scope. Mutations call it in `ready?`: `authorize!(to: :mutate?, with: GraphqlPolicy, context: { user: context[:current_user], token: context[:token] })`. A new mutation must do the same.
2. **Per-object visibility:** object types define `self.authorized?(object, context)` as `super && allowed_to?(:read?, object, context: { user: context[:current_user], token: context[:token] })` (`SampleType` uses `:read_sample?` on `object.project`). Denied objects raise "…was hidden due to permissions" (`IridaSchema.unauthorized_object`). Every new object type that exposes records needs this. Input, order, filter, enum and error types don't.
3. **Lists:** resolvers return `authorized_scope(Model, type: :relation, …)` (e.g. `GroupsResolver`), or authorize a parent first (`ProjectsResolver`: `authorize!(group, to: :read?, with: GroupPolicy)`).
4. **Record-level writes:** today mostly inside the services that mutations call. When migrating, move them into the mutation (see [migrating-service-auth.md](migrating-service-auth.md)).

## Pre-authorized children

Field resolvers on an already-authorized parent may set `context.scoped_set!(:<type>_preauthorized, true)` so the child type skips its per-object check. Examples: `ProjectSamplesResolver` and `ProjectAttachmentsResolver` on `ProjectType`. Top-level list resolvers (`ProjectsResolver`, `SamplesResolver`) set it only because `QueryConcern#params` (`app/graphql/concerns/query_concern.rb`) scopes results with `authorized_scope` / `authorize!(group, to: :sample_listing?)`. Only do this when the parent's check, or an `authorized_scope`, already covers every returned record.

`IridaSchema` maps `ActionPolicy::Unauthorized` to a `GraphQL::ExecutionError` with `extensions: { code: :unauthorized, … }`. After changing types or fields, regenerate the schema with `bin/rails graphql:dump_schema`.
