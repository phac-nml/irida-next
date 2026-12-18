# frozen_string_literal: true

module Irida
  module Querying
    # Registry of value operators and the Arel predicate each one builds.
    #
    # Operator keys and semantics are ported from `AdvancedSearch::OperatorCatalog`
    # (the operator set behind `Sample::Query`/`Attachment::Query`/
    # `WorkflowExecution::Query`), so this engine stays wire-compatible with the
    # existing GraphQL operator enum (`Types::SampleAdvancedSearchConditionOperatorInputType`)
    # and reuses the same `field` / `operator` / `value` leaf shape already used
    # there.
    #
    # Standard (non-JSON) fields keep one flat operator per semantic (e.g.
    # one "=" rather than separate "=" / "date_equals"), because each `Field`
    # already declares its own `type` (:string/:numeric/:date), so dispatch on
    # type happens internally here. JSON fields can't do that: a JSONB value
    # has no fixed column type, so the field declaration alone can't say
    # whether a given value should be compared as text, a number, or a date --
    # only the *operator* the caller picks can say that. That's why the
    # catalog (and this port) keeps distinct `text_*`/`numeric_*`/`date_*`
    # operators for JSON fields specifically, each with its own regex-guarded
    # CAST, while every other field type uses the flat form.
    module Operators # rubocop:disable Metrics/ModuleLength
      UnknownOperatorError = Class.new(ArgumentError)
      InvalidValueError = Class.new(ArgumentError)

      # Regexes JSON values are checked against before casting, so a JSON
      # field holding mixed/unexpected values never raises a SQL cast error
      # -- it's simply treated as "not a match" (mirrors
      # `AdvancedSearch::MetadataComparison::METADATA_REGEX`).
      JSON_REGEX = {
        date: '^\d{4}(-\d{2}){0,2}$',
        date_between: '^\d{4}-\d{2}-\d{2}$',
        numeric: '^-?\d+(\.\d+)?$'
      }.freeze

      EXISTENCE_OPERATORS = %w[exists not_exists].freeze
      STRING_OPERATORS = (%w[= != contains not_contains in not_in starts_with ends_with between] +
                          EXISTENCE_OPERATORS).freeze
      # Date/numeric standard fields exclude pattern/set operators, mirroring
      # `AdvancedSearch::Operator#standard_date_disallowed`.
      DATE_OPERATORS = (%w[= != <= >= between] + EXISTENCE_OPERATORS).freeze
      NUMERIC_OPERATORS = (DATE_OPERATORS + %w[in not_in]).freeze

      JSON_TEXT_OPERATORS = %w[text_equals text_not_equals text_contains text_not_contains text_in text_not_in
                               text_starts_with text_ends_with text_between].freeze
      JSON_NUMERIC_OPERATORS = %w[numeric_equals numeric_not_equals numeric_less_than_equals
                                  numeric_greater_than_equals numeric_exists numeric_not_exists
                                  numeric_between].freeze
      JSON_DATE_OPERATORS = %w[date_equals date_not_equals date_less_than_equals date_greater_than_equals
                               date_exists date_not_exists date_between].freeze
      JSON_OPERATORS = (EXISTENCE_OPERATORS + JSON_TEXT_OPERATORS + JSON_NUMERIC_OPERATORS +
                        JSON_DATE_OPERATORS).freeze

      ALLOWED_FOR_TYPE = {
        string: STRING_OPERATORS,
        numeric: NUMERIC_OPERATORS,
        date: DATE_OPERATORS,
        json: JSON_OPERATORS
      }.freeze

      def self.allowed?(type, operator)
        ALLOWED_FOR_TYPE.fetch(type, STRING_OPERATORS).include?(operator)
      end

      def self.build(name, field:, node:, value:)
        handler = HANDLERS.fetch(name) { raise UnknownOperatorError, "Unknown query operator: #{name.inspect}" }
        handler.call(field, node, value)
      end

      # --- standard (non-JSON) operators -----------------------------------

      def self.equals(field, node, value)
        return node.eq(value) unless field.type == :date

        start = date_start(value)
        node.gteq(start).and(node.lt(start + 1.day))
      end

      def self.not_equals(field, node, value)
        return node.not_eq(value) unless field.type == :date

        start = date_start(value)
        node.lt(start).or(node.gteq(start + 1.day))
      end

      # Inclusive of the whole end day for date fields: value <= end-of-day,
      # expressed as < start of next day.
      def self.less_than_or_equal(field, node, value)
        return node.lteq(value) unless field.type == :date

        node.lt(date_start(value) + 1.day)
      end

      def self.greater_than_or_equal(field, node, value)
        return node.gteq(value) unless field.type == :date

        node.gteq(date_start(value))
      end

      def self.between(field, node, value)
        bounds = two_element_bounds(value)

        case field.type
        when :numeric
          bounds.each { |bound| validate_numeric_value!(bound) }
          cast(node, "DOUBLE PRECISION").between(bounds[0].to_f..bounds[1].to_f)
        when :date
          bounds.each { |bound| validate_date_value!(bound) }
          Arel::Nodes::NamedFunction.new("DATE", [ node ]).between(bounds[0]..bounds[1])
        else text_between(node, bounds)
        end
      end

      # --- JSON text operators ----------------------------------------------
      # JSON values have no declared enum-ness at the SQL level, so
      # `field.enum` (set via `searchable_attribute enum: true`) drives
      # whether "equals" is a case-insensitive exact match (a fixed-value
      # field, e.g. Attachment's `metadata.format`) or a pattern match (an
      # arbitrary free-text field) -- mirrors `enum_metadata_field?` in
      # `AdvancedSearch::Operators::EqualityOperators`.

      def self.json_text_equals(field, node, value)
        return node.matches(value) unless field.enum

        lower(node).eq(value.to_s.downcase)
      end

      def self.json_text_not_equals(field, node, value)
        return node.eq(nil).or(node.does_not_match(value)) unless field.enum

        node.eq(nil).or(lower(node).not_eq(value.to_s.downcase))
      end

      def self.json_in(node, value)
        lower(node).in(Array(value).map { |v| v.to_s.downcase })
      end

      def self.json_not_in(node, value)
        node.eq(nil).or(lower(node).not_in(Array(value).map { |v| v.to_s.downcase }))
      end

      def self.text_between(node, bounds)
        lower(node).between(bounds[0].to_s.downcase..bounds[1].to_s.downcase)
      end

      # --- JSON numeric/date operators ---------------------------------------
      # Each guards the raw JSONB text *stored on the row* against a format
      # regex before casting, so a stored value that doesn't look like the
      # expected type is treated as "doesn't match" rather than raising a SQL
      # cast error. The caller-supplied comparison `value` is validated
      # separately (`validate_numeric_value!`/`validate_date_value!`, below)
      # and raises `InvalidValueError` for a malformed value, since that's a
      # caller/params problem, not a "doesn't match" data problem. `not_eq`
      # additionally matches NULL/invalid-format stored values, same as
      # standard fields' `!=` on pattern-matched JSON values (mirrors
      # `AdvancedSearch::MetadataComparison`).

      def self.json_numeric_comparison(node, value, method)
        validate_numeric_value!(value)
        condition = node.matches_regexp(JSON_REGEX[:numeric]).and(
          cast(node, "DOUBLE PRECISION").public_send(method, value.to_f)
        )
        method == :not_eq ? json_not_exists(node, JSON_REGEX[:numeric]).or(condition) : condition
      end

      def self.json_date_comparison(node, value, method)
        validate_date_value!(value)
        condition = node.matches_regexp(JSON_REGEX[:date]).and(to_date(node).public_send(method, value))
        method == :not_eq ? json_not_exists(node, JSON_REGEX[:date]).or(condition) : condition
      end

      def self.json_numeric_between(node, value)
        bounds = two_element_bounds(value)
        bounds.each { |bound| validate_numeric_value!(bound) }
        node.matches_regexp(JSON_REGEX[:numeric]).and(
          cast(node, "DOUBLE PRECISION").between(bounds[0].to_f..bounds[1].to_f)
        )
      end

      def self.json_date_between(node, value)
        bounds = two_element_bounds(value)
        bounds.each { |bound| validate_date_value!(bound) }
        node.matches_regexp(JSON_REGEX[:date_between]).and(to_date(node).between(bounds[0]..bounds[1]))
      end

      def self.json_exists(node, regex)
        node.matches_regexp(regex)
      end

      def self.json_not_exists(node, regex)
        node.eq(nil).or(node.does_not_match_regexp(regex))
      end

      # --- shared helpers ---------------------------------------------------

      NUMERIC_VALUE_REGEX = /\A-?\d+(\.\d+)?\z/

      def self.two_element_bounds(value)
        bounds = Array(value)
        raise InvalidValueError, "between expects a two-element value, got #{value.inspect}" unless bounds.size == 2

        bounds
      end

      def self.cast(node, sql_type)
        Arel::Nodes::NamedFunction.new("CAST", [ node.as(Arel::Nodes::SqlLiteral.new(sql_type)) ])
      end

      def self.to_date(node)
        Arel::Nodes::NamedFunction.new("TO_DATE", [ node, Arel::Nodes::SqlLiteral.new("'YYYY-MM-DD'") ])
      end

      def self.lower(node)
        Arel::Nodes::NamedFunction.new("LOWER", [ node ])
      end

      def self.date_start(value)
        Date.iso8601(value.to_s).in_time_zone.beginning_of_day
      rescue ArgumentError, TypeError
        raise InvalidValueError, "expected an ISO8601 date, got #{value.inspect}"
      end

      # Guards a caller-supplied numeric comparison value before it's
      # interpolated into SQL (e.g. via `.to_f`, which silently coerces a
      # non-numeric string like "abc" to 0.0 instead of raising) -- used for
      # both standard `:numeric` fields' `between` and JSON
      # `numeric_*`/`*_between` comparisons.
      def self.validate_numeric_value!(value)
        return if value.to_s.match?(NUMERIC_VALUE_REGEX)

        raise InvalidValueError, "expected a numeric value, got #{value.inspect}"
      end

      # Guards a caller-supplied date comparison value before it's
      # interpolated into SQL as a literal (e.g. standard `:date` fields'
      # `between`, or JSON `date_*`/`date_between` comparisons compared
      # against `TO_DATE(...)`) -- a malformed value here would otherwise
      # reach Postgres as an invalid date literal and raise an unhandled SQL
      # error instead of this module's own `InvalidValueError`.
      def self.validate_date_value!(value)
        Date.iso8601(value.to_s)
      rescue ArgumentError, TypeError
        raise InvalidValueError, "expected an ISO8601 date, got #{value.inspect}"
      end

      def self.escape(value)
        value.to_s.gsub(/[\\%_]/) { |char| "\\#{char}" }
      end

      HANDLERS = {
        "=" => ->(field, node, value) { equals(field, node, value) },
        "!=" => ->(field, node, value) { not_equals(field, node, value) },
        "<=" => ->(field, node, value) { less_than_or_equal(field, node, value) },
        ">=" => ->(field, node, value) { greater_than_or_equal(field, node, value) },
        "contains" => ->(_field, node, value) { node.matches("%#{escape(value)}%") },
        "not_contains" => ->(_field, node, value) { node.eq(nil).or(node.does_not_match("%#{escape(value)}%")) },
        "starts_with" => ->(_field, node, value) { node.matches("#{escape(value)}%") },
        "ends_with" => ->(_field, node, value) { node.matches("%#{escape(value)}") },
        "exists" => ->(_field, node, _value) { node.not_eq(nil) },
        "not_exists" => ->(_field, node, _value) { node.eq(nil) },
        "in" => ->(_field, node, value) { node.in(Array(value)) },
        "not_in" => ->(_field, node, value) { node.not_in(Array(value)) },
        "between" => ->(field, node, value) { between(field, node, value) },

        "text_equals" => ->(field, node, value) { json_text_equals(field, node, value) },
        "text_not_equals" => ->(field, node, value) { json_text_not_equals(field, node, value) },
        "text_contains" => ->(_field, node, value) { node.matches("%#{escape(value)}%") },
        "text_not_contains" => ->(_field, node, value) { node.eq(nil).or(node.does_not_match("%#{escape(value)}%")) },
        "text_in" => ->(_field, node, value) { json_in(node, value) },
        "text_not_in" => ->(_field, node, value) { json_not_in(node, value) },
        "text_starts_with" => ->(_field, node, value) { node.matches("#{escape(value)}%") },
        "text_ends_with" => ->(_field, node, value) { node.matches("%#{escape(value)}") },
        "text_between" => ->(_field, node, value) { text_between(node, two_element_bounds(value)) },

        "numeric_equals" => ->(_field, node, value) { json_numeric_comparison(node, value, :eq) },
        "numeric_not_equals" => ->(_field, node, value) { json_numeric_comparison(node, value, :not_eq) },
        "numeric_less_than_equals" => ->(_field, node, value) { json_numeric_comparison(node, value, :lteq) },
        "numeric_greater_than_equals" => ->(_field, node, value) { json_numeric_comparison(node, value, :gteq) },
        "numeric_exists" => ->(_field, node, _value) { json_exists(node, JSON_REGEX[:numeric]) },
        "numeric_not_exists" => ->(_field, node, _value) { json_not_exists(node, JSON_REGEX[:numeric]) },
        "numeric_between" => ->(_field, node, value) { json_numeric_between(node, value) },

        "date_equals" => ->(_field, node, value) { json_date_comparison(node, value, :eq) },
        "date_not_equals" => ->(_field, node, value) { json_date_comparison(node, value, :not_eq) },
        "date_less_than_equals" => ->(_field, node, value) { json_date_comparison(node, value, :lteq) },
        "date_greater_than_equals" => ->(_field, node, value) { json_date_comparison(node, value, :gteq) },
        "date_exists" => ->(_field, node, _value) { json_exists(node, JSON_REGEX[:date]) },
        "date_not_exists" => ->(_field, node, _value) { json_not_exists(node, JSON_REGEX[:date]) },
        "date_between" => ->(_field, node, value) { json_date_between(node, value) }
      }.freeze
    end
  end
end
