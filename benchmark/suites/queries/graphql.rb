# frozen_string_literal: true

# GraphQL connections: the first page, a page deep behind an `after` cursor, and the last page, for
# every `orderBy` field. Connections are cursor paginated, so these differ from the Pagy listings.
module ReleaseBenchmark
  GRAPHQL_PAGE_SIZE = 50
  # Pages of 100 walked (once, untimed after warm-up) to find the cursor for `page_deep`.
  GRAPHQL_DEEP_PAGES = 5

  def self.run_graphql(context, query, persona:, variables:)
    result = IridaSchema.execute(query, variables:, context: { current_user: context.user(persona) })
    raise "GraphQL errors: #{result['errors'].first(2)}" if result["errors"].present?

    result.to_h
  end

  def self.graphql(context, query, persona: :heavy, variables: {})
    -> { run_graphql(context, query, persona:, variables:) }
  end

  def self.graphql_cursor(context, query, path:, persona:, variables:)
    GRAPHQL_DEEP_PAGES.times.reduce(nil) do |cursor, _|
      page = run_graphql(context, query, persona:, variables: variables.merge("first" => 100, "after" => cursor))
      info = page.dig("data", *path, "pageInfo")
      break cursor unless info["hasNextPage"]

      info["endCursor"]
    end
  end

  # `path` leads to the connection, e.g. %w[project samples]. `parent` is the root field call the
  # connection is nested in, `arguments` are extra literal connection arguments and `variables` is a
  # lambda returning the values for the `declarations`.
  def self.connection_cases(name, path:, persona: :owner, parent: nil, order_type: nil, sorts: [ nil ],
                            arguments: nil, declarations: nil, variables: ->(_ctx) { {} }, node: "id")
    signature = [ "$first: Int", "$last: Int", "$after: String", declarations,
                  ("$orderBy: #{order_type}" if order_type) ].compact.join(", ")
    call = [ "first: $first", "last: $last", "after: $after", arguments,
             ("orderBy: $orderBy" if order_type) ].compact.join(", ")
    connection = "#{path.last}(#{call}) { pageInfo { hasNextPage endCursor } nodes { #{node} } }"
    document = "query(#{signature}) { #{parent ? "#{parent} { #{connection} }" : connection} }"

    sorts.each do |sort|
      column, direction = sort&.split
      key = [ "graphql.#{name}", ("sort_#{column}_#{direction}" if sort) ].compact.join(".")
      base = lambda do |ctx|
        values = variables.call(ctx)
        sort ? values.merge("orderBy" => { "field" => column, "direction" => direction }) : values
      end
      page = lambda do |ctx, paging|
        work = graphql(ctx, document, persona:, variables: base.call(ctx).merge(paging))
        -> { work.call.dig("data", *path, "nodes") }
      end

      query("#{key}.page_first") { |ctx| page.call(ctx, { "first" => GRAPHQL_PAGE_SIZE }) }
      query("#{key}.page_deep") do |ctx|
        cursor = ctx.memo([ :cursor, key ]) { graphql_cursor(ctx, document, path:, persona:, variables: base.call(ctx)) }
        page.call(ctx, { "first" => GRAPHQL_PAGE_SIZE, "after" => cursor })
      end
      query("#{key}.page_last") { |ctx| page.call(ctx, { "last" => GRAPHQL_PAGE_SIZE }) }
    end
  end

  query("graphql.projects") { |ctx| graphql(ctx, GRAPHQL_PROJECTS) }
  query("graphql.project_samples") do |ctx|
    graphql(ctx, GRAPHQL_PROJECT_SAMPLES, persona: :owner, variables: { "path" => ctx.huge_project.full_path })
  end

  record_sorts = [ "created_at asc", "updated_at desc", "name asc" ]
  attachment_sorts = [ "created_at asc", "updated_at desc", "filename asc" ]
  group_id = ->(ctx) { { "groupId" => ctx.huge_group.to_global_id.to_s } }
  group_path = ->(ctx) { { "path" => ctx.huge_group.full_path } }
  project_path = ->(ctx) { { "path" => ctx.huge_project.full_path } }

  connection_cases("connection.projects", path: %w[projects], persona: :heavy, node: "puid fullPath name",
                                          order_type: "ProjectOrder", sorts: record_sorts)
  connection_cases("connection.group_id_projects", path: %w[projects], node: "puid fullPath name",
                                                   declarations: "$groupId: ID", arguments: "groupId: $groupId",
                                                   variables: group_id, order_type: "ProjectOrder", sorts: record_sorts)
  connection_cases("connection.groups", path: %w[groups], persona: :heavy, node: "puid fullPath name",
                                        order_type: "GroupOrder", sorts: record_sorts)
  connection_cases("connection.samples", path: %w[samples], persona: :heavy, node: "puid name metadata",
                                         order_type: "SampleOrder", sorts: record_sorts)
  connection_cases("connection.group_id_samples", path: %w[samples], node: "puid name metadata",
                                                  declarations: "$groupId: ID", arguments: "groupId: $groupId",
                                                  variables: group_id, order_type: "SampleOrder", sorts: record_sorts)
  connection_cases("connection.project.samples", path: %w[project samples], node: "puid name metadata",
                                                 parent: "project(fullPath: $path)", declarations: "$path: ID!",
                                                 variables: project_path, order_type: "SampleOrder",
                                                 sorts: record_sorts)
  connection_cases("connection.project.attachments", path: %w[project attachments], node: "puid metadata",
                                                     parent: "project(fullPath: $path)", declarations: "$path: ID!",
                                                     variables: project_path, order_type: "AttachmentOrder",
                                                     sorts: attachment_sorts)
  connection_cases("connection.group.attachments", path: %w[group attachments], node: "puid metadata",
                                                   parent: "group(fullPath: $path)", declarations: "$path: ID!",
                                                   variables: group_path, order_type: "AttachmentOrder",
                                                   sorts: attachment_sorts)
  connection_cases("connection.sample.attachments", path: %w[sample attachments], node: "puid metadata",
                                                    parent: "sample(puid: $puid)", declarations: "$puid: ID!",
                                                    variables: lambda do |ctx|
                                                      sample = ctx.memo(:graphql_sample) do
                                                        Sample.joins(:attachments)
                                                              .where(project_id: ctx.huge_project.id).first
                                                      end
                                                      { "puid" => sample.puid }
                                                    end,
                                                    order_type: "AttachmentOrder", sorts: attachment_sorts)
  connection_cases("connection.group.descendant_groups", path: %w[group descendantGroups], node: "puid fullPath",
                                                         parent: "group(fullPath: $path)", declarations: "$path: ID!",
                                                         variables: group_path)
  connection_cases("connection.group.projects", path: %w[group projects], node: "puid fullPath",
                                                parent: "group(fullPath: $path)", declarations: "$path: ID!",
                                                arguments: "includeSubGroups: true", variables: group_path)
  connection_cases("connection.workflow_executions", path: %w[workflowExecutions], persona: :heavy,
                                                     node: "id name state")
end
