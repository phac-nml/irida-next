# frozen_string_literal: true

module ActiveStorage
  # Override the default Rails ActiveStorage DirectUploadsController to sanitize
  # the filename before creating the blob.
  #
  # This transparently replaces the default controller for the
  # /rails/active_storage/direct_uploads route with no routing changes needed,
  # since app/controllers/ is autoloaded before the Rails engine's controllers.
  class DirectUploadsController < ActiveStorage::BaseController
    before_action :sanitize_filename_param

    def create
      blob = ActiveStorage::Blob.create_before_direct_upload!(
        byte_size: params[:blob][:byte_size],
        checksum: params[:blob][:checksum],
        content_type: params[:blob][:content_type],
        filename: params[:blob][:filename]
      )

      render json: direct_upload_json(blob)
    rescue ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::StatementInvalid
      head :unprocessable_entity
    end

    private

    # Sanitizes the filename parameter before blob creation.
    # Renders unprocessable_entity if sanitization fails.
    def sanitize_filename_param
      return unless params.dig(:blob).present?

      filename = params[:blob][:filename]
      return if filename.nil?

      params[:blob][:filename] = FilenameUtils.sanitize(filename)
    rescue FilenameUtils::InvalidFilenameError
      head :unprocessable_entity
    end

    # Returns JSON representation of the direct upload
    def direct_upload_json(blob)
      {
        id: blob.id,
        key: blob.key,
        filename: blob.filename.to_s,
        content_type: blob.content_type,
        byte_size: blob.byte_size,
        checksum: blob.checksum,
        created_at: blob.created_at.iso8601,
        signed_id: blob.signed_id,
        direct_upload: {
          url: blob.service_url_for_direct_upload,
          headers: blob.service_headers_for_direct_upload
        }
      }
    end
  end
end
