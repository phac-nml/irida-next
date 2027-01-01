# frozen_string_literal: true

# Every policy relation scope, unlimited (`.all`) and as a sorted, paginated listing. The paginated
# cases for the project and group default/personal scopes are in dashboards.rb.
module ReleaseBenchmark
  PROJECT_SORTS = [ "updated_at desc", "created_at desc", "name asc", "puid asc" ].freeze
  ATTACHMENT_SORTS = [ "created_at desc", "updated_at desc", "puid asc", "filename asc", "byte_size desc" ].freeze
  ATTACHMENT_QUERY_SORTS = [ "created_at desc", "updated_at desc", "puid asc", "file_blob_filename asc",
                             "file_blob_byte_size desc" ].freeze
  WORKFLOW_SORTS = [ "updated_at desc", "created_at desc", "name asc", "id asc", "run_id asc", "state asc" ].freeze
  WORKFLOW_QUERY = -> { defined?(WorkflowExecution::Query) }

  def self.scope_cases(name, sorts: [], requires: nil, &scope)
    query("#{name}.all", requires:) { |ctx| scope.call(ctx) }
    paginated_query(name, sorts:, requires:) { |ctx, sort| ctx.sorted(scope.call(ctx), sort) }
  end

  scope_cases("scopes.project.default") { |ctx| ctx.policy_scope(ProjectPolicy, ctx.user(:heavy), Project) }
  scope_cases("scopes.project.personal") do |ctx|
    ctx.policy_scope(ProjectPolicy, ctx.user(:heavy), Project, as: :personal)
  end
  %i[manageable manageable_without_shared_links].each do |scope|
    scope_cases("scopes.project.#{scope}", sorts: PROJECT_SORTS) do |ctx|
      ctx.policy_scope(ProjectPolicy, ctx.user(:heavy), Project, as: scope)
    end
  end
  scope_cases("scopes.project.group_projects", sorts: PROJECT_SORTS) do |ctx|
    ctx.policy_scope(ProjectPolicy, ctx.user(:owner), Project, as: :group_projects, group: ctx.huge_group)
  end
  scope_cases("scopes.project.project_samples_transferable", sorts: PROJECT_SORTS) do |ctx|
    ctx.policy_scope(ProjectPolicy, ctx.user(:owner), Project, as: :project_samples_transferable,
                                                               group: ctx.huge_group)
  end

  scope_cases("scopes.group.default") { |ctx| ctx.policy_scope(GroupPolicy, ctx.user(:heavy), Group) }
  %i[manageable public_groups].each do |scope|
    scope_cases("scopes.group.#{scope}", sorts: NAMESPACE_SORTS) do |ctx|
      ctx.policy_scope(GroupPolicy, ctx.user(:heavy), Group, as: scope)
    end
  end
  %i[default manageable].each do |scope|
    scope_cases("scopes.namespace.#{scope}", sorts: NAMESPACE_SORTS) do |ctx|
      ctx.policy_scope(NamespacePolicy, ctx.user(:heavy), Namespace, as: scope)
    end
  end

  scope_cases("scopes.sample.namespace_samples",
              sorts: [ "updated_at desc", "created_at desc", "name asc", "puid asc" ]) do |ctx|
    ctx.policy_scope(SamplePolicy, ctx.user(:heavy), Sample, as: :namespace_samples, namespace: ctx.huge_group)
  end

  { "group" => :huge_group, "project" => :huge_project }.each do |type, entity|
    namespace = ->(ctx) { type == "group" ? ctx.public_send(entity) : ctx.public_send(entity).namespace }

    scope_cases("scopes.member.#{type}",
                sorts: [ "user_email asc", "access_level desc", "created_at desc", "expires_at asc" ]) do |ctx|
      ctx.policy_scope(MemberPolicy, ctx.user(:owner), Member, namespace: namespace.call(ctx))
    end
    scope_cases("scopes.namespace_group_link.#{type}",
                sorts: [ "group_name asc", "group_access_level desc", "updated_at desc", "expires_at asc" ]) do |ctx|
      ctx.policy_scope(NamespaceGroupLinkPolicy, ctx.user(:owner), NamespaceGroupLink, namespace: namespace.call(ctx))
    end
    scope_cases("scopes.metadata_template.#{type}",
                sorts: [ "name asc", "created_at desc", "updated_at desc" ]) do |ctx|
      ctx.policy_scope(MetadataTemplatePolicy, ctx.user(:owner), MetadataTemplate,
                       namespace: namespace.call(ctx), include_ancestral_templates: true)
    end
    scope_cases("scopes.attachment.#{type}", sorts: ATTACHMENT_SORTS) do |ctx|
      # The namespace ids the disk usage resolver passes.
      ids = ctx.memo([ :attachment_namespaces, type ]) do
        namespace.call(ctx).self_and_descendants_of_type(
          [ Group.sti_name, Namespaces::ProjectNamespace.sti_name ]
        ).pluck(:id)
      end
      ctx.policy_scope(AttachmentPolicy, ctx.user(:owner), Attachment.joins(:file_blob),
                       as: :namespace_attachments, namespace_ids: ids)
    end

    # The group and project "Files" pages.
    paginated_query("files.#{type}", sorts: ATTACHMENT_QUERY_SORTS,
                                     requires: -> { defined?(Attachment::Query) }) do |ctx, sort|
      Attachment::Query.new("attachables" => [ namespace.call(ctx) ], "sort" => sort).results
    end
  end

  # Each workflow execution scope with the namespaces its listing page filters on.
  {
    "user" => lambda do |ctx|
      scope = ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:heavy), WorkflowExecution, as: :user,
                                                                                               user: ctx.user(:heavy))
      [ scope, ctx.memo(:we_namespaces) { scope.distinct.pluck(:namespace_id) } ]
    end,
    "group_shared" => lambda do |ctx|
      [ ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:owner), WorkflowExecution, as: :group_shared,
                                                                                       group: ctx.huge_group),
        [ ctx.huge_group.id ] ]
    end,
    "automated" => lambda do |ctx|
      [ ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:owner), WorkflowExecution, as: :automated,
                                                                                       project: ctx.huge_project),
        [ ctx.huge_project.namespace.id ] ]
    end,
    "automated_and_shared" => lambda do |ctx|
      [ ctx.policy_scope(WorkflowExecutionPolicy, ctx.user(:owner), WorkflowExecution, as: :automated_and_shared,
                                                                                       project: ctx.huge_project),
        [ ctx.huge_project.namespace.id ] ]
    end
  }.each do |name, listing|
    query("scopes.workflow_execution.#{name}.all") { |ctx| listing.call(ctx).first }
    paginated_query("scopes.workflow_execution.#{name}", sorts: WORKFLOW_SORTS,
                                                         requires: WORKFLOW_QUERY) do |ctx, sort|
      scope, namespace_ids = listing.call(ctx)
      WorkflowExecution::Query.new("sort" => sort, "namespace_ids" => namespace_ids, "scope" => scope).results
    end
  end
end
