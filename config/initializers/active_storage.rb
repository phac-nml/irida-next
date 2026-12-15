# frozen_string_literal: true

ActiveSupport.on_load(:active_storage_blob) do
  def self.ransackable_attributes(_auth_object = nil)
    %w[filename byte_size]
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
