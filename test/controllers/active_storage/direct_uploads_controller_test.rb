# frozen_string_literal: true

require "test_helper"

class ActiveStorage::DirectUploadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:john_doe)
    sign_in @user
    @checksum = "asZ3Yzc2Q5iA5eXIgeTJndf"
  end

  def direct_upload_params(filename, byte_size: 1024)
    {
      blob: {
        filename:,
        byte_size:,
        checksum: @checksum,
        content_type: "text/plain"
      }
    }
  end

  # Benign filenames
  def test_create_with_benign_filename
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("report.pdf")

    assert_response :success
    data = JSON.parse(response.body)
    assert_equal "report.pdf", data["filename"]
    assert_not_nil data["signed_id"]
  end

  def test_create_with_unicode_filename
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("données_2024-12-03.csv")

    assert_response :success
    data = JSON.parse(response.body)
    assert_equal "données_2024-12-03.csv", data["filename"]
  end

  def test_create_with_hyphenated_filename
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file-with-dashes_v1.txt")

    assert_response :success
    data = JSON.parse(response.body)
    assert_equal "file-with-dashes_v1.txt", data["filename"]
  end

  # Path traversal attacks
  def test_create_with_path_traversal_forward_slash
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("../../etc/passwd")

    assert_response :success
    data = JSON.parse(response.body)
    # Path separators should be removed
    assert_equal "etcpasswd", data["filename"]
  end

  def test_create_with_path_traversal_backslash
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("..\\..\\windows\\system32\\config\\sam")

    assert_response :success
    data = JSON.parse(response.body)
    # Backslashes and path separators should be removed
    assert_equal "windowssystem32configsam", data["filename"]
  end

  def test_create_with_mixed_path_traversal
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("../a/b/../c/d.txt")

    assert_response :success
    data = JSON.parse(response.body)
    # All path patterns should be removed
    assert_equal "abcd.txt", data["filename"]
  end

  # CSV/Formula injection
  def test_create_with_leading_equal_sign
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("=SYSTEM('calc')")

    assert_response :success
    data = JSON.parse(response.body)
    # Leading = should be removed
    assert_equal "SYSTEM('calc')", data["filename"]
  end

  def test_create_with_leading_plus_sign
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("+SUM_data")

    assert_response :success
    data = JSON.parse(response.body)
    # Leading + should be removed
    assert_equal "SUM_data", data["filename"]
  end

  def test_create_with_leading_minus_sign
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("-test.txt")

    assert_response :success
    data = JSON.parse(response.body)
    # Leading - should be removed
    assert_equal "test.txt", data["filename"]
  end

  def test_create_with_leading_at_sign
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("@SUM_data_v2")

    assert_response :success
    data = JSON.parse(response.body)
    # Leading @ should be removed
    assert_equal "SUM_data_v2", data["filename"]
  end

  def test_create_with_multiple_leading_dangerous_chars
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("===IMPORT('data')")

    assert_response :success
    data = JSON.parse(response.body)
    # Multiple leading = should all be removed
    assert_equal "IMPORT('data')", data["filename"]
  end

  # Shell injection
  def test_create_with_semicolon
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file; rm -rf /")

    assert_response :success
    data = JSON.parse(response.body)
    # Semicolon should be removed
    assert_equal "file rm -rf", data["filename"]
  end

  def test_create_with_pipe
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file | cat /etc/passwd")

    assert_response :success
    data = JSON.parse(response.body)
    # Pipe should be removed
    assert_equal "file  cat etcpasswd", data["filename"]
  end

  def test_create_with_backticks
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file`whoami`.txt")

    assert_response :success
    data = JSON.parse(response.body)
    # Backticks should be removed
    assert_equal "filewhoami.txt", data["filename"]
  end

  def test_create_with_dollar_substitution
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file$(whoami).txt")

    assert_response :success
    data = JSON.parse(response.body)
    # $ should be removed, but parentheses preserved (safe in quoted context)
    assert_equal "file(whoami).txt", data["filename"]
  end

  # Control characters
  def test_create_with_nul_byte
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file\x00name.txt")

    assert_response :success
    data = JSON.parse(response.body)
    # NUL byte should be removed
    assert_equal "filename.txt", data["filename"]
  end

  def test_create_with_control_characters
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("file\t\n\rname.txt")

    assert_response :success
    data = JSON.parse(response.body)
    # Control characters should be removed
    assert_equal "filename.txt", data["filename"]
  end

  # Combined attacks
  def test_create_with_combined_path_and_shell_injection
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("../../etc/passwd; cat data")

    assert_response :success
    data = JSON.parse(response.body)
    # Both path separators and semicolon should be removed
    assert_equal "etcpasswd cat data", data["filename"]
  end

  def test_create_with_combined_csv_and_path_injection
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("=IMPORT(../../../etc/passwd)")

    assert_response :success
    data = JSON.parse(response.body)
    # Leading = and path separators should be removed
    assert_equal "IMPORT(etcpasswd)", data["filename"]
  end

  # Edge cases
  def test_create_with_oversized_filename_in_params
    # Create a filename that becomes oversized after sanitization is attempted
    large_filename = "a" * 300
    post "/rails/active_storage/direct_uploads", params: direct_upload_params(large_filename)

    # Should reject due to length exceeding 255 bytes
    assert_response :unprocessable_entity
  end

  def test_create_with_empty_filename
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("")

    # Empty filename should fail sanitization
    assert_response :unprocessable_entity
  end

  def test_create_with_whitespace_only_filename
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("   ")

    # Whitespace-only filename should become empty after strip
    assert_response :unprocessable_entity
  end

  def test_create_with_all_dangerous_chars_removed
    # This filename has only characters that will be removed
    post "/rails/active_storage/direct_uploads", params: direct_upload_params("===")

    # Should fail because filename becomes empty
    assert_response :unprocessable_entity
  end

  def test_create_with_missing_filename
    post "/rails/active_storage/direct_uploads",
         params: {
           blob: {
             byte_size: 1024,
             checksum: @checksum,
             content_type: "text/plain"
           }
         }

    # Missing filename should fail because ActiveStorage requires it
    # This documents the expected behavior
    assert_response :unprocessable_entity
  end
end
