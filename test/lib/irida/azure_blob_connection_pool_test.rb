# frozen_string_literal: true

require "test_helper"

class AzureBlobConnectionPoolTest < ActiveSupport::TestCase
  test "configures a longer idle_timeout than the azure-blob gem's default" do
    pool = Irida::AzureBlobConnectionPool.new

    assert_kind_of Net::HTTP::Persistent, pool
    assert_equal Irida::AzureBlobConnectionPool::DEFAULT_IDLE_TIMEOUT, pool.idle_timeout
  end

  test "allows overriding idle_timeout via AZURE_BLOB_IDLE_TIMEOUT" do
    ENV["AZURE_BLOB_IDLE_TIMEOUT"] = "42"
    pool = Irida::AzureBlobConnectionPool.new

    assert_equal 42, pool.idle_timeout
  ensure
    ENV.delete("AZURE_BLOB_IDLE_TIMEOUT")
  end

  test "reuses this process's configured ActiveRecord connection pool size" do
    pool = Irida::AzureBlobConnectionPool.new

    assert_equal ActiveRecord::Base.connection_pool.size, pool.pool.size
  end
end
