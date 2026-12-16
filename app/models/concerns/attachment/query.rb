# frozen_string_literal: true

# Model to represent attachment search form
# Provides advanced search capabilities for filtering attachments
# Supports groups, conditions, operators, basic search, and pagination
class Attachment::Query < AdvancedSearchQueryForm # rubocop:disable Style/ClassAndModuleChildren
  class ResultTypeError < StandardError
  end

  allowed_sort_columns :puid, :created_at, :updated_at, :file_blob_filename, :file_blob_byte_size

  self.enum_metadata_fields = Attachment::FieldConfiguration::ENUM_METADATA_FIELDS

  attribute :attachables, default: -> { [] }
  attribute :puid_or_file_blob_filename_i_cont, :string
  attribute :groups, default: -> { [] }

  query_for Attachment
  validates_with Attachment::AdvancedSearchGroupValidator

  def search_group_class
    Attachment::SearchGroup
  end

  private

  def search_scope
    return scope if scope.present?
    return attachable_attachments_scope if attachables.any?

    super
  end

  def filtered_scope
    search_scope
  end

  def advanced_query_scope
    search_scope.merge(advanced_query_groups)
  end

  def apply_sort(scope)
    return scope unless column.present? && direction.present?

    case column
    when "file_blob_filename", "file_blob_byte_size"
      blob_column = column.delete_prefix("file_blob_")
      ordered_scope = scope.joins(:file_blob).order(ActiveStorage::Blob.arel_table[blob_column] => direction)
      ordered_scope.order(id: direction)
    else
      super
    end
  end

  # Every group's conditions start from this scope (see
  # `AdvancedSearch::Querying#group_base_scope`), so :file_blob is always
  # joined regardless of which fields a given group filters on. That keeps
  # groups structurally compatible when combined with `.or`, without needing
  # an id-subquery to reconcile groups that would otherwise have different
  # joins. Every attachment has exactly one attached file
  # (`validates :file, attached: true`), so the join never drops rows.
  def group_base_scope
    super.joins(:file_blob)
  end

  def add_condition(scope, condition)
    field_name = normalize_condition_field(condition)

    if %w[filename byte_size].include?(field_name)
      operator = AdvancedSearch::OperatorCatalog.find(condition.operator)
      return scope unless operator

      node = ActiveStorage::Blob.arel_table[field_name]
      value = normalize_condition_value(condition)

      return apply_operator(operator, scope, node, value, field_name)
    end

    super
  end

  def attachable_attachments_scope
    attachables.map { |attachable| attachments_for(attachable) }.reduce(:or)
  end

  def attachments_for(attachable)
    return attachable.combined_attachments if attachables.one? && attachable.respond_to?(:combined_attachments)
    return attachable.attachments.all if filtered_search?

    attachable.attachments.where.not(Attachment.arel_table[:metadata].contains({ direction: "reverse" }))
  end

  def normalize_condition_field(condition)
    return "puid" if condition.field == "id"

    condition.field
  end

  def default_sort
    "created_at desc"
  end

  def ransack_params
    {
      puid_or_file_blob_filename_i_cont: puid_or_file_blob_filename_i_cont
    }.compact
  end

  def filter_requested?
    puid_or_file_blob_filename_i_cont.present?
  end

  # Reverse reads should only surface when the caller explicitly asked for a broader
  # result set, whether via the quick search box or an advanced search group.
  def filtered_search?
    filter_requested? || advanced_query
  end
end
