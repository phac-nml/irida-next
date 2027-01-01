# frozen_string_literal: true

require "net/http"

module ReleaseBenchmark
  # Boots the checked-out release under Puma (production-like: benchmark env, precompiled assets,
  # clustered workers) for the HTTP and browser suites.
  class Server
    BOOT_TIMEOUT = 180

    attr_reader :url

    def initialize(port:, root: Rails.root)
      @port = port
      @root = root
      @url = "http://127.0.0.1:#{port}"
    end

    def start
      raise "port #{@port} is already in use; pass --port" if up?

      log = @root.join("log/benchmark-server.log").to_s
      env = { "RAILS_ENV" => "benchmark", "PORT" => @port.to_s, "PIDFILE" => @root.join("tmp/pids/benchmark-server.pid").to_s,
              "RAILS_LOG_TO_STDOUT" => nil }
      @pid = Process.spawn(env, "bin/rails", "server", "-e", "benchmark", "-p", @port.to_s, "-b", "127.0.0.1",
                           chdir: @root.to_s, out: [ log, "a" ], err: [ log, "a" ], pgroup: true)
      wait_until_up(log)
      self
    end

    def stop
      return unless @pid

      Process.kill("TERM", -@pid)
      Timeout.timeout(30) { Process.wait(@pid) }
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    rescue Timeout::Error
      Process.kill("KILL", -@pid)
      Process.wait(@pid)
    ensure
      @pid = nil
    end

    def self.run(port:)
      server = new(port:).start
      yield server
    ensure
      server&.stop
    end

    private

    def wait_until_up(log)
      deadline = Measure.now + BOOT_TIMEOUT
      until up?
        if Process.waitpid(@pid, Process::WNOHANG)
          @pid = nil
          raise "benchmark server exited during boot; see #{log}"
        end
        raise "benchmark server did not start within #{BOOT_TIMEOUT}s; see #{log}" if Measure.now > deadline

        sleep 0.5
      end
    end

    def up?
      Net::HTTP.get_response(URI("#{@url}/up")).code.to_i == 200
    rescue SystemCallError, Net::ReadTimeout, EOFError
      false
    end
  end
end
