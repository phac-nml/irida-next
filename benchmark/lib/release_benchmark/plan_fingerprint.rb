# frozen_string_literal: true

require "digest"
require "json"

module ReleaseBenchmark
  # Reduces a PostgreSQL `EXPLAIN (FORMAT JSON)` plan to its shape (node types, join types, scan
  # targets and indexes), ignoring costs, row estimates and timings, so plan changes between
  # releases can be detected independently of noise.
  module PlanFingerprint
    SHAPE_KEYS = [ "Node Type", "Join Type", "Relation Name", "Index Name", "Strategy", "Parent Relationship" ].freeze

    module_function

    def call(explain_json)
      plan = root_plan(explain_json)
      return nil unless plan

      Digest::SHA256.hexdigest(JSON.generate(shape(plan)))[0, 16]
    end

    def outline(explain_json)
      plan = root_plan(explain_json)
      plan ? outline_node(plan, 0) : []
    end

    def root_plan(explain_json)
      parsed = explain_json.is_a?(String) ? JSON.parse(explain_json) : explain_json
      parsed = parsed.first if parsed.is_a?(Array)
      parsed.is_a?(Hash) ? parsed["Plan"] : nil
    end

    def shape(plan)
      node = plan.slice(*SHAPE_KEYS)
      children = Array(plan["Plans"]).map { |child| shape(child) }
      children.empty? ? node : node.merge("Plans" => children)
    end

    def outline_node(plan, depth)
      label = SHAPE_KEYS.filter_map { |key| plan[key] }.join(" ")
      [ ("  " * depth) + label ] + Array(plan["Plans"]).flat_map { |child| outline_node(child, depth + 1) }
    end
  end
end
