# frozen_string_literal: true

require "net/http/persistent"

module Irida
  # Pre-configured Net::HTTP::Persistent pool for the azure-blob gem (see config/storage.yml).
  #
  # Without an explicit +connection_pool+, the azure-blob gem only auto-enables pooling when
  # Net::HTTP::Persistent happens to already be loaded (e.g. via the faraday-net_http_persistent
  # adapter used for GA4GH WES calls, see lib/integrations/ga4gh_wes_api/v1/api_connection.rb) at
  # the moment the client is built - a require-order race that, in production, sometimes left
  # pooling off entirely, so every request opened its own brand new TLS connection. When pooling
  # was on, it also kept the gem's default +idle_timeout+ of 5 seconds, which is shorter than the
  # gap between most blob requests (status/log fetches, run directory cleanup, etc.), so pooled
  # connections were still being torn down and reopened almost every time. Under Azure App
  # Service's outbound connection/SNAT limits, that connection churn intermittently causes
  # `Errno::ECONNRESET: Connection reset by peer - SSL_connect` while establishing a new
  # connection. Passing this pool explicitly via +connection_pool:+ in config/storage.yml removes
  # the race (pooling is always on) in addition to tuning the idle timeout.
  #
  # Raising the idle timeout well above the gem's 5 second default lets connections be reused
  # across requests instead of constantly re-handshaking (the same kind of mitigation already
  # applied to the WES Faraday connection's idle_timeout, see api_connection.rb). Overridable via
  # AZURE_BLOB_IDLE_TIMEOUT in case production needs further tuning without a code change.
  #
  # +pool_size+ reuses this process's configured ActiveRecord connection pool size (rather than
  # net-http-persistent's default of ulimit -n / 4) so that, across several worker
  # processes/hosts, the total number of concurrent Azure connections stays proportional to
  # actual concurrency instead of ballooning and risking exhaustion of Azure App Service's
  # outbound connection/SNAT limits. That size is already derived per-process from
  # GOOD_JOB_MAX_THREADS/RAILS_MAX_THREADS (see config/database.yml), so reusing it here keeps a
  # single source of truth instead of duplicating that GoodJob-vs-Puma process detection.
  class AzureBlobConnectionPool < Net::HTTP::Persistent
    DEFAULT_IDLE_TIMEOUT = 30

    def initialize
      super(name: "azure-blob", proxy: :ENV, pool_size: ActiveRecord::Base.connection_pool.size)
      self.idle_timeout = Integer(ENV.fetch("AZURE_BLOB_IDLE_TIMEOUT", DEFAULT_IDLE_TIMEOUT))
    end
  end
end
