# frozen_string_literal: true

class Namespace
  # Details shown on every namespace row in listings (access level, subgroup/project/sample counts).
  # `preload_row_details` batch-loads them for a page of namespaces so each row doesn't issue its own queries;
  # without preloading, the readers fall back to per-record queries.
  module RowDetails
    extend ActiveSupport::Concern

    class_methods do
      def preload_row_details(namespaces, user)
        namespaces = namespaces.to_a
        return namespaces if namespaces.empty?

        access_levels = Member.effective_access_levels(namespaces, user)
        groups = namespaces.select(&:group_namespace?)
        child_counts = if groups.any?
                         Namespace.where(parent_id: groups.map(&:id),
                                         type: [ Group.sti_name, Namespaces::ProjectNamespace.sti_name ])
                                  .group(:parent_id, :type).count
        else
                         {}
        end
        samples_counts = Group.aggregated_samples_counts(groups)
        project_namespaces = namespaces.select(&:project_namespace?)
        ActiveRecord::Associations::Preloader.new(records: project_namespaces, associations: :project).call

        namespaces.each do |namespace|
          namespace.preload_effective_access_level(user, access_levels[namespace.id])
          next unless namespace.group_namespace?

          namespace.preload_counts(
            subgroups: child_counts.fetch([ namespace.id, Group.sti_name ], 0),
            project_namespaces: child_counts.fetch([ namespace.id, Namespaces::ProjectNamespace.sti_name ], 0),
            aggregated_samples: samples_counts[namespace.id]
          )
        end
      end
    end

    def effective_access_level_for(user)
      @effective_access_levels ||= {}
      return @effective_access_levels[user&.id] if @effective_access_levels.key?(user&.id)

      @effective_access_levels[user&.id] = Member.effective_access_level(self, user)
    end

    def preload_effective_access_level(user, access_level)
      (@effective_access_levels ||= {})[user&.id] = access_level
    end

    def preload_counts(subgroups:, project_namespaces:, aggregated_samples:)
      @subgroups_count = subgroups
      @project_namespaces_count = project_namespaces
      @preloaded_aggregated_samples_count = aggregated_samples
    end

    def subgroups_count
      @subgroups_count ||= children.count
    end

    def project_namespaces_count
      @project_namespaces_count ||= Namespaces::ProjectNamespace.where(parent_id: id).count
    end

    def child_namespaces?
      group_namespace? && (subgroups_count.positive? || project_namespaces_count.positive?)
    end

    def reload(...)
      @effective_access_levels = @subgroups_count = @project_namespaces_count = nil
      @preloaded_aggregated_samples_count = nil
      super
    end
  end
end
