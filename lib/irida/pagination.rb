# frozen_string_literal: true

module Irida
  # Shared pagination constants used to validate and render the Pagy "items per page" options.
  module Pagination
    LIMITS = [ 10, 20, 50, 100 ].freeze
  end
end
