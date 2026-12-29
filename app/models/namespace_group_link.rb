# frozen_string_literal: true

# entity class for NamespaceGroupLink
class NamespaceGroupLink < ApplicationRecord
  include TrackActivity

  has_logidze
  acts_as_paranoid

  before_validation :set_namespace_type

  belongs_to :group, class_name: "Group"
  belongs_to :namespace, class_name: "Namespace"

  validates :group_id, uniqueness: { scope: [ :namespace_id ] }

  validates :group_id, comparison: { other_than: :namespace_id }

  validate :group_not_an_ancestor_of_namespace

  validates :group_access_level, inclusion: { in: Member::AccessLevel.all_values_with_owner },
                                 presence: true

  validates :namespace_type,
            inclusion: {
              in: [ Group.sti_name, Namespaces::ProjectNamespace.sti_name ]
            }

  validates :expires_at, on: %i[create update], date: { allow_empty: true, greater_than: lambda {
    Time.zone.today
  }, less_than: -> { Time.zone.local(9999, 12, 31, 0, 0, 0) } },
                         if: lambda {
                           new_record? || expires_at_before_type_cast.present?
                         }

  after_destroy :send_access_revoked_emails, unless: :destroyed_by_association
  after_save :send_access_granted_emails, if: :previously_new_record?

  scope :not_expired, lambda {
    where(arel_table[:expires_at].eq(nil).or(arel_table[:expires_at].gt(Time.zone.now.beginning_of_day)))
  }
  scope :with_access, -> { where.not(group_access_level: Member::AccessLevel::NO_ACCESS) }
  scope :for_namespace_and_ancestors, lambda { |namespace = nil|
                                        where(namespace:).or(where(namespace: namespace.parent&.self_and_ancestors))
                                      }

  def self.ransackable_attributes(_auth_object = nil)
    %w[updated_at group_access_level expires_at]
  end

  def self.ransackable_associations(_auth_object = nil)
    %w[group namespace]
  end

  def self.with_group_access_level(access_level)
    raise ArgumentError, "access_level must be provided" if access_level.nil?

    where(group_access_level: access_level)
  end

  def send_access_revoked_emails
    I18n.available_locales.each do |locale|
      user_emails = Member.user_emails(group, locale)
      unless user_emails.empty?
        GroupLinkMailer.access_revoked_user_email(user_emails, group, namespace, locale).deliver_later
      end

      manager_emails = Member.manager_emails(namespace, locale, Member::AccessLevel::OWNER)
      next if manager_emails.empty?

      GroupLinkMailer.access_revoked_manager_email(manager_emails, group, namespace, locale).deliver_later
    end
  end

  def send_access_granted_emails
    I18n.available_locales.each do |locale|
      user_emails = Member.user_emails(group, locale)
      unless user_emails.empty?
        GroupLinkMailer.access_granted_user_email(user_emails, group, namespace, locale).deliver_later
      end

      manager_emails = Member.manager_emails(namespace, locale, Member::AccessLevel::OWNER)
      next if manager_emails.empty?

      GroupLinkMailer.access_granted_manager_email(manager_emails, group, namespace, locale).deliver_later
    end
  end

  private

  def set_namespace_type
    return unless namespace

    self.namespace_type = namespace.type
  end

  # Prevents sharing a namespace with one of its own ancestor groups, since access would
  # already be inherited through the namespace hierarchy and the link would be redundant.
  def group_not_an_ancestor_of_namespace
    return if namespace.blank? || group_id.blank?
    return if group_id == namespace_id

    return unless namespace.group_ancestor_ids.include?(group_id)

    errors.add(:group_id, :ancestor, group_id:)
  end
end
