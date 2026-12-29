# frozen_string_literal: true

module Irida
  # Class to store pipeline values
  class Pipeline # rubocop:disable Metrics/ClassLength
    include Comparable

    attr_accessor :pipeline_id, :type, :type_version,
                  :engine, :engine_version, :url, :version, :schema_loc, :schema_input_loc, :automatable, :executable,
                  :default_params, :default_workflow_params, :settings

    IGNORED_PARAMS = %w[outdir email].freeze

    DEFS_KEY_FOR_SCHEMA_VERSION = { 'http://json-schema.org/draft-07/schema': "definitions",
                                    'https://json-schema.org/draft-07/schema': "definitions",
                                    'http://json-schema.org/draft/2020-12/schema': "$defs",
                                    'https://json-schema.org/draft/2020-12/schema': "$defs" }.freeze

    def initialize(pipeline_id, entry, version, schema_loc, schema_input_loc, unknown: false) # rubocop:disable Metrics/MethodLength,Metrics/ParameterLists,Metrics/AbcSize
      @pipeline_id = pipeline_id
      @entry = entry
      @version_entry = version
      @name = entry["name"]
      @description = entry["description"]
      @type = "NFL"
      @type_version = "DSL2"
      @engine = "nextflow"
      @engine_version = "24.10.3"
      @url = entry["url"]
      @version = version["name"]
      @schema_loc = schema_loc
      @schema_input_loc = schema_input_loc
      @automatable = version["automatable"].nil? ? false : version["automatable"]
      @executable = version["executable"].nil? || version["executable"]
      @overrides = overrides_for_entry(entry, version)
      @samplesheet_schema_overrides_for_entry = samplesheet_schema_overrides_for_entry(entry, version)
      @settings = settings_for_entry(entry, version)
      @default_params = default_params_for_entry
      @default_workflow_params = default_workflow_params_for_entry
      @unknown = unknown
    end

    def automatable?
      @automatable
    end

    def executable?
      @executable
    end

    def unknown?
      @unknown
    end

    def disabled?
      unknown? || !automatable? || !executable?
    end

    def name
      text_for(@name)
    end

    def description
      text_for(@description)
    end

    def <=>(other)
      comparison = name.downcase <=> other.name.downcase
      if comparison.zero?
        other.version.downcase <=> version.downcase
      else
        comparison
      end
    end

    def workflow_params # rubocop:disable Metrics/AbcSize
      return {} if schema_loc.nil?

      nextflow_schema = JSON.parse(schema_loc.read)
      workflow_params = {}

      defs_key = DEFS_KEY_FOR_SCHEMA_VERSION[nextflow_schema["$schema"].to_sym]
      definitions = nextflow_schema[defs_key].deep_merge(@overrides[defs_key] || {})

      definitions.each do |key, definition|
        next unless show_section?(definition["properties"])

        key = key.to_sym

        workflow_params[key] =
          { title: text_for(definition["title"]), description: text_for(definition["description"]),
            properties: {} }

        workflow_params[key][:properties] = process_section(key, definition["properties"], definition["required"])
      end
      workflow_params
    end

    def samplesheet_schema
      workflow_params.dig(:input_output_options, :properties, :input, :schema)&.deep_dup
    end

    def samplesheet_headers
      return [] if schema_input_loc.nil?

      sample_sheet = process_samplesheet_schema
      sample_sheet["items"]["properties"].keys
    end

    def property_pattern(property_name)
      sample_sheet = process_samplesheet_schema
      sample_sheet["items"]["properties"][property_name]["pattern"]
    end

    def estimated_cost_formula(sample_count)
      cost = @settings.fetch("estimated_cost_formula", nil)

      return nil if cost.nil?
      return cost if cost.is_a?(Integer) || cost.is_a?(Float)

      calculator = Dentaku::Calculator.new
      result = calculator.evaluate(cost, SAMPLE_COUNT: sample_count)

      result.nil? ? result : result.round(2)
    end

    def status_check_interval
      @settings.fetch("status_check_interval", 30).to_i
    end

    def minimum_samples
      @settings.fetch("min_samples", 1).to_i
    end

    def maximum_samples
      # A value of -1 indicates no maximum which effectively disables this setting
      @settings.fetch("max_samples", -1).to_i
    end

    def min_samples_limit_configured?
      settings_key_configured?("min_samples")
    end

    def max_samples_limit_configured?
      settings_key_configured?("max_samples")
    end

    def maximum_run_time(sample_count = 0)
      max_run_time = @settings.fetch("max_runtime", nil)

      return nil if max_run_time.nil?
      return max_run_time.to_i if max_run_time.is_a?(Integer)

      calculator = Dentaku::Calculator.new
      result = calculator.evaluate(max_run_time, SAMPLE_COUNT: sample_count)

      result.nil? ? result : result.to_i
    end

    def minimum_run_time(samples_count = 0)
      min_run_time = @settings.fetch("min_runtime", nil)

      return nil if min_run_time.nil?
      return min_run_time.to_i if min_run_time.is_a?(Integer)

      calculator = Dentaku::Calculator.new
      result = calculator.evaluate(min_run_time, SAMPLE_COUNT: samples_count)

      result.nil? ? result : result.to_i
    end

    # Calculate time spent in state till now in seconds
    def state_time_calculation(workflow_execution, state)
      state_time = workflow_execution.state_timestamp(state)

      # log change version timestamps are in milliseconds
      return Time.zone.now.to_i - state_time.to_i if state_time

      nil
    end

    def sample_limit_message(sample_count)
      min_samples_configured = min_samples_limit_configured?
      max_samples_configured = max_samples_limit_configured?

      if min_samples_configured && sample_count < minimum_samples
        I18n.t("shared.workflow_executions.sample_limits.min_samples_required",
               min_samples: minimum_samples)

      elsif max_samples_configured && sample_count > maximum_samples
        I18n.t("shared.workflow_executions.sample_limits.max_samples_exceeded",
               max_samples: maximum_samples)
      end
    end

    private

    def text_for(value)
      return "" if value.nil?

      if value.instance_of?(String)
        value
      else
        value[I18n.locale.to_s] || value[I18n.locale]
      end
    end

    def process_section(key, properties, required)
      processed_section = {}

      properties.each do |name, property|
        next unless !property["hidden"] && IGNORED_PARAMS.exclude?(name)

        required_property = required.present? && required.include?(name)
        name = name.to_sym

        processed_section[name] = process_property(key, name, property, required_property)
      end

      processed_section
    end

    def process_property(key, name, property, required)
      processed_property = property.clone.deep_symbolize_keys
      processed_property[:required] = required

      processed_property[:schema] = process_samplesheet_schema if key == :input_output_options && name == :input

      processed_property[:description] = text_for(processed_property[:description])

      processed_property
    end

    def process_samplesheet_schema
      default_schema = JSON.parse(schema_input_loc.read)
      default_schema.deep_merge!(@samplesheet_schema_overrides_for_entry)
      default_schema
    end

    def show_section?(properties)
      properties.values.any? { |property| !property.key?("hidden") }
    end

    def overrides_for_entry(entry, version)
      overrides = entry["overrides"].deep_dup || {}

      overrides
        .deep_merge!(
          version.key?("overrides") ? version["overrides"] : {}
        )

      overrides
    end

    def settings_for_entry(entry, version)
      settings = entry["settings"].deep_dup || {}

      settings
        .deep_merge!(
          version.key?("settings") ? version["settings"] : {}
        )

      settings
    end

    def settings_key_configured?(key)
      @entry["settings"]&.key?(key) || @version_entry["settings"]&.key?(key)
    end

    def samplesheet_schema_overrides_for_entry(entry, version)
      overrides = entry["samplesheet_schema_overrides"].deep_dup || {}
      version_overrides = version["samplesheet_schema_overrides"] || {}
      overrides.deep_merge!(version_overrides)
      overrides
    end

    def default_workflow_params_for_entry # rubocop:disable Metrics/CyclomaticComplexity
      return {} if schema_loc.nil?

      default_workflow_params = {}

      nextflow_schema = JSON.parse(schema_loc.read)

      defs_key = DEFS_KEY_FOR_SCHEMA_VERSION[nextflow_schema["$schema"].to_sym]
      @overrides[defs_key]&.each_value do |definition|
        next unless definition.key?("properties")

        definition["properties"].each do |name, property|
          property.each do |key, value|
            default_workflow_params.merge!({ name => value }) if key == "default"
          end
        end
      end
      default_workflow_params
    end

    def default_params_for_entry
      {
        workflow_type: @type,
        workflow_type_version: @type_version,
        workflow_engine: @engine,
        workflow_engine_version: @engine_version,
        workflow_url: @url,
        workflow_engine_parameters: { '-r': @version }
      }
    end
  end
end
