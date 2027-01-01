# frozen_string_literal: true

require_relative "measure"
require_relative "http_client"

module ReleaseBenchmark
  # Runs HTTP flows against a Puma server. Sessions are logged in once per persona and reused, so
  # flows measure page loads rather than bcrypt; the login flow itself is a separate case.
  class HttpRunner
    def initialize(context, base_url)
      @context = context
      @base_url = base_url
      @sessions = {}
    end

    def run(kase)
      settings = @context.measure_settings.merge(kase.options.fetch(:measure, {}).transform_keys(&:to_s))
      persona = kase.options.fetch(:persona, :heavy)
      secondary = Hash.new { |hash, key| hash[key] = [] }
      samples = Measure.repeat(settings, self_timed: true) do
        session = persona ? session_for(persona) : HttpSession.new(@base_url)
        session.reset_metrics
        started = Measure.now
        kase.block.call(@context, session)
        elapsed = Measure.elapsed_ms(started)
        session.metrics.each { |name, value| secondary[name] << value.round(3) }
        elapsed
      end
      # The warm-up iterations also recorded metrics; keep only the measured ones.
      secondary.transform_values! { |values| values.last(samples.size) }
      { "samples" => samples, "secondary" => secondary.transform_values { |values| { "samples" => values } } }
    end

    def session_for(persona)
      @sessions[persona] ||= HttpSession.new(@base_url).login(@context.user(persona).email, DataPlan::PASSWORD)
    end
  end
end
