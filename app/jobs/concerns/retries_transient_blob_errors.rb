# frozen_string_literal: true

# Shared retry_on configuration for jobs that call into ActiveStorage/azure-blob and can hit
# transient connection errors (e.g. "Connection reset by peer - SSL_connect") while establishing
# a new connection. Net::HTTP::Persistent does not rescue/retry Errno::ECONNRESET during the
# initial TLS handshake (see lib/irida/azure_blob_connection_pool.rb for the root-cause
# mitigation: connection reuse/pool tuning), so this is a backstop for whatever transient
# failures remain.
module RetriesTransientBlobErrors
  extend ActiveSupport::Concern

  included do
    retry_on Errno::ECONNRESET, Errno::ECONNREFUSED, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError,
             wait: :polynomially_longer, attempts: 5
  end
end
