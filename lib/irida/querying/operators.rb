# frozen_string_literal: true

module Irida
  module Querying
    # Registry of value operators and the Arel predicate each one builds.
    #
    # Operator names use a short, Ransack-like convention (`eq`/`not_eq`/
    # `lteq`/`gteq`, etc).
    #
    # Standard (non-JSON) fields keep one flat operator per semantic (e.g.
    # one "eq" rather than separate "eq" / "date_eq"), because each `Field`
    # already declares its own `type` (:string/:numeric/:date), so dispatch on
    # type happens internally here. JSON fields can't do that: a JSONB value
    # has no fixed column type, so the field declaration alone can't say
    # whether a given value should be compared as text, a number, or a date --
    # only the *operator* the caller picks can say that. That's why there are
    # distinct `text_*`/`numeric_*`/`date_*` operators for JSON fields
    # specifically, while every other field type uses the flat form.
    module Operators
      UnknownOperatorError = Class.new(ArgumentError)
      InvalidValueError = Class.new(ArgumentError)

      # Patterns a stored JSON value must match to be compared as a number or
      # date. Comparisons are wrapped in `CASE WHEN value ~ pattern THEN ...
      # END`, so a stored value that doesn't match is simply "not a match" --
      # the conversion never runs on it and can't raise a SQL error. Numeric
      # digit counts are capped so the NUMERIC cast can't overflow.
      JSON_REGEX = {
        date: '^\d{4}(-(0[1-9]|1[0-2])(-(0[1-9]|[12]\d|3[01]))?)?$',
        date_between: '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$',
        numeric: '^-?\d{1,100}(\.\d{1,100})?$'
      }.freeze

      NUMERIC_VALUE_REGEX = /\A-?\d{1,100}(\.\d{1,100})?\z/
      DATE_VALUE_REGEX = /\A(\d{4})-(\d{2})-(\d{2})\z/
      SCALAR_TYPES = [ String, Symbol, Numeric, TrueClass, FalseClass, NilClass ].freeze
      MAX_LIST_SIZE = 1000

      EXISTENCE_OPERATORS = %w[exists not_exists].freeze
      STRING_OPERATORS = (%w[eq not_eq contains not_contains in not_in starts_with ends_with between] +
                          EXISTENCE_OPERATORS).freeze
      # Date/numeric standard fields exclude pattern/set operators.
      DATE_OPERATORS = (%w[eq not_eq lteq gteq between] + EXISTENCE_OPERATORS).freeze
      NUMERIC_OPERATORS = (DATE_OPERATORS + %w[in not_in]).freeze

      JSON_TEXT_OPERATORS = %w[text_eq text_not_eq text_contains text_not_contains text_in text_not_in
                               text_starts_with text_ends_with text_between].freeze
      JSON_NUMERIC_OPERATORS = %w[numeric_eq numeric_not_eq numeric_lteq
                                  numeric_gteq numeric_exists numeric_not_exists
                                  numeric_between].freeze
      JSON_DATE_OPERATORS = %w[date_eq date_not_eq date_lteq date_gteq
                               date_exists date_not_exists date_between].freeze
      JSON_OPERATORS = (EXISTENCE_OPERATORS + JSON_TEXT_OPERATORS + JSON_NUMERIC_OPERATORS +
                        JSON_DATE_OPERATORS).freeze

      ALLOWED_FOR_TYPE = {
        string: STRING_OPERATORS,
        numeric: NUMERIC_OPERATORS,
        date: DATE_OPERATORS,
        json: JSON_OPERATORS
      }.freeze

      LIST_OPERATORS = %w[in not_in text_in text_not_in].freeze
      RANGE_OPERATORS = %w[between text_between numeric_between date_between].freeze
      VALUELESS_OPERATORS = (EXISTENCE_OPERATORS +
                             %w[numeric_exists numeric_not_exists date_exists date_not_exists]).freeze

      def self.allowed?(type, operator)
        ALLOWED_FOR_TYPE.fetch(type, STRING_OPERATORS).include?(operator)
      end

      def self.build(name, field:, node:, value:)
        handler = HANDLERS.fetch(name) { raise UnknownOperatorError, "Unknown query operator: #{name.inspect}" }
        handler.call(field, node, validate_shape!(name, value))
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

      def self.between(field, node, bounds)
        case field.type
        when :numeric
          bounds.each { |bound| validate_numeric_value!(bound) }
          cast(node, "DOUBLE PRECISION").between(bounds[0].to_f..bounds[1].to_f)
        when :date
          dates = bounds.map { |bound| validate_date_value!(bound) }
          Arel::Nodes::NamedFunction.new("DATE", [ node ]).between(dates[0]..dates[1])
        else text_between(node, bounds)
        end
      end

      # --- JSON text operators ----------------------------------------------
      # JSON values have no declared enum-ness at the SQL level, so
      # `field.enum` (set via `searchable_attribute enum: true`) drives
      # whether "equals" is a case-insensitive exact match (a fixed-value
      # field, e.g. Attachment's `metadata.format`) or a pattern match (an
      # arbitrary free-text field, where `%`/`_` act as wildcards).

      def self.json_text_equals(field, node, value)
        return node.matches(validate_pattern!(value)) unless field.enum

        lower(node).eq(value.to_s.downcase)
      end

      def self.json_text_not_equals(field, node, value)
        return node.eq(nil).or(node.does_not_match(validate_pattern!(value))) unless field.enum

        node.eq(nil).or(lower(node).not_eq(value.to_s.downcase))
      end

      def self.json_in(node, values)
        lower(node).in(values.map { |v| v.to_s.downcase })
      end

      def self.json_not_in(node, values)
        node.eq(nil).or(lower(node).not_in(values.map { |v| v.to_s.downcase }))
      end

      def self.text_between(node, bounds)
        lower(node).between(bounds[0].to_s.downcase..bounds[1].to_s.downcase)
      end

      # --- JSON numeric/date operators ---------------------------------------
      # Stored values are only converted inside a regex-guarded CASE (see
      # `JSON_REGEX`), so a stored value that doesn't look like the expected
      # type is "doesn't match" rather than a SQL error. Dates are compared as
      # zero-padded `YYYY-MM-DD` text (partial `YYYY`/`YYYY-MM` values pad to
      # the first of the year/month), which orders the same as a date without
      # risking a cast error on an impossible date like `2024-02-30`. The
      # caller-supplied `value` is validated separately and raises
      # `InvalidValueError` when malformed. `not_eq` additionally matches
      # NULL/non-matching stored values.

      def self.json_numeric_comparison(node, value, method)
        number = validate_numeric_value!(value)
        condition = json_numeric(node).public_send(method, number)
        method == :not_eq ? json_not_exists(node, JSON_REGEX[:numeric]).or(condition) : condition
      end

      def self.json_date_comparison(node, value, method)
        date = validate_date_value!(value)
        condition = json_date(node, JSON_REGEX[:date]).public_send(method, date.iso8601)
        method == :not_eq ? json_not_exists(node, JSON_REGEX[:date]).or(condition) : condition
      end

      def self.json_numeric_between(node, bounds)
        numbers = bounds.map { |bound| validate_numeric_value!(bound) }
        json_numeric(node).between(numbers[0]..numbers[1])
      end

      def self.json_date_between(node, bounds)
        dates = bounds.map { |bound| validate_date_value!(bound).iso8601 }
        json_date(node, JSON_REGEX[:date_between]).between(dates[0]..dates[1])
      end

      def self.json_numeric(node)
        guarded(node, JSON_REGEX[:numeric], cast(node, "NUMERIC"))
      end

      def self.json_date(node, regex)
        padded = Arel::Nodes::Concat.new(node, Arel::Nodes.build_quoted("-01-01"))
        guarded(node, regex, Arel::Nodes::NamedFunction.new("LEFT", [ padded, Arel::Nodes.build_quoted(10) ]))
      end

      def self.guarded(node, regex, expression)
        Arel::Nodes::Case.new.when(node.matches_regexp(regex)).then(expression)
      end

      def self.json_exists(node, regex)
        node.matches_regexp(regex)
      end

      def self.json_not_exists(node, regex)
        node.eq(nil).or(node.does_not_match_regexp(regex))
      end

      # --- shared helpers ---------------------------------------------------

      # Normalizes `value` to the shape the operator expects -- an array of
      # scalars for list operators, a two-element array of scalars for range
      # operators, or a single scalar otherwise -- so a hash or nested array
      # from params raises `InvalidValueError` instead of a SQL quoting error.
      def self.validate_shape!(name, value)
        return value if VALUELESS_OPERATORS.include?(name)

        if LIST_OPERATORS.include?(name)
          values = value.is_a?(Array) ? value : [ value ]
          if values.size > MAX_LIST_SIZE
            raise InvalidValueError, "#{name} accepts at most #{MAX_LIST_SIZE} values, got #{values.size}"
          end

          values.each { |v| validate_scalar!(v) }
        elsif RANGE_OPERATORS.include?(name)
          unless value.is_a?(Array) && value.size == 2
            raise InvalidValueError, "#{name} expects a two-element value, got #{value.inspect}"
          end

          value.each { |v| validate_scalar!(v) }
        else
          validate_scalar!(value)
        end
      end

      def self.validate_scalar!(value)
        return value if SCALAR_TYPES.any? { |type| value.is_a?(type) }

        raise InvalidValueError, "expected a scalar value, got #{value.inspect}"
      end

      # `\` is the LIKE escape character, so a pattern ending in an unpaired
      # one is rejected by Postgres; raise here instead.
      def self.validate_pattern!(value)
        pattern = value.to_s
        return pattern unless pattern[/\\*\z/].length.odd?

        raise InvalidValueError, "pattern must not end with an unescaped backslash, got #{value.inspect}"
      end

      def self.cast(node, sql_type)
        Arel::Nodes::NamedFunction.new("CAST", [ node.as(Arel::Nodes::SqlLiteral.new(sql_type)) ])
      end

      def self.lower(node)
        Arel::Nodes::NamedFunction.new("LOWER", [ node ])
      end

      def self.date_start(value)
        validate_date_value!(value).in_time_zone.beginning_of_day
      end

      # Returns the value as a BigDecimal, so it's never interpolated into SQL
      # as an arbitrary string.
      def self.validate_numeric_value!(value)
        return BigDecimal(value.to_s) if value.to_s.match?(NUMERIC_VALUE_REGEX)

        raise InvalidValueError, "expected a numeric value, got #{value.inspect}"
      end

      # Only real `YYYY-MM-DD` dates are accepted, and the parsed `Date` is
      # returned so the caller's raw string never reaches SQL.
      def self.validate_date_value!(value)
        parts = DATE_VALUE_REGEX.match(value.to_s)&.captures&.map(&:to_i)
        return Date.new(*parts) if parts && Date.valid_date?(*parts)

        raise InvalidValueError, "expected a YYYY-MM-DD date, got #{value.inspect}"
      end

      def self.escape(value)
        value.to_s.gsub(/[\\%_]/) { |char| "\\#{char}" }
      end

      HANDLERS = {
        "eq" => ->(field, node, value) { equals(field, node, value) },
        "not_eq" => ->(field, node, value) { not_equals(field, node, value) },
        "lteq" => ->(field, node, value) { less_than_or_equal(field, node, value) },
        "gteq" => ->(field, node, value) { greater_than_or_equal(field, node, value) },
        "contains" => ->(_field, node, value) { node.matches("%#{escape(value)}%") },
        "not_contains" => ->(_field, node, value) { node.eq(nil).or(node.does_not_match("%#{escape(value)}%")) },
        "starts_with" => ->(_field, node, value) { node.matches("#{escape(value)}%") },
        "ends_with" => ->(_field, node, value) { node.matches("%#{escape(value)}") },
        "exists" => ->(_field, node, _value) { node.not_eq(nil) },
        "not_exists" => ->(_field, node, _value) { node.eq(nil) },
        "in" => ->(_field, node, values) { node.in(values) },
        "not_in" => ->(_field, node, values) { node.not_in(values) },
        "between" => ->(field, node, bounds) { between(field, node, bounds) },

        "text_eq" => ->(field, node, value) { json_text_equals(field, node, value) },
        "text_not_eq" => ->(field, node, value) { json_text_not_equals(field, node, value) },
        "text_contains" => ->(_field, node, value) { node.matches("%#{escape(value)}%") },
        "text_not_contains" => ->(_field, node, value) { node.eq(nil).or(node.does_not_match("%#{escape(value)}%")) },
        "text_in" => ->(_field, node, values) { json_in(node, values) },
        "text_not_in" => ->(_field, node, values) { json_not_in(node, values) },
        "text_starts_with" => ->(_field, node, value) { node.matches("#{escape(value)}%") },
        "text_ends_with" => ->(_field, node, value) { node.matches("%#{escape(value)}") },
        "text_between" => ->(_field, node, bounds) { text_between(node, bounds) },

        "numeric_eq" => ->(_field, node, value) { json_numeric_comparison(node, value, :eq) },
        "numeric_not_eq" => ->(_field, node, value) { json_numeric_comparison(node, value, :not_eq) },
        "numeric_lteq" => ->(_field, node, value) { json_numeric_comparison(node, value, :lteq) },
        "numeric_gteq" => ->(_field, node, value) { json_numeric_comparison(node, value, :gteq) },
        "numeric_exists" => ->(_field, node, _value) { json_exists(node, JSON_REGEX[:numeric]) },
        "numeric_not_exists" => ->(_field, node, _value) { json_not_exists(node, JSON_REGEX[:numeric]) },
        "numeric_between" => ->(_field, node, bounds) { json_numeric_between(node, bounds) },

        "date_eq" => ->(_field, node, value) { json_date_comparison(node, value, :eq) },
        "date_not_eq" => ->(_field, node, value) { json_date_comparison(node, value, :not_eq) },
        "date_lteq" => ->(_field, node, value) { json_date_comparison(node, value, :lteq) },
        "date_gteq" => ->(_field, node, value) { json_date_comparison(node, value, :gteq) },
        "date_exists" => ->(_field, node, _value) { json_exists(node, JSON_REGEX[:date]) },
        "date_not_exists" => ->(_field, node, _value) { json_not_exists(node, JSON_REGEX[:date]) },
        "date_between" => ->(_field, node, bounds) { json_date_between(node, bounds) }
      }.freeze
    end
  end
end
