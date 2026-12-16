# frozen_string_literal: true

# Blob service helper to handle interactions with blobs
module BlobHelper
  def generate_run_directory
    ActiveStorage::Blob.generate_unique_secure_token
  end

  def generate_input_key(run_dir:, filename:, prefix:)
    format("%<run_dir>s/%<prefix>s%<filename>s", run_dir:, filename:, prefix:)
  end

  # Idempotent: if a blob with this key was already composed and persisted by a previous attempt (e.g. a job
  # retry after a transient failure further down the pipeline), reuse it instead of recomposing, since the
  # existing DB row implies the compose into the storage service already completed successfully. GoodJob
  # retries re-enqueue the same job sequentially rather than running it concurrently with itself, so there is
  # no concurrent duplicate execution to guard against here.
  def compose_blob_with_custom_key(blob, key, max_retries = 5)
    existing_blob = ActiveStorage::Blob.find_by(key:)
    return existing_blob if existing_blob

    ActiveStorage::Blob.new(
      key:,
      filename: blob.filename,
      byte_size: blob.byte_size,
      checksum: blob.checksum,
      content_type: blob.content_type,
      identified: true
    ).tap do |copied_blob|
      if Flipper.enabled?(:compose_with_retry)
        compose_with_retry(copied_blob, blob, max_retries)
      else
        copied_blob.compose([ blob.key ])
      end
      copied_blob.save!
    end
  end

  def download_decompress_parse_gziped_json(blob_file_path)
    JSON.parse(
      ActiveSupport::Gzip.decompress(
        storage_service.download(blob_file_path)
      )
    )
  end

  def download_and_make_new_blob(blob_file_path:)
    blob_id = nil
    Tempfile.create do |tempfile|
      # chunked download of blob file so mem doesn't get overwhelmed
      storage_service.download(blob_file_path) do |chunk|
        tempfile.write(chunk.force_encoding("UTF-8"))
      end
      tempfile.rewind
      file_blob = ActiveStorage::Blob.create_and_upload!(
        io: tempfile,
        filename: File.basename(blob_file_path)
      )
      blob_id = file_blob.signed_id
    end

    blob_id
  end

  def blob_key_to_service_path(blob_key, directory: false)
    path = case storage_service.class.to_s
    when "ActiveStorage::Service::AzureBlobService"
             format("az://%<container>s/%<key>s", container: storage_service.container, key: blob_key)
    when "ActiveStorage::Service::S3Service"
             format("s3://%<bucket>s/%<key>s", bucket: storage_service.bucket, key: blob_key)
    when "ActiveStorage::Service::GCSService"
             format("gcs://%<bucket>s/%<key>s", bucket: storage_service.bucket, key: blob_key)
    else
             storage_service.path_for(blob_key)
    end

    path = "#{path}/" if directory

    path
  end

  private

  def storage_service
    @storage_service ||= ActiveStorage::Blob.service
  end

  def compose_with_retry(dest_blob, src_blob, max_retries = 5)
    retries = 0
    begin
      dest_blob.compose([ src_blob.key ])
    rescue Errno::ECONNRESET, Errno::ECONNREFUSED, Net::OpenTimeout, Net::ReadTimeout => e
      raise e unless retries < max_retries

      retries += 1
      sleep 2**retries
      retry
    end
  end
end
