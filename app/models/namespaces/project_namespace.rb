# frozen_string_literal: true

module Namespaces
  # Namespace for Projects
  class ProjectNamespace < Namespace
    include History
    include Archivable

    has_one :project, -> { with_deleted }, inverse_of: :namespace, foreign_key: :namespace_id, dependent: :destroy
    has_many :project_members, foreign_key: :namespace_id, inverse_of: :project_namespace,
                               class_name: "Member", dependent: :destroy

    has_many :users, through: :project_members

    has_many :namespace_bots, foreign_key: :namespace_id, inverse_of: :namespace,
                              class_name: "NamespaceBot", dependent: :destroy

    has_many :bots, through: :namespace_bots, source: :user

    has_many :namespace_group_links, inverse_of: :namespace, foreign_key: :namespace_id, dependent: :destroy

    has_many :shared_with_group_links, # rubocop:disable Rails/InverseOf
             lambda {
               where(namespace_type: Namespaces::ProjectNamespace.sti_name)
             },
             foreign_key: :namespace_id, class_name: "NamespaceGroupLink",
             dependent: :destroy do
      def of_ancestors
        ns = proxy_association.owner

        NamespaceGroupLink.where(namespace_id: ns.parent.self_and_ancestor_ids)
      end

      def of_ancestors_and_self
        ns = proxy_association.owner

        source_ids = [ ns.id ] + ns.parent.self_and_ancestor_ids

        NamespaceGroupLink.where(namespace_id: source_ids)
      end
    end

    has_many :shared_with_groups, through: :shared_with_group_links, source: :group

    has_many :automated_workflow_executions, foreign_key: :namespace_id, inverse_of: :project_namespace,
                                             class_name: "AutomatedWorkflowExecution", dependent: :destroy

    delegate :samples_count, to: :project

    validate :validate_public_namespace_type, if: -> { public_changed? }

    def self.sti_name
      "Project"
    end

    def update_metadata_summary_by_update_service(deleted_metadata, added_metadata, by_one)
      namespaces_to_update = self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])
      unless deleted_metadata.empty?
        Namespace.subtract_from_metadata_summary_count(namespaces_to_update, deleted_metadata,
                                                       by_one)
      end
      Namespace.add_to_metadata_summary_count(namespaces_to_update, added_metadata, by_one) unless added_metadata.empty?
    end

    def update_metadata_summary_by_sample_deletion(sample)
      return if sample.metadata.empty?

      namespaces_to_update = self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])
      Namespace.subtract_from_metadata_summary_count(namespaces_to_update, sample.metadata, true)
    end

    def update_metadata_summary_by_sample_addition(sample)
      return if sample.metadata.empty?

      namespaces_to_update = self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])
      Namespace.add_to_metadata_summary_count(namespaces_to_update, sample.metadata, true)
    end

    def update_metadata_summary_by_sample_transfer(metadata_payload, old_namespaces, new_namespaces)
      Namespace.subtract_from_metadata_summary_count(old_namespaces, metadata_payload, false)
      Namespace.add_to_metadata_summary_count(new_namespaces, metadata_payload, false)
    end

    def self.model_prefix
      "PRJ"
    end

    def automation_bot
      users.find_by(user_type: User.user_types[:project_automation_bot])
    end

    def retrieve_project_activity
      PublicActivity::Activity.where(
        trackable_id: id,
        trackable_type: "Namespace"
      ).order(created_at: :desc)
    end

    def validate_public_namespace_type
      return true if parent.group_namespace? && parent.public?
      return true if (parent.user_namespace? || parent.group_namespace?) && !public?

      errors.add(:public, :invalid)
    end
  end
end
