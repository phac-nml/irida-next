# frozen_string_literal: true

ActiveSupport.on_load(:active_storage_blob) do
  def self.ransackable_attributes(_auth_object = nil)
    %w[filename byte_size]
  end

  # ActiveStorage::Blob#purge destroys the DB record *before* calling #delete, so a job-level
  # retry (e.g. ActiveJob's retry_on on ActiveStorage::PurgeJob) is ineffective for transient
  # connection errors raised here: re-enqueuing the job re-locates the blob by id via GlobalID,
  # which now raises ActiveRecord::RecordNotFound since the record was already destroyed, and
  # ActiveStorage::PurgeJob's discard_on ActiveRecord::RecordNotFound silently swallows that retry
  # - permanently orphaning the blob in storage. Retry the storage calls themselves instead,
  # mirroring BlobHelper#compose_with_retry.
  def delete
    delete_with_blob_connection_retries { service.delete(key) }
    delete_with_blob_connection_retries { service.delete_prefixed("variants/#{key}/") } if image?
  end

  private

  def delete_with_blob_connection_retries(max_retries: 5)
    retries = 0
    begin
      yield
    rescue Errno::ECONNRESET, Errno::ECONNREFUSED, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise e unless retries < max_retries

      retries += 1
      sleep 2**retries
      retry
    end
  end
end

# Sanitize filenames in direct uploads to prevent formula injection and other attacks
module ActiveStorageFilenameSanitization
  def blob_args
    args = super
    # Sanitize filename even if it's blank, to catch empty/whitespace-only filenames
    if args[:filename]
      args[:filename] = FilenameUtils.sanitize(args[:filename])
    end
    args
  rescue FilenameUtils::InvalidFilenameError
    # Re-raise as a standard error that the create action can rescue
    raise ArgumentError, "Invalid filename"
  end
end

Rails.application.config.to_prepare do
  ActiveStorage::DirectUploadsController.prepend(ActiveStorageFilenameSanitization)

  # Rescue invalid filename errors in the create action
  ActiveStorage::DirectUploadsController.rescue_from(ArgumentError) do |_exception|
    head :unprocessable_entity
  end
end
