# frozen_string_literal: true

# Sample listing/search queries as Groups::SamplesController and Projects::SamplesController build them
# (Sample::Query over the authorized project ids), on the largest group and project.
module ReleaseBenchmark
  SAMPLE_QUERY = -> { defined?(Sample::Query) && Sample::Query.method_defined?(:results) }

  def self.condition(field, operator, value)
    { "field" => field, "operator" => operator, "value" => value }
  end

  def self.sample_query(project_ids:, search: nil, conditions: nil, sort: "updated_at desc")
    params = { "sort" => sort, "project_ids" => project_ids }
    params["name_or_puid_i_cont"] = search if search
    if conditions
      params["groups_attributes"] = {
        "0" => { "conditions_attributes" => conditions.each_with_index.to_h { |c, i| [ i.to_s, c ] } }
      }
    end
    query = Sample::Query.new(params)
    raise ArgumentError, "invalid sample query: #{query.errors.full_messages.join(', ')}" unless query.valid?

    query.results
  end

  # Returns the count + page the samples table renders; `conditions` become one advanced search group.
  def self.sample_search(context, page: 1, **)
    context.paginated(sample_query(**), page:)
  end

  def self.group_samples(context, **)
    sample_search(context, project_ids: context.group_project_ids, **)
  end

  def self.project_samples(context, **)
    sample_search(context, project_ids: [ context.huge_project.id ], **)
  end

  SAMPLE_SORTS = [ "updated_at desc", "created_at desc", "name asc", "puid asc", "attachments_updated_at desc",
                   "metadata asc", "metadata desc" ].freeze
  {
    "group" => [ ->(ctx) { ctx.group_project_ids }, [ *SAMPLE_SORTS, "namespaces.puid asc" ] ],
    "project" => [ ->(ctx) { [ ctx.huge_project.id ] }, SAMPLE_SORTS ]
  }.each do |type, (project_ids, sorts)|
    paginated_query("samples.#{type}", sorts:, requires: SAMPLE_QUERY) do |ctx, sort|
      # "metadata" stands in for the profile's first metadata field, keeping case keys stable.
      # The controllers' includes also provide the join that sorting by "namespaces.puid" needs.
      sample_query(project_ids: project_ids.call(ctx),
                   sort: sort.sub(/\Ametadata /, "metadata_#{ctx.metadata_field(0)} "))
        .includes(project: { namespace: :parent })
    end
  end

  query("samples.group.default", requires: SAMPLE_QUERY) { |ctx| group_samples(ctx) }
  query("samples.group.page_50", requires: SAMPLE_QUERY) { |ctx| group_samples(ctx, page: 50) }
  query("samples.group.search_name", requires: SAMPLE_QUERY) { |ctx| group_samples(ctx, search: "000123") }
  query("samples.group.search_puid", requires: SAMPLE_QUERY) do |ctx|
    group_samples(ctx, search: ctx.sample_in(ctx.huge_project, offset: 100).puid)
  end
  query("samples.group.metadata_equals", requires: SAMPLE_QUERY) do |ctx|
    field = ctx.metadata_field(1)
    group_samples(ctx, conditions: [ condition("metadata.#{field}", "=", ctx.common_metadata_value(field)) ])
  end
  query("samples.group.metadata_contains", requires: SAMPLE_QUERY) do |ctx|
    field = ctx.metadata_field(3)
    value = ctx.common_metadata_value(field).to_s[0, 3]
    group_samples(ctx, conditions: [ condition("metadata.#{field}", "contains", value) ])
  end
  query("samples.group.metadata_in", requires: SAMPLE_QUERY) do |ctx|
    field = ctx.metadata_field(2)
    values = Sample.where(project_id: ctx.huge_project.id).where("metadata ? :field", field:)
                   .distinct.limit(3).pluck(Arel.sql("metadata ->> #{Sample.connection.quote(field)}"))
    group_samples(ctx, conditions: [ condition("metadata.#{field}", "in", values) ])
  end
  query("samples.group.metadata_exists", requires: SAMPLE_QUERY) do |ctx|
    group_samples(ctx, conditions: [ condition("metadata.#{ctx.metadata_field(5)}", "exists", nil) ])
  end
  query("samples.group.metadata_range", requires: SAMPLE_QUERY) do |ctx|
    group_samples(ctx, conditions: [ condition("metadata.#{ctx.metadata_field(6)}", ">=", "20"),
                                     condition("metadata.#{ctx.metadata_field(6)}", "<=", "40") ])
  end
  query("samples.group.metadata_date", requires: SAMPLE_QUERY) do |ctx|
    group_samples(ctx, conditions: [ condition("metadata.#{ctx.metadata_field(0)}", ">=", "2023-01-01") ])
  end
  query("samples.group.combined", requires: SAMPLE_QUERY) do |ctx|
    group_samples(ctx, search: "P0-", sort: "metadata_#{ctx.metadata_field(0)} asc",
                       conditions: [ condition("metadata.#{ctx.metadata_field(4)}", "exists", nil),
                                     condition("metadata.#{ctx.metadata_field(6)}", ">=", "50") ])
  end

  query("samples.project.default", requires: SAMPLE_QUERY) { |ctx| project_samples(ctx) }
  query("samples.project.page_100", requires: SAMPLE_QUERY) { |ctx| project_samples(ctx, page: 100) }
  query("samples.project.search_name", requires: SAMPLE_QUERY) { |ctx| project_samples(ctx, search: "000123") }
  query("samples.project.metadata_equals", requires: SAMPLE_QUERY) do |ctx|
    field = ctx.metadata_field(1)
    project_samples(ctx, conditions: [ condition("metadata.#{field}", "=", ctx.common_metadata_value(field)) ])
  end

  query("samples.group.select_all_ids", requires: SAMPLE_QUERY) do |ctx|
    query = Sample::Query.new("sort" => "updated_at desc", "project_ids" => ctx.group_project_ids)
    query.results.reorder(nil).where(updated_at: ..Time.current).select(:id)
  end
  query("samples.group.metadata_fields") do |ctx|
    -> { ctx.huge_group.reload.metadata_summary.keys }
  end
  query("samples.show.attachments") do |ctx|
    sample = ctx.sample_in(ctx.huge_project, offset: 10)
    ctx.memo(:sample_with_files) do
      Sample.joins(:attachments).where(project_id: ctx.huge_project.id).first || sample
    end.attachments.order(created_at: :desc).limit(50)
  end
end
