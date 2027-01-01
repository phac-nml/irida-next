# frozen_string_literal: true

# Namespace hierarchy, activity and other model listings. Policy scopes are in scopes.rb.
module ReleaseBenchmark
  NAMESPACE_SORTS = [ "created_at desc", "updated_at desc", "name asc", "puid asc" ].freeze
  HIERARCHY_LISTINGS = {
    "namespaces.group.descendants" => ->(ctx) { ctx.huge_group.self_and_descendants.include_route },
    "namespaces.group.project_namespaces" => lambda do |ctx|
      Namespaces::ProjectNamespace.where(parent_id: ctx.huge_group.self_and_descendant_ids).include_route
    end
  }.freeze

  HIERARCHY_LISTINGS.each do |name, listing|
    query(name) { |ctx| listing.call(ctx) }
    paginated_query(name, sorts: NAMESPACE_SORTS) { |ctx, sort| ctx.sorted(listing.call(ctx), sort) }
  end
  query("namespaces.group.ancestors") do |ctx|
    ctx.memo(:deepest_group) { Group.joins(:route).order(Arel.sql("LENGTH(routes.path) DESC")).first }.self_and_ancestors
  end
  query("namespaces.find_by_full_path") do |ctx|
    path = ctx.memo(:deep_project_path) { Project.order(:created_at).last.namespace.full_path }
    -> { Namespaces::ProjectNamespace.find_by_full_path(path) }
  end
  query("groups.samples_count_aggregated") { |ctx| -> { ctx.huge_group.reload.aggregated_samples_count } }

  query("workflow_executions.samples") do |ctx|
    we = ctx.memo(:big_we) do
      SamplesWorkflowExecution.group(:workflow_execution_id).order(Arel.sql("COUNT(*) DESC"))
                              .limit(1).pluck(:workflow_execution_id).first
    end
    SamplesWorkflowExecution.where(workflow_execution_id: we).includes(:sample).order(:created_at)
  end

  # Activity isn't ransackable; both relations already come newest first, the only order the UI offers.
  paginated_query("activity.group", sorts: [ "created_at desc" ], limit: 10) do |ctx, _sort|
    ctx.huge_group.retrieve_group_activity
  end
  paginated_query("activity.project", sorts: [ "created_at desc" ], limit: 10) do |ctx, _sort|
    ctx.huge_project.namespace.retrieve_project_activity
  end

  paginated_query("data_exports.user", sorts: [ "created_at desc", "expires_at asc", "name asc", "export_type asc",
                                                "status asc", "id asc" ]) do |ctx, sort|
    ctx.sorted(DataExport.where(user: ctx.user(:heavy)), sort)
  end
end
