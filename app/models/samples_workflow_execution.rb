# frozen_string_literal: true

# entity class for Sample
class SamplesWorkflowExecution < ApplicationRecord
  has_logidze
  acts_as_paranoid

  belongs_to :workflow_execution
  belongs_to :sample, optional: true
  has_many_attached :inputs
  has_many :outputs, dependent: :destroy, class_name: "Attachment", as: :attachable

  validates :sample, presence: true, on: :create
  # samplesheet_params is only ever written at creation time (and bulk-inserted via insert_all,
  # bypassing callbacks/validations there too); scoping to :create avoids re-running this validator's
  # GlobalID lookups on every subsequent save of an already-persisted record.
  validates_with WorkflowExecutionSamplesheetParamsValidator, on: :create
end
