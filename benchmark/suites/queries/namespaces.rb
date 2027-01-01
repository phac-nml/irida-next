# frozen_string_literal: true

# Namespace hierarchy, workflow execution, attachment, activity and GraphQL queries.
module ReleaseBenchmark
  WORKFLOW_QUERY = -> { defined?(WorkflowExecution::Query) }

  def self.workflow_listing(context, scope, namespace_ids)
    query = WorkflowExecution::Query.new("sort" => "updated_at desc", "namespace_ids" => namespace_ids, "scope" => scope)
    context.paginated(query.results)
  end

  query("namespaces.group.descendants") { |ctx| ctx.huge_group.self_and_descendants.include_route }
  query("namespaces.group.project_namespaces") do |ctx|
    Namespaces::ProjectNamespace.where(parent_id: ctx.huge_group.self_and_descendant_ids).include_route
  end
  query("namespaces.group.ancestors") do |ctx|
    ctx.memo(:deepest_group) { Group.joins(:route).order(Arel.sql("LENGTH(routes.path) DESC")).first }.self_and_ancestors
  end
  query("namespaces.find_by_full_path") do |ctx|
    path = ctx.memo(:deep_project_path) { Project.order(:created_at).last.namespace.full_path }
    -> { Namespaces::ProjectNamespace.find_by_full_path(path) }
  end
  query("namespaces.manageable.heavy") do |ctx|
    ctx.policy_scope(NamespacePolicy, ctx.user(:heavy), Namespace, as: :manageable)
  end
  query("projects.group_projects.owner") do |ctx|
    ctx.policy_scope(ProjectPolicy, ctx.user(:owner), Project, as: :group_projects, group: ctx.huge_group)
  end
  query("groups.samples_count_aggregated") { |ctx| -> { ctx.huge_group.reload.aggregated_samples_count } }

  query("workflow_executions.user.heavy", requires: WORKFLOW_QUERY) do |ctx|
    scope = ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:heavy), WorkflowExecution, as: :user,
                                                                                             user: ctx.user(:heavy))
    workflow_listing(ctx, scope, ctx.memo(:we_namespaces) { scope.distinct.pluck(:namespace_id) })
  end
  query("workflow_executions.group_shared", requires: WORKFLOW_QUERY) do |ctx|
    scope = ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:owner), WorkflowExecution, as: :group_shared,
                                                                                             group: ctx.huge_group)
    workflow_listing(ctx, scope, [ ctx.huge_group.id ])
  end
  query("workflow_executions.project_automated_and_shared", requires: WORKFLOW_QUERY) do |ctx|
    scope = ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:owner), WorkflowExecution,
                             as: :automated_and_shared, project: ctx.huge_project)
    workflow_listing(ctx, scope, [ ctx.huge_project.namespace.id ])
  end
  query("workflow_executions.samples") do |ctx|
    we = ctx.memo(:big_we) do
      SamplesWorkflowExecution.group(:workflow_execution_id).order(Arel.sql("COUNT(*) DESC"))
                              .limit(1).pluck(:workflow_execution_id).first
    end
    SamplesWorkflowExecution.where(workflow_execution_id: we).includes(:sample).order(:created_at)
  end

  query("attachments.group.namespace_attachments") do |ctx|
    scope = ctx.policy_scope(AttachmentPolicy, ctx.user(:owner), Attachment, as: :namespace_attachments,
                                                                            namespace_ids: [ ctx.huge_group.id ])
    ctx.paginated(scope.order(created_at: :desc))
  end
  query("attachments.project.namespace_attachments") do |ctx|
    scope = ctx.policy_scope(AttachmentPolicy, ctx.user(:owner), Attachment, as: :namespace_attachments,
                                                                            namespace_ids: [ ctx.huge_project.namespace.id ])
    ctx.paginated(scope.order(created_at: :desc))
  end

  query("activity.group") { |ctx| ctx.paginated(ctx.huge_group.retrieve_group_activity, limit: 10) }
  query("activity.project") do |ctx|
    ctx.paginated(ctx.huge_project.namespace.retrieve_project_activity, limit: 10)
  end

  query("metadata_templates.group") do |ctx|
    ctx.policy_scope(MetadataTemplatePolicy, ctx.user(:owner), MetadataTemplate, namespace: ctx.huge_group,
                                                                                 include_ancestral_templates: true)
  end

  query("data_exports.user") do |ctx|
    ctx.paginated(DataExport.where(user: ctx.user(:heavy)).order(created_at: :desc))
  end

  def self.graphql(context, query, persona: :heavy, variables: {})
    lambda do
      result = IridaSchema.execute(query, variables:, context: { current_user: context.user(persona) })
      raise "GraphQL errors: #{result['errors'].first(2)}" if result["errors"].present?

      result.to_h
    end
  end

  query("graphql.projects") { |ctx| graphql(ctx, GRAPHQL_PROJECTS) }
  query("graphql.project_samples") do |ctx|
    graphql(ctx, GRAPHQL_PROJECT_SAMPLES, persona: :owner, variables: { "path" => ctx.huge_project.full_path })
  end
end
