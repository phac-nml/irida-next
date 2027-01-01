# frozen_string_literal: true

require "net/http"
require "uri"
require "cgi"

module ReleaseBenchmark
  class HttpError < StandardError
  end

  # A minimal browser-like HTTP client: keeps cookies, follows redirects, submits CSRF tokens and loads
  # lazy `<turbo-frame src>` frames in parallel, like Turbo does after the page renders.
  class HttpSession
    Response = Struct.new(:status, :headers, :body, :ttfb_ms, :total_ms, :server_timing, keyword_init: true) do
      def csrf_token
        body[/<meta name="csrf-token" content="([^"]+)"/, 1]
      end

      def db_ms
        server_timing.fetch("sql.active_record", 0.0)
      end
    end

    TURBO_STREAM = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"
    MAX_REDIRECTS = 5

    attr_reader :metrics

    def initialize(base_url)
      @base = URI(base_url)
      @cookies = {}
      @csrf = nil
      @metrics = Hash.new(0.0)
      @mutex = Mutex.new
    end

    def login(email, password)
      page = get("/users/sign_in", frames: false)
      post("/users/sign_in", form: {
        "authenticity_token" => authenticity_token(page), "user[email]" => email, "user[password]" => password
      })
      raise HttpError, "login failed for #{email}" if @cookies.empty? || last_path_was_sign_in?

      self
    end

    # Fetches a page; with `frames:` also fetches every lazy turbo-frame it references (concurrently) and
    # the reported time covers both, which is what a user waits for.
    def get(path, frames: true, headers: {})
      started = Measure.now
      response = request(Net::HTTP::Get.new(path), headers)
      load_frames(response) if frames && response.body.include?("<turbo-frame")
      record(response, Measure.elapsed_ms(started))
      response
    end

    def post(path, form: {}, json: nil, headers: {}, turbo_stream: false)
      req = Net::HTTP::Post.new(path)
      if json
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(json)
      else
        req.set_form_data(form)
      end
      headers = headers.merge("Accept" => TURBO_STREAM) if turbo_stream
      headers = headers.merge("X-CSRF-Token" => @csrf) if @csrf && !form.key?("authenticity_token")
      started = Measure.now
      response = request(req, headers)
      record(response, Measure.elapsed_ms(started))
      response
    end

    def post_multipart(path, fields:, headers: {})
      req = Net::HTTP::Post.new(path)
      req.set_form(fields.map { |name, value| [ name, *Array(value) ] }, "multipart/form-data")
      headers = headers.merge("X-CSRF-Token" => @csrf, "Accept" => TURBO_STREAM)
      started = Measure.now
      response = request(req, headers)
      record(response, Measure.elapsed_ms(started))
      response
    end

    def authenticity_token(response)
      response.body[/name="authenticity_token" value="([^"]+)"/, 1] || response.csrf_token ||
        raise(HttpError, "no CSRF token on page")
    end

    def reset_metrics
      @metrics = Hash.new(0.0)
    end

    private

    def request(req, headers, redirects: 0)
      headers.each { |name, value| req[name] = value }
      req["Cookie"] = @cookies.map { |k, v| "#{k}=#{v}" }.join("; ") if @cookies.any?
      req["Accept"] ||= "text/html,application/xhtml+xml"
      req["User-Agent"] = "irida-next-release-benchmark"
      started = Measure.now
      ttfb = nil
      body = +""
      raw = http.request(req) do |res|
        ttfb = Measure.elapsed_ms(started)
        res.read_body { |chunk| body << chunk }
      end
      store_cookies(raw)
      response = Response.new(status: raw.code.to_i, headers: raw.to_hash, body:, ttfb_ms: ttfb,
                              server_timing: parse_server_timing(raw["Server-Timing"]))
      @csrf = response.csrf_token || @csrf if raw["Content-Type"].to_s.include?("text/html")
      @last_path = req.path

      if response.status.between?(300, 399) && raw["Location"]
        raise HttpError, "too many redirects from #{req.path}" if redirects >= MAX_REDIRECTS

        location = URI.join(@base, raw["Location"])
        return request(Net::HTTP::Get.new(location.request_uri), {}, redirects: redirects + 1)
      end
      raise HttpError, "#{req.method} #{req.path} returned #{response.status}" if response.status >= 400

      response
    end

    def load_frames(response)
      sources = response.body.scan(/<turbo-frame[^>]*\bsrc="([^"]+)"[^>]*>/).flatten.uniq
      ids = response.body.scan(/<turbo-frame[^>]*\bsrc="[^"]+"[^>]*>/).map { |tag| tag[/\bid="([^"]+)"/, 1] }
      sources.zip(ids).map do |src, id|
        Thread.new do
          path = CGI.unescapeHTML(src)
          frame = request(Net::HTTP::Get.new(URI.join(@base, path).request_uri), { "Turbo-Frame" => id.to_s })
          @mutex.synchronize { @metrics["db_ms"] += frame.db_ms }
        ensure
          Thread.current[:release_benchmark_http]&.each_value { |connection| connection.finish if connection.started? }
        end
      end.each(&:join)
    end

    def record(response, total_ms)
      response.total_ms = total_ms
      @mutex.synchronize do
        @metrics["ttfb_ms"] += response.ttfb_ms
        @metrics["db_ms"] += response.db_ms
      end
    end

    def http
      Thread.current[:release_benchmark_http] ||= {}
      Thread.current[:release_benchmark_http][@base.to_s] ||= Net::HTTP.new(@base.host, @base.port).tap do |h|
        h.read_timeout = 600
        h.keep_alive_timeout = 30
        h.start
      end
    end

    def store_cookies(raw)
      Array(raw.get_fields("Set-Cookie")).each do |cookie|
        name, value = cookie.split(";", 2).first.split("=", 2)
        @mutex.synchronize { @cookies[name] = value }
      end
    end

    def last_path_was_sign_in?
      @last_path.to_s.start_with?("/users/sign_in")
    end

    def parse_server_timing(header)
      header.to_s.split(",").each_with_object({}) do |entry, timings|
        name, *params = entry.strip.split(";")
        duration = params.find { |param| param.strip.start_with?("dur=") }
        timings[name] = timings.fetch(name, 0.0) + duration.split("=", 2).last.to_f if name && duration
      end
    end
  end
end
