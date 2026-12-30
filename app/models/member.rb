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

      if (access_level.nil? || access_level.zero?) && Flipper.enabled?(:global_groups) && namespace.public?
        return AccessLevel::GUEST
      end

      access_level.nil? ? AccessLevel::NO_ACCESS : access_level
    end

    def access_level_in_namespace_group_links(user, namespace)
      return AccessLevel::NO_ACCESS if user.nil?

      group_links = Arel::Table.new(:group_links)
      # Correlated so each link's live group and path are index lookups; a join lets the planner hash the whole
      # namespaces or routes table instead. A link whose group is gone gets a NULL path and drops out below.
      group_path = Group.where(Namespace.arel_table[:id].eq(NamespaceGroupLink.arel_table[:group_id]))
                        .joins(:route).select(Route.arel_table[:path])

      # Each link grants at most the user's level in the linked group (from a membership on that group or an
      # ancestor) and the best link wins: MAX(LEAST(link level, membership level)) over all such pairs.
      Member
        .with(
          # Unexpired links on the namespace or its ancestors, paired with each linked group's live route path.
          group_links: NamespaceGroupLink.for_namespace_and_ancestors(namespace).not_expired
                                         .select(:group_access_level, Arel::Nodes::As.new(group_path.arel,
                                                                                          Arel.sql("group_path")))
        )
        .not_expired.where(user:)
        .joins(namespace: :route)
        .joins(Route.arel_table.join(group_links)
                                .on(Namespace.self_and_ancestor_paths_of(Route.arel_table, group_links[:group_path]))
                                .join_sources)
        .maximum(Arel::Nodes::NamedFunction.new(
                   "LEAST", [ group_links[:group_access_level], arel_table[:access_level] ]
                 )) || AccessLevel::NO_ACCESS
    end

    def user_emails(namespace, locale)
      user_memberships = Member.for_namespace_and_ancestors(namespace).not_expired
      users = User.human_users.where(id: user_memberships.select(:user_id), locale:).distinct
      users.order(:email).pluck(:email)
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
      manager_emails = managers.order(:email).pluck(:email)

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

    def create_member(current_user, namespace, params, email_notification = false) # rubocop:disable Metrics/ParameterLists, Style/OptionalBooleanParameter, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength
      member = new(params.merge(created_by: current_user, namespace:))

      if namespace.owner != current_user &&
         Member.effective_access_level(namespace, current_user) == Member::AccessLevel::MAINTAINER &&
         (member.access_level > Member::AccessLevel::MAINTAINER)
        member.errors.add(:base, I18n.t("services.members.create.role_not_allowed",
                                        namespace_name: namespace.name,
                                        namespace_type: namespace.class.model_name.human))
        return member
      end

      if member.user&.project_bot?
        namespace_bot = NamespaceBot.find_by(user: member.user)
        if namespace_bot.namespace != member.namespace
          member.errors.add(:base, I18n.t("services.members.create.bot_namespace_mismatch"))
          return member
        end
      end

      has_previous_access = if member.valid?
                              Member.effective_access_level(namespace, member.user) > Member::AccessLevel::NO_ACCESS
      end

      if member.save
        MemberMailer.access_granted_user_email(member, namespace).deliver_later if email_notification && !has_previous_access

        unless member.user == current_user
          namespace_key = if member.namespace.group_namespace?
                            "group"
          else
                            "namespaces_project_namespace"
          end
          member.namespace.create_activity key: "#{namespace_key}.member.create", owner: current_user,
                                           parameters: {
                                             member_email: member.user.email,
                                             action: "member_create"
                                           }
        end
      end

      member
    end

    def destroy_member(member, namespace, current_user) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity, Metrics/CyclomaticComplexity
      if current_user != member.user
        unless (Member.effective_access_level(namespace, current_user) == Member::AccessLevel::OWNER) ||
               (Member.effective_access_level(namespace, current_user) == Member::AccessLevel::MAINTAINER &&
                                                                 (member.access_level <= Member::AccessLevel::MAINTAINER))
          member.errors.add(:base, I18n.t("services.members.destroy.role_not_allowed"))
          return member
        end
      end

      member.destroy

      if member.deleted?
        send_destroy_emails(member, namespace)
        create_destroy_activities(member, namespace, current_user)
      end

      member
    end

    def update_member(member, namespace, current_user, params) # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
      if current_user == member.user
        member.errors.add(:base, I18n.t("services.members.update.cannot_update_self",
                                        namespace_type: namespace.class.model_name.human))
        return false
      end

      if Member.effective_access_level(namespace, current_user) == Member::AccessLevel::MAINTAINER &&
         (params[:access_level].to_i > Member::AccessLevel::MAINTAINER)
        member.errors.add(:base, I18n.t("services.members.update.role_not_allowed"))
        return false
      end

      updated = member.update(params)

      if updated
        UpdateMembershipsJob.perform_later(member.id)

        namespace_key = if member.namespace.group_namespace?
                          "group"
        else
                          "namespaces_project_namespace"
        end
        member.namespace.create_activity key: "#{namespace_key}.member.update", owner: current_user, parameters: {
          member_email: member.user.email,
          action: "member_update"
        }
      end

      updated
    end

    private

    def send_destroy_emails(member, namespace)
      return if Member.effective_access_level(namespace,
                                              member.user) > Member::AccessLevel::NO_ACCESS

      MemberMailer.access_revoked_user_email(member, namespace).deliver_later
    end

    def create_destroy_activities(member, namespace, current_user) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
      namespace_key = if member.namespace.group_namespace?
                        "group"
      else
                        "namespaces_project_namespace"
      end

      if current_user == member.user
        member.namespace.create_activity key: "#{namespace_key}.member.destroy_self", owner: current_user, parameters: {
          member_email: member.user.email,
          action: "member_destroy"
        }
      else
        member.namespace.create_activity key: "#{namespace_key}.member.destroy", owner: current_user, parameters: {
          member_email: member.user.email,
          action: "member_destroy"
        }
      end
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
