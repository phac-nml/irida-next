require "w3c_validators"

# Module to deal with W3C Validator
#
# == Usage
#
# Put this file in one of your library-load paths in the test environment.
# Then, in /test/test_helper.rb
#
#   class ActiveSupport::TestCase
#     include TestW3cValidateHelper
#
# You may need to write in your +test_helper.rb+
#
#   require_relative './test_w3c_validate_helper'
#
# == Preparation
#
# Make sure your Gemfile contains:
#
#   group :test do
#     gem 'w3c_validators'
#   end
#
# To use these methods with your local VNU server (Default),
# you must install vnu first (+brew install vnu+ in macOS Homebrew).
#
# Then, start up a local VNU server in a separate terminal with (in the case of Homebrew):
#
#    java -Dnu.validator.servlet.bind-address=127.0.0.1 -cp $HOMEBREW_CELLAR/vnu/`vnu --version`/libexec/vnu.jar \
#      nu.validator.servlet.Main 8888
#
# NOTE1: If +$HOMEBREW_CELLAR+ is not defined, your machine is probably Intel and it is /usr/local/Cellar
# NOTE2: The vnu default server may be http://0.0.0.0:8888/ but vnu warns it will be changed to http://127.0.0.1:8888/
# NOTE3: If the server address is different from the default, you simply give is to the methods in thi module,
#   making sure you include the forward slash '/' at the tail.
module W3cValidationHelpers
  extend ActiveSupport::Concern

  # Default parameters for the methods in this module.
  #
  # @note For +validator_uri+, the trailing "/" is indispensable.
  DEF_W3C_VALIDATOR_PARAMS = {
    use_local: true,
    validator_uri: "http://#{ENV.fetch('VALIDATOR_HOST', '127.0.0.1')}:8888/"
  }.with_indifferent_access

  # The Nu validator silently returns *no* messages for documents above its default
  # +nu.validator.servlet.max-file-size+ (2 MiB), so oversized documents must fail loudly.
  W3C_MAX_DOCUMENT_BYTES = 2 * 1024 * 1024

  # Validation is content-addressed: a document whose normalized HTML has already passed is not
  # re-sent to the validator. The namespace includes this file's digest so changing the ignore
  # filters invalidates every cached pass. Set W3C_VALIDATE_CACHE=0 to disable.
  W3C_CACHE_DIR = Rails.root.join("tmp/cache/w3c-validation", Digest::SHA256.file(__FILE__).hexdigest[0, 16])

  # Failing documents are saved next to Capybara's failure screenshots (uploaded as a CI artifact).
  W3C_FAILURE_DIR = Rails.root.join(ENV.fetch("CAPYBARA_ARTIFACTS", "tmp/capybara"), "w3c")

  # Per-render random values (Capybara server port, CSRF tokens, timestamps, UUID/hex DOM ids)
  # would make otherwise identical pages hash differently. Random tokens are replaced
  # consistently (same token -> same placeholder) so duplicate-id detection is preserved, and the
  # normalized document is what gets validated, so the cache key always matches what passed.
  W3C_RANDOM_TOKEN = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}|(?<![[:alnum:]])\h{16,}(?![[:alnum:]])/
  W3C_SERVER_PORT = %r{(//(?:127\.0\.0\.1|localhost|0\.0\.0\.0|rails-app)):\d+}
  W3C_CSRF_META = /(<meta name="csrf-token" content=")[^"]*/
  W3C_CSRF_INPUT = /(name="authenticity_token"[^>]*?value=")[^"]*|(value=")[^"]*("[^>]*?name="authenticity_token")/
  W3C_ISO_TIMESTAMP = /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)/

  def self.normalize_for_validation(content)
    tokens = {}
    content
      .gsub(W3C_SERVER_PORT, '\1')
      .gsub(W3C_CSRF_META, '\1csrf')
      .gsub(W3C_CSRF_INPUT) { ::Regexp.last_match(1) ? "#{::Regexp.last_match(1)}csrf" : "#{::Regexp.last_match(2)}csrf#{::Regexp.last_match(3)}" }
      .gsub(W3C_ISO_TIMESTAMP) do |timestamp|
        Time.iso8601(timestamp)
        "2000-01-01T00:00:00#{'.000' if ::Regexp.last_match(1)}#{::Regexp.last_match(2)}"
      rescue ArgumentError
        timestamp
      end
      .gsub(W3C_RANDOM_TOKEN) { |token| tokens[token] ||= "r#{tokens.size}" }
  end

  def self.cache_enabled?
    !%w[0 false FALSE f F].include?(ENV.fetch("W3C_VALIDATE_CACHE", "1"))
  end

  def self.cached_pass?(content)
    cache_enabled? && W3C_CACHE_DIR.join(Digest::SHA256.hexdigest(content)).exist?
  end

  def self.record_pass(content)
    return unless cache_enabled?

    FileUtils.mkdir_p(W3C_CACHE_DIR)
    FileUtils.touch(W3C_CACHE_DIR.join(Digest::SHA256.hexdigest(content)))
  end

  # Validates HTML with W3C (vnu) validator
  #
  # If environmental variable SKIP_W3C_VALIDATE is set and not '0' or 'false',
  # validation is skipped.
  #
  # The caller information is printed if fails.
  #
  # If the error message is insufficient, you may simply print out 'response.body',
  # before the calling statement in the caller, or better
  #
  #   @validator.validate_text(response.body).debug_messages.each do |key, value|
  #     puts "#{key}: #{value}"
  #   end
  #
  # (Note that +css_select('table').to_html+ in Controller tests etc may not work well
  # for HTML-debugging purposes because it would filter out invalid HTMLs like stray end tags.)
  #
  # @example to call this for the output of the index method of ArticlesController
  #    w3c_validate "Article index"  # defined in /test/test_w3c_validate_helper.rb (see for debugging help)
  #
  # @option name [String] Identifier for the error message.
  # @param use_local: #see setup_w3c_validator!
  # @param validator_uri: #see setup_w3c_validator!
  def w3c_validate(name = "caller", use_local: nil, validator_uri: DEF_W3C_VALIDATOR_PARAMS[:validator_uri],
                   content: response.body)
    return if ENV["RUBY_LSP_TEST_RUNNER"]
    return if is_env_set_positive?("SKIP_W3C_VALIDATE")

    bind = caller_locations(1, 1)[0] # Ruby 2.0+
    caller_info = format "%s:%d", bind.absolute_path.sub(%r{.*(/test/)}, '\1'), bind.lineno
    # NOTE: bind.label returns "block in <class:TranslationIntegrationTest>"

    assert content.bytesize <= W3C_MAX_DOCUMENT_BYTES,
           "Failed for #{name} (#{caller_info}): document is #{content.bytesize} bytes; the W3C validator " \
           "silently skips documents larger than #{W3C_MAX_DOCUMENT_BYTES} bytes"

    content = W3cValidationHelpers.normalize_for_validation(content)
    return if W3cValidationHelpers.cached_pass?(content)

    ## W3C HTML validation (Costly operation)
    unless instance_variable_defined?(:@validator)
      setup_w3c_validator!(use_local: use_local,
                           validator_uri: validator_uri)
    end
    arerr = @validator.validate_text(content).errors
    arerr = _may_ignore_autocomplete_errors_for_hidden(arerr,
                                                       "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_stray_start_tag_errors_for_turbo_stream(arerr,
                                                            "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_aria_errors_for_div_with_role_row(arerr,
                                                      "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_importmap_integrity_error(arerr, "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_aria_label_on_div_without_role(arerr,
                                                   "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_anchor_positioning_errors(arerr, "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    arerr = _ignore_role_on_table_child_elements(arerr, "Ignores W3C validation errors for #{name} (#{caller_info}): ")
    unless arerr.empty?
      failure_path = W3C_FAILURE_DIR.join("#{name == 'caller' ? self.name : name}-#{SecureRandom.hex(4)}.html".gsub(%r{[^\w.-]}, "_"))
      FileUtils.mkdir_p(W3C_FAILURE_DIR)
      File.write(failure_path, content)
    end
    assert_empty arerr,
                 "Failed for #{name} (#{caller_info}): W3C-HTML-validation-Errors(Size=#{arerr.size}): (" + arerr.map(&:to_s).join(") (") + ")" \
                 "\nValidated document: #{failure_path}"
    W3cValidationHelpers.record_pass(content)
  end

  # Sets up the instance variable +@validator+ for preparation for running {#w3c_validate}
  #
  # Note that +validator_uri+ is ignored unless +use_local+ is true (Def: false).
  #
  # See [TestW3cValidateHelper::DEF_W3C_VALIDATOR_PARAMS] and also the comment for this module
  # for the default +validator_uri+
  #
  # If the optional argument +use_local+ is nil, the environmental variable +USE_W3C_SERVER_VALIDATOR+
  # is read; then, if it is not set or set "0" or "false", +use_local+ is set true,
  # and this method (attempts to) use the local VNU server.  Make sure your local VNU server is
  # up and running (the comment for this module for detail); otherwise,
  # +W3CValidators::ValidatorUnavailable+ exception is raised, perhaps many times.
  #
  # @param use_local: [Boolean, NilClass] If true (Def), use the local server. Otherwise, use the W3C server (use it sensibly!)
  # @param validator_uri: [String, NilClass] read only when use_local is true (Def).
  def setup_w3c_validator!(use_local: nil, validator_uri: DEF_W3C_VALIDATOR_PARAMS[:validator_uri])
    use_local = !is_env_set_positive?("USE_W3C_SERVER_VALIDATOR") if use_local.nil?

    hsin = {}
    hsin[:validator_uri] = validator_uri if use_local
    @validator = W3CValidators::NuValidator.new(**hsin)
  end

  # Botch fix of W3C validation errors for HTMLs generated by button_to
  #
  # On 2022-10-26, W3C validation implemented a check, which may raise an error:
  #
  # > An input element with a type attribute whose value is hidden must not have an autocomplete attribute whose value is on or off.
  #
  # This is particularly the case for HTMLs generated by button_to as of Rails 7.0.4.
  # It seems the implementation in Rails was deliberate to deal with mal-behaviours of
  # Firefox (Github Issue-42610: https://github.com/rails/rails/issues/42610 ).
  #
  # Whatever the reason is, it is highly inconvenient for developers who
  # use W3C validation for their Rails apps.
  #
  # This routine takes a W3C-validation error object (Array) and
  # return the same Array where the specific errors are deleted
  # so that one could still test the other potential errors with the W3C validation.
  # The said errors are recorded with +logger.warn+ (if +prefix+ is given).
  #
  # Note that this routine does nothing *unless* the config parameter
  #   config.ignore_w3c_validate_hidden_autocomplete = true
  # is set in config, e.g., in the file (if for testing use only):
  #   /config/environments/test.rb
  #
  # == References
  #
  # * Stackoverflow: https://stackoverflow.com/questions/74256523/rails-button-to-fails-with-w3c-validator
  # * Github: https://github.com/validator/validator/pull/1458
  # * HTML Spec: https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#autofilling-form-controls:-the-autocomplete-attribute:autofill-anchor-mantle-2
  #
  # @example Usage, maybe in /test/test_helper.rb
  #   # Make sure to write in /config/environments/test.rb
  #   #    config.ignore_w3c_validate_hidden_autocomplete = true
  #   #
  #   bind = caller_locations(1,1)[0]  # Ruby 2.0+
  #   caller_info = sprintf "%s:%d", bind.absolute_path.sub(%r@.*(/test/)@, '\1'), bind.lineno
  #   errors = @validator.validate_text(response.body).errors
  #   prefix = "Ignores W3C validation errors (#{caller_info}): "
  #   errors = _may_ignore_autocomplete_errors_for_hidden(errors, prefix)
  #   assert_empty errors, "Failed in W3C validation: "+errors.map(&:to_s).inspect
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _may_ignore_autocomplete_errors_for_hidden(errs, prefix = "")
    removeds = []
    return errs unless Rails.configuration.ignore_w3c_validate_hidden_autocomplete

    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 165: An “input” element with a “type” attribute whose value is “hidden” must not have an “autocomplete” attribute whose value is “on” or “off”
      if /\AERROR\b.+\binput\b[^a-z]+\belement.+\btype\b.+\bhidden\b.+\bautocomplete\b[^a-z]+\battribute\b/i =~ es.to_s
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    removeds ||= []
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  # Botch fix of W3C validation errors for turbo-stream elements present outside of the body element
  #
  # Turbo Stream elements (e.g., <turbo-stream>) are placed outside of the body element,
  # which is valid according to the HTML specification, but may trigger "Stray start tag"
  # errors in the W3C Nu HTML Checker.
  #
  # This routine takes a W3C-validation error object (Array) and
  # return the same Array where the specific errors are deleted
  # so that one could still test the other potential errors with the W3C validation.
  # The said errors are recorded with +logger.warn+ (if +prefix+ is given).
  #
  # == References
  #
  # * ARIA Spec: https://www.w3.org/TR/wai-aria-1.2/
  # * W3C Validator: https://github.com/validator/validator
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _ignore_stray_start_tag_errors_for_turbo_stream(errs, prefix = "")
    removeds = []
    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 1: Stray start tag “turbo-stream”.
      if /\AERROR\b.+\bStray\b.*\bstart\b.*\btag\b.*\bturbo-stream\b/i =~ es.to_s
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    removeds ||= []
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  # Botch fix of W3C validation errors for divs with role="row" inside role="treegrid"
  #
  # This routine takes a W3C-validation error object (Array) and
  # return the same Array where the specific errors are deleted
  # so that one could still test the other potential errors with the W3C validation.
  # The said errors are recorded with +logger.warn+ (if +prefix+ is given).
  #
  # == References
  #
  # * https://github.com/validator/validator/pull/1751
  # * https://www.w3.org/TR/wai-aria-1.2/#row
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _ignore_aria_errors_for_div_with_role_row(errs, prefix = "")
    removeds = []
    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 640: Attribute "aria-posinset" not allowed on element "div" at this point.
      #   ERROR; line 640: Attribute "aria-setsize" not allowed on element "div" at this point.
      if /\AERROR\b.+\baria-(posinset|setsize)\b.*\bnot\b\s\ballowed\b\s\bon\b\s\belement\b.*\bdiv\b/i =~ es.to_s &&
         /treegrid-row/i =~ es.source
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    removeds ||= []
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  # Botch fix of W3C validation errors for importmap with integrity property
  #
  # The Import Maps specification supports an "integrity" property for Subresource Integrity (SRI),
  # but the W3C Nu HTML Checker has not been updated to recognize this yet. The spec allows:
  #
  #   {
  #     "imports": { ... },
  #     "scopes": { ... },
  #     "integrity": { ... }
  #   }
  #
  # This routine takes a W3C-validation error object (Array) and
  # return the same Array where the specific errors are deleted
  # so that one could still test the other potential errors with the W3C validation.
  # The said errors are recorded with +logger.warn+ (if +prefix+ is given).
  #
  # == References
  #
  # * Import Maps Spec: https://github.com/WICG/import-maps
  # * JSPM Integrity with Import Maps: https://jspm.org/js-integrity-with-import-maps
  # * Rails importmap-rails: https://github.com/rails/importmap-rails
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _ignore_importmap_integrity_error(errs, prefix = "")
    removeds = []
    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 194: A "script" element with a "type" attribute whose value is "importmap" must contain a JSON object with no properties other than "imports" and "scopes".
      if /\AERROR\b.+\bscript\b.*\belement.+\btype\b.*\bimportmap\b.+\bJSON\b\s\bobject\b.+\bimports\b.*\bscopes\b/i =~ es.to_s
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    removeds ||= []
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  def _ignore_anchor_positioning_errors(errs, prefix = "")
    removeds = []
    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 286: CSS: “position-anchor”: Parse Error.
      #   ERROR; line 285: CSS: “anchor-name”: Parse Error.
      if /\AERROR\b.+\bposition-anchor\b.*\bParse\b\s\bError\b\./i =~ es.to_s ||
         /\AERROR\b.+\banchor-name\b.*\bParse\b\s\bError\b\./i =~ es.to_s
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    removeds ||= []
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  # Botch fix of W3C validation errors for aria-label on div elements without appropriate role
  #
  # The W3C Nu HTML Checker recently updated its validation rules to enforce that aria-label
  # attributes should not be used on generic div elements unless they have an appropriate role.
  # This error commonly occurs with Rails form helpers like button_to which may generate
  # wrapper divs with aria-label attributes.
  #
  # This routine takes a W3C-validation error object (Array) and
  # return the same Array where the specific errors are deleted
  # so that one could still test the other potential errors with the W3C validation.
  # The said errors are recorded with +logger.warn+ (if +prefix+ is given).
  #
  # == References
  #
  # * ARIA Spec: https://www.w3.org/TR/wai-aria-1.2/
  # * W3C Validator: https://github.com/validator/validator
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _ignore_aria_label_on_div_without_role(errs, prefix = ""); removeds = nil
    removeds = []
    errs.map do |es|
      # Example of an Error:
      #   ERROR; line 875: The "aria-label" attribute must not be specified on any "div" element unless the element has a "role" value other than "caption", "code", "deletion", "emphasis", "generic", "insertion", "paragraph", "presentation", "strong", "subscript", or "superscript".
      if /\AERROR\b.+\baria-label\b.*\battribute\b.*\bmust\b\s\bnot\b\s\bbe\b\s\bspecified\b\s\bon\b\s\bany\b.*\bdiv\b.*\belement\b.*\bunless\b/i =~ es.to_s
        removeds << es
        nil
      else
        es
      end
    end.compact
  ensure
    # Records it in Logger
    Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
  end

  # Botch fix of W3C validation errors for role attributes on tr/th/td inside a role="grid" table
  #
  # The pathogen DataGrid component uses role="grid" on the table element and explicitly sets
  # role="row", role="columnheader", role="gridcell" on tr/th/td elements for ARIA grid semantics.
  # The W3C Nu HTML Checker flags these as invalid because the native HTML elements already have
  # implicit ARIA roles when inside a table. These role attributes are semantically correct for
  # an accessible data grid, but the validator does not yet support this pattern.
  #
  # == References
  #
  # * ARIA Spec: https://www.w3.org/TR/wai-aria-1.2/#grid
  # * W3C Validator: https://github.com/validator/validator
  #
  # @param errs [Array<W3CValidators::Message>] Output of +@validator.validate_text(response.body).errors+
  # @param prefix [String] Prefix of the warning message recorded with Logger.
  #    If empty, no message is recorded in Logger.
  # @return [Array<String, W3CValidators::Message>]
  def _ignore_role_on_table_child_elements(errs, prefix = "")
    removeds = []
    begin
      errs.map do |es|
        # Example of an Error:
        #   ERROR; line 34532: The "role" attribute must not be used on a "tr" element which has a "table"
        #     ancestor with no "role" attribute, or with a "role" attribute whose value is "table", "grid",
        #     or "treegrid".
        if /\AERROR\b.+\brole\b.*\battribute\b.*\bmust\b\s\bnot\b\s\bbe\b\s\bused\b\s\bon\b\s\ba?\b.*\b(tr|th|td)\b.*\btable\b.*\bancestor\b/i =~ es.to_s
          removeds << es
          nil
        else
          es
        end
      end.compact
    ensure
      Rails.logger.warn(prefix + removeds.map(&:to_s).uniq.inspect) if !removeds.empty? && prefix.present?
    end
  end

  ## Playing safe though this should be defined in /app/helpers/application_helper.rb
  unless method_defined?(:is_env_set_positive?)
    # true if the environmental variable is set and non-false
    def is_env_set_positive?(key)
      ENV.keys.include?(key.to_s) && !(%w[0 false FALSE f F] << "").include?(ENV.fetch(key, nil))
    end
  end
end
