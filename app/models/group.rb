# frozen_string_literal: true

# Namespace for Groups
class Group < Namespace
  include History

  has_many :group_members, foreign_key: :namespace_id, inverse_of: :group,
                           class_name: "Member", dependent: :destroy
  has_many :project_namespaces, foreign_key: :parent_id, inverse_of: :parent,
                                class_name: "Namespaces::ProjectNamespace", dependent: :destroy
  has_many :users, through: :group_members

  has_many :namespace_bots, foreign_key: :namespace_id, inverse_of: :namespace,
                            class_name: "NamespaceBot", dependent: :destroy

  has_many :bots, through: :namespace_bots, source: :user

  has_many :shared_group_links, # rubocop:disable Rails/InverseOf
           lambda {
             where(namespace_type: Group.sti_name)
           },
           foreign_key: :group_id, class_name: "NamespaceGroupLink", dependent: :destroy
  has_many :shared_project_namespace_links, # rubocop:disable Rails/InverseOf
           lambda {
             where(namespace_type: Namespaces::ProjectNamespace.sti_name)
           },
           foreign_key: :group_id, class_name: "NamespaceGroupLink", dependent: :destroy

  has_many :shared_namespace_links, class_name: "NamespaceGroupLink", dependent: :destroy

  has_many :shared_with_group_links, # rubocop:disable Rails/InverseOf
           lambda {
             where(namespace_type: Group.sti_name)
           },
           foreign_key: :namespace_id, class_name: "NamespaceGroupLink",
           dependent: :destroy do
    def of_ancestors
      group = proxy_association.owner

      return NamespaceGroupLink.none unless group.has_parent?

      NamespaceGroupLink.where(namespace_id: group.ancestor_ids)
    end

    def of_ancestors_and_self
      group = proxy_association.owner

      source_ids = group.self_and_ancestor_ids

      NamespaceGroupLink.where(namespace_id: source_ids)
    end
  end

  has_many :shared_groups, through: :shared_group_links, source: :namespace
  has_many :shared_project_namespaces, through: :shared_project_namespace_links,
                                       class_name: "Namespaces::ProjectNamespace", source: :namespace
  has_many :shared_namespaces, through: :shared_namespace_links, source: :namespace
  has_many :active_shared_namespaces, -> { not_expired }, through: :shared_namespace_links, source: :namespace
  has_many :shared_projects, through: :shared_project_namespaces, class_name: "Project", source: :project
  has_many :shared_with_groups, through: :shared_with_group_links, source: :group

  validate :validate_public_namespace_type, if: -> { public_changed? || parent_id_changed? }

  def self.sti_name
    "Group"
  end

  def self.model_prefix
    "GRP"
  end

  def self.icon
    :squares_four
  end

  # Batched equivalent of `aggregated_samples_count` for a page of groups: `{ group_id => count }`.
  # Runs `accessible_shared_projects_for` once per group through a LATERAL join, so the page is one query
  # whose size doesn't grow with the number of groups.
  def self.aggregated_samples_counts(groups)
    return {} if groups.empty?

    page_groups = Namespace.arel_table.alias("page_groups")
    shared_projects = accessible_shared_projects_for(
      Namespace.unscoped.where(Namespace.arel_table[:id].eq(page_groups[:id]))
    ).select(:samples_count)
    shared_counts = Namespace.unscoped.from(page_groups)
                             .joins("CROSS JOIN LATERAL (#{shared_projects.to_sql}) shared_projects")
                             .where(page_groups[:id].in(groups.map(&:id)))
                             .group(page_groups[:id]).sum("shared_projects.samples_count")

    groups.to_h do |group|
      [ group.id, aggregated_samples_count(group.samples_count, shared_counts.fetch(group.id, 0)) ]
    end
  end

  # Projects shared (via active group links) into the subtree of the groups in `group_scope`
  # that don't already live in that subtree.
  def self.accessible_shared_projects_for(group_scope)
    project_type = Namespaces::ProjectNamespace.sti_name
    subtree = group_scope.self_and_descendants
    links = NamespaceGroupLink.not_expired.with_access.where(group_id: subtree.where(type: sti_name).select(:id))
    shared_namespaces = Namespace.where(id: links.select(:namespace_id)).self_and_descendants
                                 .where(type: project_type)
                                 .where.not(id: subtree.where(type: project_type).select(:id))

    Project.where(namespace_id: shared_namespaces.select(:id))
  end

  def self.aggregated_samples_count(samples_count, shared_samples_count)
    samples_count + shared_samples_count
  end

  def metadata_fields
    metadata_fields = metadata_summary.keys

    # add metadata fields from shared namespaces
    metadata_fields.concat(
      Namespace
      .where(
        id: NamespaceGroupLink
            .not_expired
            .with_access
            .where(
              group_id: self_and_descendant_ids
            ).select(:namespace_id)
      ).pluck(:metadata_summary).map(&:keys).reduce(:+) || []
    )

    metadata_fields.sort.uniq
  end

  def aggregated_samples_count
    return @preloaded_aggregated_samples_count if @preloaded_aggregated_samples_count

    self.class.aggregated_samples_count(samples_count, accessible_shared_projects.sum(:samples_count))
  end

  def accessible_shared_projects
    self.class.accessible_shared_projects_for(Namespace.where(id:))
  end

  def retrieve_group_activity
    PublicActivity::Activity.where(
      trackable_id: id,
      trackable_type: "Namespace"
    ).order(created_at: :desc)
  end

  def has_samples? # rubocop:disable Naming/PredicatePrefix
    samples_count.positive? || aggregated_samples_count.positive?
  end

  def validate_public_namespace_type
    return true if parent.nil?
    return true if parent.public == public

    errors.add(:public, :invalid)
  end
end
