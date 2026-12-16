# frozen_string_literal: true

require "test_helper"
require "test_helpers/blob_test_helpers"

class ActiveStorageInitializerTest < ActiveSupport::TestCase
  include BlobTestHelpers

  test "Blob#delete retries and succeeds when storage raises a transient connection error" do
    blob = make_and_upload_blob(
      filepath: "test/fixtures/files/blob_outputs/normal/summary.txt",
      blob_run_directory: ActiveStorage::Blob.generate_unique_secure_token
    )

    call_count = 0
    original_delete = ActiveStorage::Blob.service.method(:delete)
    delete_stub = lambda do |*args, &block|
      call_count += 1
      raise Errno::ECONNRESET, "Connection reset by peer - SSL_connect" if call_count == 1

      original_delete.call(*args, &block)
    end

    ActiveStorage::Blob.service.stub :delete, delete_stub do
      blob.delete
    end

    assert_equal 2, call_count
  end

  test "purging a blob retries and succeeds when storage raises a transient connection error on delete" do
    blob = make_and_upload_blob(
      filepath: "test/fixtures/files/blob_outputs/normal/summary.txt",
      blob_run_directory: ActiveStorage::Blob.generate_unique_secure_token
    )

    call_count = 0
    original_delete = ActiveStorage::Blob.service.method(:delete)
    delete_stub = lambda do |*args, &block|
      call_count += 1
      raise Errno::ECONNRESET, "Connection reset by peer - SSL_connect" if call_count == 1

      original_delete.call(*args, &block)
    end

    ActiveStorage::Blob.service.stub :delete, delete_stub do
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob) do
        ActiveStorage::PurgeJob.perform_later(blob)
      end
    end

    assert_equal 2, call_count
    assert_nil ActiveStorage::Blob.find_by(id: blob.id)
  end
end
