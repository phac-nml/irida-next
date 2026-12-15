# frozen_string_literal: true

# entity class for NamespaceBot
class NamespaceBot < ApplicationRecord
  has_logidze
  acts_as_paranoid

  belongs_to :user, class_name: "User", dependent: :destroy
  belongs_to :namespace, class_name: "Namespace"

  validates :user_id, uniqueness: { scope: [ :namespace_id ] }

  validate :validate_bot_user_type

  accepts_nested_attributes_for :user

  def self.icon
    :robot
  end

  def self.create_namespace_bot(namespace:, bot_type:, attributes:, created_by:) # rubocop:disable Metrics/AbcSize
    current_count = namespace.namespace_bots.with_deleted.count

    is_automation_bot = HasUserType::AUTOMATION_BOT_USER_TYPES.include?(bot_type)
    bot_text = is_automation_bot ? "automation_bot" : "bot_#{format('%03d', current_count + 1)}"

    attributes = attributes.deep_dup
    attributes[:namespace] = namespace
    attributes[:user_attributes] ||= {}
    attributes[:user_attributes].merge!({
                                           email: "#{namespace.puid}_#{bot_text}@iridanext.com",
                                           user_type: bot_type,
                                           first_name: namespace.puid,
                                           last_name: "Bot #{format('%03d', current_count + 1)}"
                                         })
    attributes[:user_attributes][:members_attributes] ||= {}
    attributes[:user_attributes][:members_attributes][:'0'] ||= {}
    attributes[:user_attributes][:members_attributes][:'0'].merge!({ created_by:, namespace: })

    create(attributes)
  end

  def remove_namespace_bot
    destroy
  end

  def validate_bot_user_type
    return unless user.human?

    errors.add(:base, "Human user cannot be set as a bot user for a namespace")
  end

  def membership
    user.members.find_by(namespace:)
  end
end
