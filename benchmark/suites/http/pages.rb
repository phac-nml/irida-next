# frozen_string_literal: true

# End-to-end page loads through Puma (routing, auth, policies, queries, view rendering and lazy
# turbo-frames). Sessions are logged in once per persona; `login` measures sign-in on its own.
module ReleaseBenchmark
  def self.samples_search_form(session, page, search)
    { "authenticity_token" => page.csrf_token, "q[name_or_puid_i_cont]" => search,
      "q[sort]" => "updated_at desc", "limit" => "20", "page" => "1" }
  end

  http_flow("login", persona: nil) do |ctx, session|
    session.login(ctx.user(:heavy).email, DataPlan::PASSWORD)
  end

  %i[heavy light owner].each do |persona|
    http_flow("dashboard.projects.#{persona}", persona:) { |_ctx, session| session.get("/dashboard/projects") }
    http_flow("dashboard.groups.#{persona}", persona:) { |_ctx, session| session.get("/dashboard/groups") }
  end
  http_flow("dashboard.projects.personal.heavy", persona: :heavy) do |_ctx, session|
    session.get("/dashboard/projects?personal=true")
  end
  http_flow("dashboard.projects.search.heavy", persona: :heavy) do |_ctx, session|
    session.get("/dashboard/projects?all_projects_q%5Bname_or_puid_cont%5D=project+12")
  end
  http_flow("dashboard.groups.search.heavy", persona: :heavy) do |_ctx, session|
    session.get("/dashboard/groups?all_groups_q%5Bname_or_puid_i_cont%5D=12")
  end
  http_flow("dashboard.groups.expand.heavy", persona: :heavy) do |ctx, session|
    session.get("/dashboard/groups?parent_id=#{ctx.huge_group.id}&level=1&posinset=1&setsize=1&tabindex=0",
                headers: { "Accept" => HttpSession::TURBO_STREAM })
  end

  http_flow("group.show", persona: :owner) { |ctx, session| session.get("/#{escape_path(ctx.huge_group.full_path)}") }
  http_flow("project.show", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_project.full_path)}")
  end

  http_flow("group.samples.index", persona: :owner) do |ctx, session|
    session.get("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples")
  end
  http_flow("group.samples.search", persona: :owner) do |ctx, session|
    base = "/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples"
    page = session.get(base, frames: false)
    session.post("#{base}/search", form: samples_search_form(session, page, "000123"), turbo_stream: true)
  end
  http_flow("group.samples.page_50", persona: :owner) do |ctx, session|
    session.get("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples?page=50&limit=20")
  end
  http_flow("project.samples.index", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_project.full_path)}/-/samples")
  end
  http_flow("project.samples.search", persona: :owner) do |ctx, session|
    base = "/#{escape_path(ctx.huge_project.full_path)}/-/samples"
    page = session.get(base, frames: false)
    session.post("#{base}/search", form: samples_search_form(session, page, "000123"), turbo_stream: true)
  end

  %w[files metadata history].each do |tab|
    http_flow("sample.show.#{tab}", persona: :owner) do |ctx, session|
      sample = ctx.memo(:http_sample) do
        Sample.joins(:attachments).where(project_id: ctx.huge_project.id).first || ctx.sample_in(ctx.huge_project)
      end
      session.get("/#{escape_path(ctx.huge_project.full_path)}/-/samples/#{sample.id}?tab=#{tab}")
    end
  end

  http_flow("workflow_executions.user.heavy", persona: :heavy) { |_ctx, session| session.get("/-/workflow_executions") }
  http_flow("workflow_executions.group", persona: :owner) do |ctx, session|
    session.get("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/workflow_executions")
  end
  http_flow("workflow_executions.project", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_project.full_path)}/-/workflow_executions")
  end
  http_flow("data_exports.heavy", persona: :heavy) { |_ctx, session| session.get("/-/data_exports") }
  http_flow("activity.group", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_group.full_path)}/activity")
  end
  http_flow("activity.project", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_project.full_path)}/-/activity")
  end
  http_flow("metadata_import.dialog", persona: :owner) do |ctx, session|
    session.get("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples/file_import/new",
                headers: { "Accept" => HttpSession::TURBO_STREAM })
  end

  http_flow("graphql.project_samples", persona: nil) do |ctx, session|
    user = ctx.user(:owner)
    token = ctx.memo(:graphql_token) do
      user.personal_access_tokens.create!(name: "release-benchmark", scopes: [ "read_api" ],
                                          expires_at: 7.days.from_now.to_date).token
    end
    auth = "Basic #{Base64.strict_encode64("#{user.email}:#{token}")}"
    session.post("/api/graphql", json: { query: GRAPHQL_PROJECT_SAMPLES, variables: { path: ctx.huge_project.full_path } },
                                 headers: { "Authorization" => auth, "Accept" => "application/json" })
  end
end
