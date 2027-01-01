# frozen_string_literal: true

require_relative "data_plan"

module ReleaseBenchmark
  class << self
    attr_accessor :profile, :profile_name
  end

  # Well-known benchmark entities (personas, the huge group/project) plus helpers that mirror how the
  # controllers build their queries.
  # Marks a relation that yields a single COUNT value rather than records.
  module CountOnly
    def benchmark_count?
      true
    end
  end

  class Context
    attr_reader :profile

    def initialize(profile)
      @profile = profile
      @cache = {}
    end

    def plan
      @cache[:plan] ||= DataPlan.new(profile)
    end

    def measure_settings
      profile.fetch("measure", {})
    end

    def user(persona)
      @cache[[ :user, persona ]] ||= User.find_by!(email: DataPlan::PERSONAS.fetch(persona))
    end

    def huge_group
      @cache[:huge_group] ||= Group.find_by_full_path(DataPlan::HUGE_GROUP_PATH) ||
                              raise(ActiveRecord::RecordNotFound, "benchmark group missing")
    end

    def huge_project
      @cache[:huge_project] ||= Namespaces::ProjectNamespace.find_by_full_path(
        "#{DataPlan::HUGE_GROUP_PATH}/#{DataPlan::HUGE_PROJECT_PATH}"
      ).project
    end

    # A mid-sized project the light persona can see.
    def light_project
      @cache[:light_project] ||= policy_scope(ProjectPolicy, user(:light), Project).order(:samples_count).last
    end

    # The first group the heavy persona belongs to outside the huge group (a typical "other" group).
    def other_group
      @cache[:other_group] ||= Group.where(parent_id: nil).where.not(id: huge_group.id)
                                    .order(samples_count: :desc).first
    end

    # Project ids the samples pages of the huge group query (ProjectPolicy :group_projects).
    def group_project_ids(persona = :owner)
      memo([ :group_project_ids, persona ]) do
        policy_scope(ProjectPolicy, user(persona), Project, as: :group_projects, group: huge_group).pluck(:id)
      end
    end

    def sample_in(project, offset: 0)
      project.samples.order(:created_at).offset(offset).first
    end

    def metadata_field(index)
      plan.metadata_vocabulary.fetch(index).first
    end

    def common_metadata_value(field)
      @cache[[ :value, field ]] ||= Sample.where(project_id: huge_project.id).where("metadata ? :field", field:)
                                          .pick(Arel.sql("metadata ->> #{Sample.connection.quote(field)}"))
    end

    def policy_scope(policy, user, target, as: :default, **scope_options)
      policy.new(user:).apply_scope(target, type: :relation, name: as,
                                                    scope_options: scope_options.presence)
    end

    # Sorts the way the Ransack-backed listings do. Ransack silently drops unknown columns, which would
    # benchmark an unsorted query, so that raises instead.
    def sorted(relation, sort)
      search = relation.ransack
      search.sorts = sort
      raise ArgumentError, "#{relation.klass} cannot be sorted by #{sort}" if search.sorts.empty?

      search.result
    end

    # What Pagy runs for a paginated listing: a count and one page.
    def paginated(relation, page: 1, limit: 20)
      { "count" => count_of(relation), "page" => page_of(relation, page:, limit:) }
    end

    def page_of(relation, page: 1, limit: 20)
      relation.limit(limit).offset((page - 1) * limit)
    end

    # The COUNT Pagy issues, kept as a relation so it can be EXPLAINed; QueryRunner runs it as a value.
    def count_of(relation)
      counted = relation.unscope(:order, :limit, :offset, :includes, :preload, :eager_load)
      counted = relation.klass.unscoped.from(counted.arel.as("benchmark_count")) if counted.distinct_value
      counted.reselect(Arel.sql("COUNT(*) AS count")).extending(CountOnly)
    end

    def last_page(relation, limit: 20)
      [ (relation.except(:order, :limit, :offset).count(:all) / limit.to_f).ceil, 1 ].max
    end

    def memo(key)
      @cache.fetch(key) { @cache[key] = yield }
    end
  end
end
