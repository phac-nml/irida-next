# frozen_string_literal: true

# Shared advanced search functionality for SearchCondition form objects.
#
# A SearchCondition stores a single search criterion with field, operator, and value.
class AdvancedSearchCondition
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :field
  attribute :operator
  attribute :value

  def empty?
    field.blank? && operator.blank? && value_empty?
  end

  private

  # A value is empty when it is blank or, for array values (e.g. in/not_in/between),
  # when it contains no non-blank entries.
  def value_empty?
    Array.wrap(value).compact_blank.empty?
  end

  def from_value
    value&.[](0)
  end

  def to_value
    value&.[](1)
  end
end
