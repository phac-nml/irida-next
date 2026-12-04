# frozen_string_literal: true

require "test_helper"

class CreateDirectUploadTest < ActiveSupport::TestCase
  CREATE_DIRECT_UPLOAD_MUTATION = <<~GRAPHQL
    mutation($filename: String!, $contentType: String!, $checksum: String!, $byteSize: BigInt!) {
      createDirectUpload(input: {
        filename: $filename,
        contentType: $contentType,
        checksum: $checksum,
        byteSize: $byteSize
      }) {
        directUpload {
          url,
          headers,
          blobId,
          signedBlobId
        }
      }
    }
  GRAPHQL

  def setup
    @user = users(:john_doe)
    @api_scope_token = personal_access_tokens(:john_doe_valid_pat)
    @read_api_scope_token = personal_access_tokens(:john_doe_valid_read_pat)
  end

  test "createDirectUpload mutation should work with valid params and api scope token" do
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: @user, token: @api_scope_token },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: 123 })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["createDirectUpload"]

    assert_not_empty data, "createDirectUpload should be populated when no authorization errors"
    assert_not_empty data["directUpload"]

    assert_equal '{"Content-Type":"image/jpeg"}', data["directUpload"]["headers"]
    assert_not_empty data["directUpload"]["blobId"]
    assert_not_empty data["directUpload"]["url"]
    assert_not_empty data["directUpload"]["signedBlobId"]
  end

  test "createDirectUpload mutation should work with valid params and api scope token with uploader access level" do
    user = users(:user_bot_account0)
    token = personal_access_tokens(:user_bot_account0_valid_pat)
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: user, token: },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: 123 })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["createDirectUpload"]

    assert_not_empty data, "createDirectUpload should be populated when no authorization errors"
    assert_not_empty data["directUpload"]

    assert_equal '{"Content-Type":"image/jpeg"}', data["directUpload"]["headers"]
    assert_not_empty data["directUpload"]["blobId"]
    assert_not_empty data["directUpload"]["url"]
    assert_not_empty data["directUpload"]["signedBlobId"]
  end

  test "createDirectUpload mutation should not work with read api scope token" do
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: @user, token: @read_api_scope_token },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: 123 })

    assert_not_nil result["errors"], "shouldn't work and have errors."

    error_message = result["errors"][0]["message"]

    assert_equal "You are not authorized to perform this action", error_message
  end

  test "createDirectUpload mutation should not work with negative bytesize" do
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: @user, token: @api_scope_token },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: -123 })

    assert_not_nil result["errors"], "shouldn't work and have errors."

    error_message = result["errors"][0]["message"]

    assert_equal "byteSize must be greater than 0", error_message
  end

  test "createDirectUpload mutation should not work with 0 bytesize" do
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: @user, token: @api_scope_token },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: 0 })

    assert_not_nil result["errors"], "shouldn't work and have errors."

    error_message = result["errors"][0]["message"]

    assert_equal "byteSize must be greater than 0", error_message
  end

  test "createDirectUpload mutation should work with bytesize which overflows 32 bits (type: BigInt!)" do
    result = IridaSchema.execute(CREATE_DIRECT_UPLOAD_MUTATION,
                                 context: { current_user: @user, token: @api_scope_token },
                                 variables: { filename: "dev.to",
                                              contentType: "image/jpeg",
                                              checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
                                              byteSize: 2_233_006_136 })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["createDirectUpload"]

    assert_not_empty data, "createDirectUpload should be populated when no authorization errors"
    assert_not_empty data["directUpload"]

    assert_equal '{"Content-Type":"image/jpeg"}', data["directUpload"]["headers"]
    assert_not_empty data["directUpload"]["blobId"]
    assert_not_empty data["directUpload"]["url"]
    assert_not_empty data["directUpload"]["signedBlobId"]
  end

  # Filename sanitization tests (Step 3)
  def execute_mutation(filename:)
    IridaSchema.execute(
      CREATE_DIRECT_UPLOAD_MUTATION,
      context: { current_user: @user, token: @api_scope_token },
      variables: {
        filename:,
        contentType: "text/plain",
        checksum: "asZ3Yzc2Q5iA5eXIgeTJndf",
        byteSize: 1024
      }
    )
  end

  # Benign filenames
  test "createDirectUpload mutation sanitizes benign filenames" do
    result = execute_mutation(filename: "report.pdf")

    assert_nil result["errors"], "should work with benign filename"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    assert_not_nil blob_id

    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "report.pdf", blob.filename.to_s
  end

  test "createDirectUpload mutation sanitizes unicode filenames" do
    result = execute_mutation(filename: "données_2024.csv")

    assert_nil result["errors"], "should work with unicode filename"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "données_2024.csv", blob.filename.to_s
  end

  # Path traversal attacks
  test "createDirectUpload mutation removes path traversal with forward slash" do
    result = execute_mutation(filename: "../../etc/passwd")

    assert_nil result["errors"], "should sanitize path traversal"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "etcpasswd", blob.filename.to_s
  end

  test "createDirectUpload mutation removes path traversal with backslash" do
    result = execute_mutation(filename: "..\\..\\windows\\system32\\config\\sam")

    assert_nil result["errors"], "should sanitize backslash path traversal"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "windowssystem32configsam", blob.filename.to_s
  end

  test "createDirectUpload mutation removes mixed path traversal" do
    result = execute_mutation(filename: "../a/b/../c/d.txt")

    assert_nil result["errors"], "should sanitize mixed path patterns"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "abcd.txt", blob.filename.to_s
  end

  # CSV/Formula injection
  test "createDirectUpload mutation removes leading equal sign" do
    result = execute_mutation(filename: "=SYSTEM('calc')")

    assert_nil result["errors"], "should sanitize CSV injection"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "SYSTEM('calc')", blob.filename.to_s
  end

  test "createDirectUpload mutation removes leading plus sign" do
    result = execute_mutation(filename: "+SUM_data")

    assert_nil result["errors"], "should sanitize leading plus"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "SUM_data", blob.filename.to_s
  end

  test "createDirectUpload mutation removes leading minus sign" do
    result = execute_mutation(filename: "-test.txt")

    assert_nil result["errors"], "should sanitize leading minus"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "test.txt", blob.filename.to_s
  end

  test "createDirectUpload mutation removes leading at sign" do
    result = execute_mutation(filename: "@SUM_data")

    assert_nil result["errors"], "should sanitize leading at sign"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "SUM_data", blob.filename.to_s
  end

  test "createDirectUpload mutation removes multiple leading dangerous chars" do
    result = execute_mutation(filename: "===IMPORT('data')")

    assert_nil result["errors"], "should sanitize multiple leading dangerous chars"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "IMPORT('data')", blob.filename.to_s
  end

  # Shell injection
  test "createDirectUpload mutation removes semicolon" do
    result = execute_mutation(filename: "file; rm -rf /")

    assert_nil result["errors"], "should sanitize shell injection"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "file rm -rf", blob.filename.to_s
  end

  test "createDirectUpload mutation removes pipe" do
    result = execute_mutation(filename: "file | cat data")

    assert_nil result["errors"], "should sanitize pipe"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "file  cat data", blob.filename.to_s
  end

  test "createDirectUpload mutation removes backticks" do
    result = execute_mutation(filename: "file`whoami`.txt")

    assert_nil result["errors"], "should sanitize backticks"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "filewhoami.txt", blob.filename.to_s
  end

  test "createDirectUpload mutation removes dollar substitution" do
    result = execute_mutation(filename: "file$(whoami).txt")

    assert_nil result["errors"], "should sanitize dollar substitution"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "file(whoami).txt", blob.filename.to_s
  end

  # Control characters
  test "createDirectUpload mutation removes NUL byte" do
    result = execute_mutation(filename: "file\x00name.txt")

    assert_nil result["errors"], "should sanitize NUL byte"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "filename.txt", blob.filename.to_s
  end

  test "createDirectUpload mutation removes control characters" do
    result = execute_mutation(filename: "file\t\n\rname.txt")

    assert_nil result["errors"], "should sanitize control characters"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "filename.txt", blob.filename.to_s
  end

  # Combined attacks
  test "createDirectUpload mutation handles combined path and shell injection" do
    result = execute_mutation(filename: "../../etc/passwd; cat data")

    assert_nil result["errors"], "should sanitize combined attacks"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "etcpasswd cat data", blob.filename.to_s
  end

  test "createDirectUpload mutation handles combined CSV and path injection" do
    result = execute_mutation(filename: "=IMPORT(../../../etc/passwd)")

    assert_nil result["errors"], "should sanitize combined CSV and path injection"
    blob_id = result["data"]["createDirectUpload"]["directUpload"]["blobId"]
    blob = ActiveStorage::Blob.find(blob_id)
    assert_equal "IMPORT(etcpasswd)", blob.filename.to_s
  end

  # Edge cases - invalid filenames
  test "createDirectUpload mutation rejects oversized filename" do
    result = execute_mutation(filename: "a" * 300)

    assert_not_nil result["errors"], "should reject oversized filename"
    error_message = result["errors"][0]["message"]
    assert_includes error_message, "exceeds maximum length"
  end

  test "createDirectUpload mutation rejects empty filename" do
    result = execute_mutation(filename: "")

    assert_not_nil result["errors"], "should reject empty filename"
    error_message = result["errors"][0]["message"]
    assert_includes error_message, "cannot be blank"
  end

  test "createDirectUpload mutation rejects whitespace-only filename" do
    result = execute_mutation(filename: "   ")

    assert_not_nil result["errors"], "should reject whitespace-only filename"
    error_message = result["errors"][0]["message"]
    assert_includes error_message, "empty after sanitization"
  end

  test "createDirectUpload mutation rejects filename with only dangerous chars" do
    result = execute_mutation(filename: "===")

    assert_not_nil result["errors"], "should reject filename with only dangerous chars"
    error_message = result["errors"][0]["message"]
    assert_includes error_message, "empty after sanitization"
  end
end
