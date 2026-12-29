# frozen_string_literal: true

require "test_helper"

class ModelIconsTest < ActiveSupport::TestCase
  PHOSPHOR_ICON_DIR = Rails.root.join("app/assets/svg/icons/phosphor/regular")

  [ Attachment, AutomatedWorkflowExecution, DataExport, Group, Member, NamespaceBot, PersonalAccessToken, Project,
    Sample, User, WorkflowExecution ].each do |model|
    test "#{model.name}.icon resolves to an existing Phosphor icon" do
      icon = model.icon

      assert_kind_of Symbol, icon
      assert PHOSPHOR_ICON_DIR.join("#{icon.to_s.dasherize}.svg").file?,
             "#{model.name}.icon #{icon.inspect} has no SVG in #{PHOSPHOR_ICON_DIR}"
    end
  end
end
