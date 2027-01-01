# frozen_string_literal: true

require_relative "measure"

module ReleaseBenchmark
  # A thin wrapper around a Playwright page; every navigation waits for visible turbo-frames to finish so
  # timings reflect what the user sees. Lazy frames that are hidden or off-screen (closed dropdowns,
  # inactive tabs) never load, so they are not waited on.
  class BrowserSession
    FRAMES_COMPLETE = <<~JS
      () => [...document.querySelectorAll("turbo-frame")].every((frame) => {
        if (frame.hasAttribute("busy")) return false;
        if (!frame.getAttribute("src") || frame.hasAttribute("complete")) return true;
        if (frame.getAttribute("loading") !== "lazy") return false;
        const rect = frame.getBoundingClientRect();
        const onScreen = rect.bottom > 0 && rect.top < window.innerHeight && rect.right > 0 && rect.left < window.innerWidth;
        return !(onScreen && frame.checkVisibility());
      })
    JS
    NAVIGATION_TIMING = <<~JS
      () => {
        const nav = performance.getEntriesByType("navigation")[0];
        return nav ? { ttfb: nav.responseStart, dom_content_loaded: nav.domContentLoadedEventEnd, load: nav.loadEventEnd } : null;
      }
    JS

    attr_reader :page, :metrics, :finished_at

    def initialize(page, base_url)
      @page = page
      @base_url = base_url
      @metrics = Hash.new(0.0)
      @last_network_activity = nil
      %w[requestfinished requestfailed].each { |event| page.on(event, ->(_request) { @last_network_activity = Measure.now }) }
    end

    def visit(path)
      page.goto("#{@base_url}#{path}", waitUntil: "load")
      wait_for_frames
      @finished_at = Measure.now
      record_navigation_timing
      self
    end

    def wait_for_frames
      page.wait_for_function(FRAMES_COMPLETE, timeout: 30_000)
    end

    # Runs an interaction that triggers a Turbo visit or frame/stream update, then waits for the page
    # to settle (no in-flight requests and all lazy frames loaded). The interaction ends when its last
    # request finished, so networkidle's fixed quiet window is not counted.
    def interact
      started = Measure.now
      @last_network_activity = nil
      yield page
      page.wait_for_load_state(state: "networkidle", timeout: 30_000)
      wait_for_frames
      @finished_at = [ @last_network_activity, started ].compact.max
      self
    end

    def reset_metrics
      @metrics = Hash.new(0.0)
    end

    private

    def record_navigation_timing
      timing = page.evaluate(NAVIGATION_TIMING)
      timing&.each { |name, value| @metrics["#{name}_ms"] += value.to_f.round(3) }
    end
  end

  class BrowserRunner
    def initialize(context, base_url)
      @context = context
      @base_url = base_url
      @contexts = {}
    end

    def self.available?
      require "playwright"
      true
    rescue LoadError
      false
    end

    def open
      require "playwright"
      Playwright.create(playwright_cli_executable_path: "pnpm exec playwright") do |playwright|
        @browser = playwright.chromium.launch(headless: true)
        yield self
      ensure
        @browser&.close
      end
    end

    def run(kase)
      settings = @context.measure_settings.merge(kase.options.fetch(:measure, {}).transform_keys(&:to_s))
      settings["iterations"] = [ settings.fetch("iterations", 10), kase.options.fetch(:iterations, 10) ].min
      persona = kase.options.fetch(:persona, :heavy)
      secondary = Hash.new { |hash, key| hash[key] = [] }
      browser_context = context_for(persona)
      samples = Measure.repeat(settings, self_timed: true) do
        page = browser_context.new_page
        session = BrowserSession.new(page, @base_url)
        started = Measure.now
        kase.block.call(@context, session)
        elapsed = ((session.finished_at || Measure.now) - started) * 1000.0
        elapsed = elapsed.round(3)
        session.metrics.each { |name, value| secondary[name] << value }
        page.close
        elapsed
      end
      secondary.transform_values! { |values| values.last(samples.size) }
      { "samples" => samples, "secondary" => secondary.transform_values { |values| { "samples" => values } } }
    end

    private

    def context_for(persona)
      @contexts[persona] ||= @browser.new_context(viewport: { width: 1280, height: 1024 }).tap do |browser_context|
        page = browser_context.new_page
        page.goto("#{@base_url}/users/sign_in")
        page.fill("input[name='user[email]']", @context.user(persona).email)
        page.fill("input[name='user[password]']", DataPlan::PASSWORD)
        page.expect_navigation { page.click("form[action='/users/sign_in'] [type=submit]") }
        raise "browser login failed for #{persona}" if page.url.include?("/users/sign_in")

        page.close
      end
    end
  end
end
