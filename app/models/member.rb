# frozen_string_literal: true

# entity class for Member
class Member < ApplicationRecord # rubocop:disable Metrics/ClassLength
  include TrackActivity

  has_logidze
  acts_as_paranoid

  belongs_to :user
  belongs_to :namespace, autosave: true
  belongs_to :created_by, class_name: "User"

  belongs_to :group, optional: true, foreign_key: :namespace_id # rubocop:disable Rails/InverseOf
  belongs_to :project_namespace, optional: true, foreign_key: :namespace_id, class_name: "Namespaces::ProjectNamespace" # rubocop:disable Rails/InverseOf

  validates :access_level, presence: true
  validates :access_level, inclusion: { in: proc { AccessLevel.all_values_with_owner } }
  validates :user_id, uniqueness: { scope: :namespace_id }

  validate :validate_namespace
  validate :higher_access_level_than_group

  validates :expires_at, on: %i[create update], date: { allow_empty: true, greater_than: lambda {
    Time.zone.today
  }, less_than: -> { Time.zone.local(9999, 12, 31, 0, 0, 0) } },
                         if: lambda {
                           new_record? || expires_at_before_type_cast.present?
                         }

  before_destroy :last_namespace_owner_member, unless: :destroyed_by_association

  delegate :project, to: :project_namespace

  scope :for_namespace_and_ancestors, lambda { |namespace = nil|
                                        where(namespace:).or(where(namespace: namespace.parent&.self_and_ancestors))
                                      }

  scope :not_expired, lambda {
    where(arel_table[:expires_at].eq(nil).or(arel_table[:expires_at].gt(Time.zone.now.beginning_of_day)))
  }

  scope :without_automation_bots, lambda {
                                    joins(:user).where.not(
                                      user: { user_type: User.user_types[:project_automation_bot] }
                                    )
                                  }

  class << self
    def access_levels(member)
      case member.access_level
      when AccessLevel::OWNER
        AccessLevel.access_level_options_owner
      when AccessLevel::MAINTAINER
        AccessLevel.access_level_options
      else
        {}
      end
    end

    def effective_access_level(namespace, user, include_group_links = true) # rubocop:disable Metrics/CyclomaticComplexity,Style/OptionalBooleanParameter,Metrics/PerceivedComplexity,Metrics/AbcSize
      return AccessLevel::OWNER if namespace.parent&.user_namespace? && namespace.parent.owner == user

      access_level = Member.for_namespace_and_ancestors(namespace).not_expired
                           .where(user:).order(access_level: :desc).select(:access_level).first&.access_level

      access_level = access_level_in_namespace_group_links(user, namespace) if include_group_links && access_level.nil?

      if (access_level.zero? || access_level.nil?) && Flipper.enabled?(:global_groups) && namespace.public?
        return AccessLevel::GUEST
      end

      access_level.nil? ? AccessLevel::NO_ACCESS : access_level
    end

    def access_level_in_namespace_group_links(user, namespace)
      return AccessLevel::NO_ACCESS if user.nil?

      # Each link grants at most the user's level in the linked group (from a membership on that group or an
      # ancestor) and the best link wins: MAX(LEAST(link level, membership level)) over all such pairs.
      NamespaceGroupLink.for_namespace_and_ancestors(namespace).not_expired
                        .joins(group_link_memberships_join(user))
                        .maximum(Arel::Nodes::NamedFunction.new(
                                   "LEAST", [ NamespaceGroupLink.arel_table[:group_access_level],
                                              Arel::Table.new(:user_members)[:access_level] ]
                                 )) || AccessLevel::NO_ACCESS
    end

    def user_emails(namespace, locale)
      user_memberships = Member.for_namespace_and_ancestors(namespace).not_expired
      users = User.human_users.where(id: user_memberships.select(:user_id), locale:).distinct
      users.pluck(:email)
    end

    def manager_emails(namespace, locale, access_level = Member::AccessLevel.manageable, member = nil) # rubocop:disable Metrics/AbcSize
      manager_memberships = Member.for_namespace_and_ancestors(namespace).not_expired
                                  .where(access_level:)
      managers = if member
                   User.human_users.where(id: manager_memberships.select(:user_id), locale:)
                       .and(User.where.not(id: member.user.id)).distinct
      else
                   User.human_users.where(id: manager_memberships.select(:user_id), locale:).distinct
      end
      manager_emails = managers.pluck(:email)

      if namespace.parent&.user_namespace? && (namespace.parent&.owner&.locale == locale.to_s)
        manager_emails << namespace.parent.owner.email
      end

      manager_emails
    end

    def ransackable_attributes(_auth_object = nil)
      %w[access_level created_at expires_at]
    end

    def ransackable_associations(_auth_object = nil)
      %w[user namespace group]
    end

    def icon
      :users_four
    end

    def with_access_level(access_level)
      raise ArgumentError, "access_level must be provided" if access_level.nil?

      where(access_level: access_level)
    end

    private

    # Joins each group link to the user's highest unexpired membership on the link's group or any of its
    # ancestors, exposed as user_members.access_level; links the user can't reach through a membership drop out.
    # Its LIMIT stops the planner from flattening the LATERAL subquery, so it runs per link, driven by the link's
    # group, and every step is an index lookup: the group's route by source_id, its self-and-ancestor paths by the
    # unique path index, then the user's membership on each. Cost grows with links times hierarchy depth, not with
    # the user's memberships or the size of routes.
    def group_link_memberships_join(user)
      links = NamespaceGroupLink.arel_table
      user_members = Arel::Nodes::Lateral.new(highest_link_group_membership(user).arel).as("user_members")

      links.join(user_members).on(Arel::Nodes::SqlLiteral.new("TRUE")).join_sources
    end

    def highest_link_group_membership(user) # rubocop:disable Metrics/AbcSize
      members = Member.arel_table
      group_routes = Arel::Table.new(Route.table_name, as: "link_group_routes")
      member_routes = Arel::Table.new(Route.table_name, as: "member_routes")
      link_group_paths = Arel::Nodes::NamedFunction.new("ANY", [ self_and_ancestor_paths(group_routes[:path]) ])

      route_joins = members.join(group_routes).on(
        group_routes[:source_id].eq(NamespaceGroupLink.arel_table[:group_id])
          .and(group_routes[:source_type].eq(Namespace.sti_name))
          .and(group_routes[:deleted_at].eq(nil))
      ).join(member_routes).on(
        member_routes[:source_id].eq(members[:namespace_id])
          .and(member_routes[:source_type].eq(Namespace.sti_name))
          .and(member_routes[:deleted_at].eq(nil))
          .and(member_routes[:path].eq(link_group_paths))
      ).join_sources

      Member.not_expired.where(user:).joins(route_joins).order(access_level: :desc).limit(1).select(:access_level)
    end

    # ARRAY of the given route path and its ancestors' paths ('a/b/c' => {a,a/b,a/b/c}): path segments with 0..n-1
    # trailing segments trimmed. Matched by equality, these are served by the unique index on routes.path, and only
    # whole segments match, so a route sharing a mere prefix (abc vs abc-def) is never an ancestor.
    def self_and_ancestor_paths(path)
      segments = Arel::Nodes::NamedFunction.new("string_to_array", [ path, Arel::Nodes::Quoted.new("/") ])
      trimmed = Arel::Table.new(:trimmed)
      trim_counts = Arel::Nodes::NamedFunction.new(
        "generate_series", [ Arel::Nodes::Quoted.new(0),
                             Arel::Nodes::NamedFunction.new("cardinality", [ segments ]) - 1 ]
      ).as(trimmed.name)
      ancestor_path = Arel::Nodes::NamedFunction.new(
        "array_to_string", [ Arel::Nodes::NamedFunction.new("trim_array", [ segments, trimmed[trimmed.name] ]),
                             Arel::Nodes::Quoted.new("/") ]
      )

      Arel::Nodes::NamedFunction.new("ARRAY", [ Arel::SelectManager.new(trim_counts).project(ancestor_path).ast ])
    end
  end

  def validate_namespace
    # Only Groups and Projects should have members
    return if %w[Group Project].include?(namespace.type)

    errors.add(namespace.type, "namespace cannot have members")
  end

  def higher_access_level_than_group
    return unless highest_group_member && access_level.present? && highest_group_member.access_level > access_level

    errors.add(:access_level, I18n.t("activerecord.errors.models.member.attributes.access_level.invalid",
                                     user: user.email,
                                     access_level: AccessLevel.human_access(highest_group_member.access_level),
                                     group_name: highest_group_member.group.name))
  end

  # Find the user's group member with a highest access level
  def highest_group_member
    if namespace.project_namespace?
      Member.where(namespace_id: namespace.parent.self_and_ancestor_ids, user_id:).order(:access_level).last
    else
      Member.where(namespace_id: namespace.ancestor_ids, user_id:).order(:access_level).last
    end
  end

  # Method to ensure we don't leave a group or project without an owner
  def last_namespace_owner_member # rubocop:disable Metrics/AbcSize,Metrics/CyclomaticComplexity,Metrics/PerceivedComplexity
    return if destroyed_by_association || namespace.nil?
    return if access_level != Member::AccessLevel::OWNER
    return if namespace.parent&.user_namespace?
    return if Member.where(namespace:, access_level: Member::AccessLevel::OWNER).many?
    return if Member.where(namespace: namespace.parent&.self_and_ancestor_ids,
                           access_level: Member::AccessLevel::OWNER).any?

    errors.add(:base,
               I18n.t("activerecord.errors.models.member.destroy.last_member",
                      namespace_type: namespace.class.model_name.human))
    throw :abort
  end

  # Method to update descendant membership access levels so they aren't less than the parent group
  def update_descendant_memberships
    return unless namespace.group_namespace?

    descendants_membership = Member.where(user_id:,
                                          namespace: Namespace.where(id: namespace_id).self_and_descendants)

    descendants_membership.each do |descendant_member|
      descendant_member.update(access_level:) if descendant_member.access_level < access_level
    end
  end

  # class for member access levels
  class AccessLevel
    NO_ACCESS      = 0  # Access is disabled
    GUEST          = 10 # Read Only access
    UPLOADER       = 20 # Allows access to the api for the uploader
    ANALYST        = 30 # Can modify data in project but cannot add members
    MAINTAINER     = 40 # Can grant access to other users upto their level
    OWNER          = 50 # Full control

    class << self
      def all_values_with_owner
        access_level_options_owner.values
      end

      def access_level_options
        {
          I18n.t("activerecord.models.member.access_level.guest") => GUEST,
          I18n.t("activerecord.models.member.access_level.uploader") => UPLOADER,
          I18n.t("activerecord.models.member.access_level.analyst") => ANALYST,
          I18n.t("activerecord.models.member.access_level.maintainer") => MAINTAINER
        }
      end

      def access_level_options_owner
        access_level_options.merge(
          I18n.t("activerecord.models.member.access_level.owner") => OWNER
        )
      end

      def access_level_options_for_user(namespace, user)
        effective_access_level = Member.effective_access_level(namespace, user)

        if effective_access_level < MAINTAINER
          {}
        elsif effective_access_level == MAINTAINER
          access_level_options
        else
          access_level_options_owner
        end
      end

      # Method to return the human readable access level (passed in as a numeric value)
      def human_access(access_level)
        access_level_options_owner.key(access_level).to_s
      end

      def manageable
        [ MAINTAINER, OWNER ]
      end

      def accessible
        [ GUEST, UPLOADER, ANALYST, MAINTAINER, OWNER ]
      end
    end
  end
end
