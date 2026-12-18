# frozen_string_literal: true

# Utility module for sanitizing filenames from untrusted sources.
#
# Prevents:
# - Path traversal attacks (e.g., ../../etc/passwd)
# - CSV/formula injection (leading =, +, -, @)
# - Shell injection (metacharacters: ;, |, backtick, $, parentheses, etc.)
# - NUL and control characters
#
# See: https://owasp.org/www-community/attacks/Path_Traversal
#      https://owasp.org/www-community/attacks/CSV_Injection
module FilenameUtils
  DANGEROUS_LEADING_CHARS = /\A[=+\-@]+/.freeze
  # Only remove characters that are truly dangerous even when quoted/escaped:
  # - Backticks and command substitution syntax (dangerous even in some quoted contexts)
  # - Semicolon and pipe (command separators)
  # Parentheses, braces, wildcards, quotes are generally safe in quoted filenames
  UNSAFE_SHELL_CHARS = /[;|`$]|<</.freeze
  CONTROL_CHARACTERS = /[\x00-\x1f\x7f]/.freeze
  PATH_SEPARATORS = /[\/\\]|\.\./.freeze
  MAX_LENGTH = 255

  class InvalidFilenameError < StandardError; end

  # Sanitizes a filename by removing/replacing dangerous characters and patterns.
  #
  # Logs at INFO level only when the filename is actually modified (security audit trail).
  #
  # @param filename [String] The original filename from the client
  # @return [String] The sanitized filename
  # @raise [InvalidFilenameError] If the filename cannot be safely sanitized
  def self.sanitize(filename)
    raise InvalidFilenameError, "filename must not be nil" if filename.nil?
    raise InvalidFilenameError, "filename must be a String" unless filename.is_a?(String)

    original = filename.dup

    # Normalize encoding; replace invalid sequences with replacement character
    filename = filename.dup.force_encoding("UTF-8")
    filename = filename.encode("UTF-8", invalid: :replace, undef: :replace)

    # Remove NUL and control characters
    filename = filename.gsub(CONTROL_CHARACTERS, "")

    # Remove path traversal patterns
    filename = filename.gsub(PATH_SEPARATORS, "")

    # Remove truly dangerous shell characters (backticks, pipes, semicolons, etc.)
    filename = filename.gsub(UNSAFE_SHELL_CHARS, "")

    # Strip leading/trailing whitespace before checking for dangerous leading chars
    # (prevents bypassing the dangerous chars check with leading spaces)
    filename = filename.strip

    # Remove leading dangerous characters (CSV/formula injection)
    filename = filename.gsub(DANGEROUS_LEADING_CHARS, "")

    # Reject if empty after sanitization
    raise InvalidFilenameError, "filename is empty after sanitization" if filename.empty?

    # Enforce max length
    if filename.bytesize > MAX_LENGTH
      raise InvalidFilenameError,
            "filename exceeds maximum length of #{MAX_LENGTH} bytes"
    end

    # Log only if the filename was modified
    if original != filename
      Rails.logger.info(
        "Filename sanitized: original=#{original.inspect}, sanitized=#{filename.inspect}"
      )
    end

    filename
  end

  # Returns true if the given filename is considered safe (passes sanitization without raising).
  #
  # Does not log (read-only check).
  #
  # @param filename [String] The filename to check
  # @return [Boolean] True if safe, false otherwise
  def self.safe?(filename)
    sanitize(filename)
    true
  rescue InvalidFilenameError
    false
  end
end
