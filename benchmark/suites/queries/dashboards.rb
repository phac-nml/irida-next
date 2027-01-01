# frozen_string_literal: true

# Dashboard queries, built the way Dashboard::ProjectsController and Dashboard::GroupsController build
# them: policy scope -> ransack (search/sort) -> count + page.
module ReleaseBenchmark
  DASHBOARD_PERSONAS = %i[heavy light owner].freeze

  def self.dashboard_projects(context, persona, personal: false, search: nil, sort: "updated_at desc", page: 1)
    user = context.user(persona)
    scope = context.policy_scope(ProjectPolicy, user, Project, as: personal ? :personal : :default)
    q = scope.ransack(search ? { name_or_puid_cont: search } : {})
    q.sorts = sort
    { "any" => scope.limit(1), **context.paginated(q.result, page:) }
  end

  def self.dashboard_groups(context, persona, search: nil, sort: "created_at desc", page: 1)
    scope = context.policy_scope(GroupPolicy, context.user(persona), Group)
    listing = search ? scope : scope.without_descendants
    q = listing.ransack(search ? { name_or_puid_i_cont: search } : {})
    q.sorts = sort
    { "any" => scope.limit(1), **context.paginated(q.result.include_route, page:) }
  end

  DASHBOARD_PERSONAS.each do |persona|
    query("dashboard.projects.all.#{persona}") { |ctx| dashboard_projects(ctx, persona) }
    query("dashboard.projects.personal.#{persona}") { |ctx| dashboard_projects(ctx, persona, personal: true) }
    query("dashboard.groups.#{persona}", requires: -> { Group.respond_to?(:without_descendants) }) do |ctx|
      dashboard_groups(ctx, persona)
    end
  end

  query("dashboard.projects.all.heavy.last_page") do |ctx|
    scope = ctx.policy_scope(ProjectPolicy, ctx.user(:heavy), Project)
    dashboard_projects(ctx, :heavy, page: ctx.memo(:projects_last_page) { ctx.last_page(scope) })
  end
  query("dashboard.projects.all.heavy.search") { |ctx| dashboard_projects(ctx, :heavy, search: "project 12") }
  query("dashboard.projects.all.heavy.sort_name") { |ctx| dashboard_projects(ctx, :heavy, sort: "name asc") }
  query("dashboard.groups.heavy.search", requires: -> { Group.respond_to?(:without_descendants) }) do |ctx|
    dashboard_groups(ctx, :heavy, search: "12")
  end
  query("dashboard.groups.heavy.children", requires: -> { Group.respond_to?(:without_descendants) }) do |ctx|
    ctx.huge_group.children.include_route.order(created_at: :desc)
  end
end
