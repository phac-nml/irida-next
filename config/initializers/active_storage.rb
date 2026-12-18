# frozen_string_literal: true

ActiveSupport.on_load(:active_storage_blob) do
  def self.ransackable_attributes(_auth_object = nil)
    %w[filename byte_size]
  end
end

# Sanitize filenames in direct uploads to prevent formula injection and other attacks
module ActiveStorageFilenameSanitization
  class InvalidDirectUploadFilenameError < StandardError; end

  def blob_args
    args = super
    args[:filename] = FilenameUtils.sanitize(args[:filename]) if args[:filename]
    args
  rescue FilenameUtils::InvalidFilenameError => e
    raise InvalidDirectUploadFilenameError, e.message
  end
end

Rails.application.config.to_prepare do
  ActiveStorage::DirectUploadsController.prepend(ActiveStorageFilenameSanitization)

  ActiveStorage::DirectUploadsController.rescue_from(
    ActiveStorageFilenameSanitization::InvalidDirectUploadFilenameError
  ) do |_exception|
    head :unprocessable_entity
  end
end
