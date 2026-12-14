# frozen_string_literal: true

class Namespace
  module MetadataTemplateable
    extend ActiveSupport::Concern

    included do
      has_many :metadata_templates, dependent: :destroy
    end

    def metadata_templates
      MetadataTemplate.where(namespace: self)
    end

    def create_metadata_template(attributes, created_by:)
      metadata_template = metadata_templates.new(attributes.merge(created_by:, namespace: self))
      metadata_template.save
      metadata_template.record_activity(:create, created_by) if metadata_template.persisted?
      metadata_template
    end
  end
end
