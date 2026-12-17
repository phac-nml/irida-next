# frozen_string_literal: true

# Stable entrypoint for rendering a drop down across UI versions.
class DropdownComponent < Versioning::VersionedComponent
  DEFAULT_VERSION = :v2

  IMPLEMENTATIONS = {
    v2: Dropdown::V2::Component
  }.freeze

  VERSION_RESOLVER = -> { :v2 }
end
