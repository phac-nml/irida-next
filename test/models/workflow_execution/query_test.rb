# frozen_string_literal: true

require "test_helper"

class WorkflowExecution::QueryTest < ActiveSupport::TestCase # rubocop:disable Style/ClassAndModuleChildren
  DEFAULT_METADATA = { "pipeline_id" => "phac-nml/iridanextexample", "workflow_version" => "1.0.0" }.freeze

  setup do
    @namespace = groups(:group_one)
    @workflow_execution1 = workflow_executions(:workflow_execution_valid)
    @workflow_execution2 = workflow_executions(:irida_next_example_completed)
    @workflow_execution3 = workflow_executions(:irida_next_example_error)
    @user = users(:john_doe)
  end

  test "basic search with name_or_id_i_cont" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      name_or_id_i_cont: "valid"
    )
    results = query.send(:ransack_results)
    assert results.include?(@workflow_execution1)
  end

  test "advanced search with single condition" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "=", value: @workflow_execution1.name
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(@workflow_execution1)
  end

  test "advanced search with multiple groups (OR logic)" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      groups: [
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "name", operator: "=", value: @workflow_execution1.name
          ) ]
        ),
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "name", operator: "=", value: @workflow_execution2.name
          ) ]
        )
      ]
    )
    results = query.send(:ransack_results)
    assert results.include?(@workflow_execution1)
    assert results.include?(@workflow_execution2)
  end

  test "advanced search with multiple groups does not wrap conditions in an id subquery" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      groups: [
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "name", operator: "=", value: @workflow_execution1.name
          ) ]
        ),
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "name", operator: "=", value: @workflow_execution2.name
          ) ]
        )
      ]
    )
    sql = query.send(:advanced_query_scope).to_sql

    assert_equal 1, sql.scan(/SELECT/).size
    assert_not_includes sql, "IN (SELECT"
  end

  test "state enum conversion from string to integer" do
    # Test single state string
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "=", value: "completed"
        ) ]
      ) ]
    )
    # Should not raise an error and should convert completed to 5
    assert query.valid?
    results = query.send(:ransack_results)
    assert_not_nil results
    assert results.include?(@workflow_execution2)
  end

  test "state enum conversion from translated label to integer" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "=", value: I18n.t("workflow_executions.state.completed")
        ) ]
      ) ]
    )

    assert query.valid?
    results = query.send(:ransack_results)
    assert_not_nil results
    assert results.include?(@workflow_execution2)
  end

  test "state enum search with in operator and array of state strings" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "in", value: %w[completed initial]
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.send(:ransack_results)
    assert_not_nil results
  end

  test "state enum search with in operator and single state string" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id, @workflow_execution3.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "in", value: "completed"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.send(:ransack_results)
    assert results.include?(@workflow_execution2)
    assert_not results.include?(@workflow_execution3)
  end

  test "metadata field search with dot notation" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "contains", value: "iridanextexample"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.send(:ransack_results)
    assert_not_nil results
  end

  test "sorting by standard field" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      sort: "name asc"
    )
    assert_equal "name", query.column
    assert_equal "asc", query.direction
  end

  test "sorting by metadata field" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      sort: "metadata_pipeline_id desc"
    )
    assert_equal "metadata.pipeline_id", query.column
    assert_equal "desc", query.direction
  end

  # Tests for != operator
  test "not equals operator with regular field" do
    we_completed = workflow_executions(:irida_next_example_completed)
    we_error = workflow_executions(:irida_next_example_error)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_completed.namespace_id, we_error.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "!=", value: we_completed.run_id
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_completed)
    assert results.include?(we_error)
  end

  test "not equals operator with metadata field" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "!=", value: "phac-nml/iridanextexample"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  test "not equals operator with name field" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "!=", value: we_valid.name
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  # Tests for = operator
  test "equals operator with regular field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "=", value: we_valid.run_id
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  test "equals operator with metadata field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "=", value: "phac-nml/iridanextexample"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  test "equals operator with name field case insensitive" do
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "=", value: we_valid.name.upcase
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  # Tests for exists operator
  test "exists operator with metadata field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_null_metadata = workflow_executions(:workflow_execution_with_null_metadata)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_null_metadata.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.start_date", operator: "exists", value: ""
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_with_dates)
    assert_not results.include?(we_null_metadata)
  end

  test "exists operator with regular field" do
    we_with_run_id = workflow_executions(:workflow_execution_valid)
    we_without_run_id = WorkflowExecution.create!(
      name: "Workflow Without Run Id",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: nil,
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_run_id.namespace_id, we_without_run_id.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "exists", value: ""
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_with_run_id)
    assert_not results.include?(we_without_run_id)
  end

  # Tests for in operator with non-enum fields
  test "in operator with regular field" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)
    we_completed = workflow_executions(:irida_next_example_completed)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id, we_completed.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "in", value: [ we_valid.run_id, we_gasclustering.run_id ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert results.include?(we_gasclustering)
    assert_not results.include?(we_completed)
  end

  test "in operator with name field case insensitive" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "in", value: [ we_valid.name.upcase, we_gasclustering.name.upcase ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  test "in operator with enum metadata field uses exact matching" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    # Enum metadata fields (pipeline_id, workflow_version) use exact matching
    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id",
          operator: "in",
          value: [ "phac-nml/iridanextexample", "phac-nml/gasclustering" ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  test "in operator with enum metadata field normalizes case" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id",
          operator: "in",
          value: [ "PHAC-NML/IRIDANEXTEXAMPLE" ]
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
  end

  test "equals operator with enum metadata field normalizes case" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id",
          operator: "=",
          value: "PHAC-NML/IRIDANEXTEXAMPLE"
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
  end

  test "equals operator maps metadata.workflow_name to metadata.pipeline_id" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.workflow_name",
          operator: "=",
          value: "PHAC-NML/IRIDANEXTEXAMPLE"
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
  end

  test "equals operator with workflow_version enum metadata normalizes case" do
    we_prepared = workflow_executions(:irida_next_example_prepared)
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_prepared.namespace_id, we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.workflow_version",
          operator: "=",
          value: "1.0DEV"
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_prepared)
    assert_not results.include?(we_valid)
  end

  test "not_equals operator with enum metadata field normalizes case" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id",
          operator: "!=",
          value: "PHAC-NML/GASCLUSTERING"
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
  end

  test "not_equals operator with workflow_version enum metadata includes null values" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_null_workflow_version = workflow_executions(:workflow_execution_with_null_metadata)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_null_workflow_version.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.workflow_version",
          operator: "!=",
          value: "1.0.3"
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert results.include?(we_null_workflow_version)
  end

  # Tests for not_in operator with non-enum fields
  test "not_in operator with regular field" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)
    we_completed = workflow_executions(:irida_next_example_completed)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id, we_completed.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "not_in", value: [ we_valid.run_id, we_gasclustering.run_id ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
    assert results.include?(we_completed)
  end

  test "not_in operator with name field" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)
    we_completed = workflow_executions(:irida_next_example_completed)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id, we_completed.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "not_in", value: [ we_valid.name, we_gasclustering.name ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert_not results.include?(we_gasclustering)
    assert results.include?(we_completed)
  end

  test "not_in operator with metadata field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "not_in", value: [ "phac-nml/iridanextexample" ]
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    # Should exclude records with pipeline_id = phac-nml/iridanextexample
    assert_not results.include?(we_with_dates)
    assert results.include?(we_with_dates_two)
  end

  test "not_contains operator casts uuid field to text for search" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)
    uuid_fragment = we_valid.id.split("-").first

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "id", operator: "not_contains", value: uuid_fragment
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  test "not_in operator with enum metadata field normalizes case" do
    we_valid = workflow_executions(:workflow_execution_valid)
    we_gasclustering = workflow_executions(:workflow_execution_gasclustering)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id, we_gasclustering.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "not_in", value: [ "PHAC-NML/IRIDANEXTEXAMPLE" ]
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert_not results.include?(we_valid)
    assert results.include?(we_gasclustering)
  end

  # Tests for contains operator with regular fields
  test "contains operator with name field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "valid"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  test "contains operator with run_id field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "run_id", operator: "contains", value: "run_id"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  test "contains operator casts uuid field to text for search" do
    we_valid = workflow_executions(:workflow_execution_valid)
    uuid_fragment = we_valid.id.split("-").first

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "id", operator: "contains", value: uuid_fragment
        ) ]
      ) ]
    )

    results = query.send(:ransack_results)
    assert results.include?(we_valid)
  end

  # Tests for <= operator
  test "less than or equal operator with regular timestamp field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    # Use a future date to ensure we_valid is included
    future_date = 1.year.from_now

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "created_at", operator: "<=", value: future_date
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    # Just verify the query executes and returns a result set
    assert results.is_a?(ActiveRecord::Relation)
    assert results.count >= 0
  end

  test "less than or equal operator with metadata date field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.start_date", operator: "<=", value: "2024-01-20"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_with_dates)
    assert_not results.include?(we_with_dates_two)
  end

  test "less than or equal operator with metadata numeric field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.sample_count", operator: "<=", value: 15
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_with_dates) # 10
    assert_not results.include?(we_with_dates_two) # 25
  end

  # Tests for >= operator
  test "greater than or equal operator with regular timestamp field" do
    we_valid = workflow_executions(:workflow_execution_valid)

    # Use a past date to ensure we_valid is included
    past_date = 1.year.ago

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_valid.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "created_at", operator: ">=", value: past_date
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    # Just verify the query executes and returns a result set
    assert results.is_a?(ActiveRecord::Relation)
    assert results.count >= 0
  end

  test "greater than or equal operator with metadata date field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.start_date", operator: ">=", value: "2024-02-01"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_with_dates)
    assert results.include?(we_with_dates_two)
  end

  test "greater than or equal operator with metadata numeric field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.sample_count", operator: ">=", value: 20
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_with_dates) # 10
    assert results.include?(we_with_dates_two) # 25
  end

  # Tests for special characters and SQL injection prevention
  test "contains operator with percent wildcard character should be escaped" do
    # Create a workflow execution with a name containing %
    we = WorkflowExecution.create!(
      name: "Test%Workflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_percent",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    # Search for literal % character - should only match exact %
    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "%"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)

    # Verify it doesn't match everything (which would happen if % wasn't escaped)
    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "%"
        ) ]
      ) ]
    )
    results2 = query2.send(:ransack_results)
    # Should not match workflow_execution1 if % is properly escaped
    assert_not results2.include?(@workflow_execution1)
  ensure
    we&.destroy
  end

  test "contains operator with underscore wildcard character should be escaped" do
    # Create a workflow execution with a name containing _
    we = WorkflowExecution.create!(
      name: "Test_Workflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_underscore",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    # Search for literal _ character - should only match exact _
    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "_"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)

    # Verify it doesn't match single characters (which would happen if _ wasn't escaped)
    we2 = WorkflowExecution.create!(
      name: "TestXWorkflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_no_underscore",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )
    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "_"
        ) ]
      ) ]
    )
    results2 = query2.send(:ransack_results)
    # Should not match we2 if _ is properly escaped
    assert_not results2.include?(we2)
  ensure
    we&.destroy
    we2&.destroy
  end

  test "contains operator with backslash should be escaped" do
    # Create a workflow execution with a name containing backslash
    we = WorkflowExecution.create!(
      name: 'Test\\Workflow',
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_backslash",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "\\"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)
  ensure
    we&.destroy
  end

  test "not_contains operator with percent wildcard should be escaped" do
    we_with_percent = WorkflowExecution.create!(
      name: "Test%Workflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_with_percent",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )
    we_without_percent = WorkflowExecution.create!(
      name: "TestWorkflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_without_percent",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "not_contains", value: "%"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert_not results.include?(we_with_percent)
    assert results.include?(we_without_percent)
  ensure
    we_with_percent&.destroy
    we_without_percent&.destroy
  end

  test "contains operator with metadata field and special characters" do
    we = WorkflowExecution.create!(
      name: "Test Workflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_metadata_special",
      metadata: DEFAULT_METADATA.merge("special_field" => 'value%with_special\\chars'),
      submitter_id: @user.id
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.special_field", operator: "contains", value: "%with_"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)
  ensure
    we&.destroy
  end

  # Tests for edge cases
  test "in operator with empty array should be handled gracefully" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "in", value: []
        ) ]
      ) ]
    )
    # Should not raise an error
    assert_not query.valid?
  end

  test "not_in operator with empty array should be handled gracefully" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "not_in", value: []
        ) ]
      ) ]
    )
    # Should not raise an error
    assert_not query.valid?
  end

  test "contains operator with empty string" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: ""
        ) ]
      ) ]
    )
    # Empty string should not be valid
    assert_not query.valid?
  end

  test "metadata field with null value and exists operator" do
    we_with_null = WorkflowExecution.create!(
      name: "Test Null Metadata",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_null_meta",
      metadata: DEFAULT_METADATA.merge("field1" => "value1"),
      submitter_id: @user.id
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_null.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.nonexistent_field", operator: "not_exists", value: ""
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we_with_null)
  ensure
    we_with_null&.destroy
  end

  test "in operator with array containing nil values should handle gracefully" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "in", value: [ "valid_name", nil, "" ]
        ) ]
      ) ]
    )
    # Should not raise an error - validator uses compact_blank which removes nil and empty strings
    # Since there's at least one valid value ('valid_name'), the query should be valid
    assert query.valid?
    # The query should execute without errors
    assert_nothing_raised do
      query.send(:ransack_results)
    end
  end

  test "contains operator with unicode characters" do
    we = WorkflowExecution.create!(
      name: "Test™Workflow©",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_unicode",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: "™"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)
  ensure
    we&.destroy
  end

  test "contains operator with leading and trailing spaces" do
    we = WorkflowExecution.create!(
      name: "Test Workflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_spaces",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "contains", value: " Workflow"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    assert results.include?(we)
  ensure
    we&.destroy
  end

  test "not_contains operator with value that should exclude everything" do
    we1 = WorkflowExecution.create!(
      name: "TestWorkflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_1",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )
    we2 = WorkflowExecution.create!(
      name: "ProdWorkflow",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_2",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "name", operator: "not_contains", value: "Workflow"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    # Both should be excluded since both contain 'Workflow'
    assert_not results.include?(we1)
    assert_not results.include?(we2)
  ensure
    we1&.destroy
    we2&.destroy
  end

  test "not_contains operator with nil metadata field should include record" do
    we_with_field = WorkflowExecution.create!(
      name: "WithField",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_with_field",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA.merge("custom_field" => "contains_value")
    )
    we_without_field = WorkflowExecution.create!(
      name: "WithoutField",
      namespace_id: @namespace.id,
      state: :initial,
      run_id: "test_run_without_field",
      submitter_id: @user.id,
      metadata: DEFAULT_METADATA
    )

    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.custom_field", operator: "not_contains", value: "value"
        ) ]
      ) ]
    )
    results = query.send(:ransack_results)
    # Should exclude record with the value
    assert_not results.include?(we_with_field)
    # Should include record without the field (nil metadata field)
    assert results.include?(we_without_field)
  ensure
    we_with_field&.destroy
    we_without_field&.destroy
  end

  # Integration tests using public .results API

  test "state enum conversion with invalid state name handles gracefully" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "=", value: "invalid_state"
        ) ]
      ) ]
    )
    # Should not raise an error even with invalid state
    assert query.valid?
    results = query.results
    assert_not_nil results
  end

  test "state enum search with not_in operator and array of state strings" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id, @workflow_execution3.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "not_in", value: %w[error canceled]
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    assert_not results.include?(@workflow_execution3) # error state should be excluded
  end

  test "state enum search with not_in operator and single state string" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id, @workflow_execution3.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "not_in", value: "completed"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not results.include?(@workflow_execution2)
    assert results.include?(@workflow_execution3)
  end

  test "state enum search with not_in ignores blank values from multi-select submissions" do
    submitted = workflow_executions(:irida_next_example_submitted)
    new_workflow = workflow_executions(:irida_next_example_new)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id, @workflow_execution3.namespace_id,
                      submitted.namespace_id, new_workflow.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state",
          operator: "not_in",
          value: [ "", "initial", "prepared", "submitted", "running", "completing", "error", "canceling", "canceled" ]
        ) ]
      ) ]
    )

    assert query.valid?
    results = query.results
    assert_includes results, @workflow_execution2
    assert_not_includes results, @workflow_execution3
    assert_not_includes results, submitted
    assert_not_includes results, new_workflow
  end

  test "metadata field search with special characters in field names" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "contains", value: "phac-nml"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
  end

  test "metadata field search with not_exists operator for nil values" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.nonexistent_field", operator: "not_exists", value: ""
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
  end

  test "not_contains operator with metadata fields via results" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.pipeline_id", operator: "not_contains", value: "nonexistent"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert results.include?(@workflow_execution1)
  end

  test "complex query with multiple groups and conditions (AND + OR logic)" do
    # Group 1: state = completed
    # Group 2: name contains "valid"
    # These are combined with OR
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      groups: [
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "state", operator: "=", value: "completed"
          ) ]
        ),
        WorkflowExecution::SearchGroup.new(
          conditions: [ WorkflowExecution::SearchCondition.new(
            field: "name", operator: "contains", value: "valid"
          ) ]
        )
      ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    # Should include both workflow_execution1 (has "valid" in name) and workflow_execution2 (completed state)
    assert results.exists?(id: @workflow_execution1.id) || results.exists?(id: @workflow_execution2.id)
  end

  test "pagination with advanced search active" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "in", value: %w[completed initial error]
        ) ]
      ) ]
    )
    pagy, results = query.results(limit: 5, page: 1)
    assert_not_nil pagy
    assert_not_nil results
    assert pagy.is_a?(Pagy)
    assert results.is_a?(ActiveRecord::Relation)
  end

  test "multiple conditions in single group with AND logic" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "state", operator: "=", value: "completed"),
          WorkflowExecution::SearchCondition.new(field: "name", operator: "contains", value: "completed")
        ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    assert results.include?(@workflow_execution2)
  end

  test "three or more conditions in single group" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "state", operator: "=", value: "completed"),
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "=",
                                                 value: "phac-nml/iridanextexample"),
          WorkflowExecution::SearchCondition.new(field: "metadata.start_date", operator: ">=", value: "2024-01-01")
        ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    assert results.include?(we_with_dates)
  end

  test "invalid query returns empty results" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "invalid_field", operator: "=", value: "test"
        ) ]
      ) ]
    )
    assert_not query.valid?
    results = query.results
    assert_equal 0, results.count
  end

  test "range query with >= and <= on same field" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.start_date", operator: ">=", value: "2024-01-01"),
          WorkflowExecution::SearchCondition.new(field: "metadata.start_date", operator: "<=", value: "2024-01-31")
        ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert results.include?(we_with_dates)
    assert_not results.include?(we_with_dates_two)
  end

  test "non-paginated results" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "in", value: %w[completed initial error]
        ) ]
      ) ]
    )
    results = query.results
    assert results.is_a?(ActiveRecord::Relation)
    assert_not results.is_a?(Array)
  end

  test "ransack integration with name_or_id_i_cont and advanced search" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      name_or_id_i_cont: "example",
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "=", value: "completed"
        ) ]
      ) ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    # Should only include completed records with 'example' in name
    assert results.include?(@workflow_execution2)
  end

  test "ransack integration with name_or_id_in" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @workflow_execution1.namespace_id, @workflow_execution2.namespace_id ],
      name_or_id_in: [ @workflow_execution1.name, @workflow_execution2.name ]
    )
    assert query.valid?
    results = query.results
    assert_not_nil results
    assert results.include?(@workflow_execution1)
    assert results.include?(@workflow_execution2)
  end

  test "metadata field with invalid format does not match" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_special = workflow_executions(:workflow_execution_with_special_chars)

    # Test invalid date format
    we_special.update(metadata: we_special.metadata.merge("start_date" => "not-a-date"))

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_special.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.start_date", operator: ">=", value: "2024-01-01"
        ) ]
      ) ]
    )
    results = query.results
    # Only valid dates should match
    assert results.include?(we_with_dates)
    assert_not results.include?(we_special)

    # Test invalid numeric format
    we_special.update(metadata: we_special.metadata.merge("sample_count" => "not-a-number"))

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_special.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "metadata.sample_count", operator: ">=", value: 5
        ) ]
      ) ]
    )
    results = query.results
    # Only valid numbers should match
    assert results.include?(we_with_dates)
    assert_not results.include?(we_special)
  end

  test "sorting with advanced search" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [ WorkflowExecution::SearchCondition.new(
          field: "state", operator: "=", value: "completed"
        ) ]
      ) ],
      sort: "metadata_start_date asc"
    )
    assert query.valid?
    results = query.results.to_a
    # Verify both records are in results
    assert results.include?(we_with_dates)
    assert results.include?(we_with_dates_two)
    # Verify results are sorted by start_date
    we_with_dates_index = results.index(we_with_dates)
    we_with_dates_two_index = results.index(we_with_dates_two)
    assert we_with_dates_index < we_with_dates_two_index,
           "Expected we_with_dates (2024-01-15) before we_with_dates_two (2024-02-01)"
  end

  test "conflicting conditions result in no matches" do
    query = WorkflowExecution::Query.new(
      namespace_ids: [ @namespace.id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "state", operator: "=", value: "completed"),
          WorkflowExecution::SearchCondition.new(field: "state", operator: "=", value: "error")
        ]
      ) ]
    )
    # This should be invalid due to duplicate field conditions
    assert_not query.valid?
  end

  test "results count is accurate for complex query" do
    we_with_dates = workflow_executions(:workflow_execution_with_metadata_dates)
    we_with_dates_two = workflow_executions(:workflow_execution_with_metadata_dates2)

    query = WorkflowExecution::Query.new(
      namespace_ids: [ we_with_dates.namespace_id, we_with_dates_two.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "state", operator: "=", value: "completed"),
          WorkflowExecution::SearchCondition.new(field: "metadata.sample_count", operator: ">=", value: 10)
        ]
      ) ]
    )
    results = query.results
    assert_equal 2, results.count
  end

  test "metadata numeric operators with comparing integers and floats" do
    we1 = workflow_executions(:workflow_execution_with_metadata_dates)
    we2 = workflow_executions(:workflow_execution_with_metadata_dates2)

    query1 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.sample_count",
                                                 operator: "numeric_greater_than_equals",
                                                 value: "11.0")
        ]
      ) ]
    )
    assert query1.advanced_query?
    assert query1.valid?
    results1 = query1.results

    assert_not_includes results1, we1
    assert_includes results1, we2

    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.sample_count", operator: "numeric_less_than_equals",
            value: "25.0"
          )
        ]
      ) ]
    )
    assert query2.advanced_query?
    assert query2.valid?
    results2 = query2.results

    assert_includes results2, we1
    assert_includes results2, we2

    query3 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.file_size", operator: "numeric_equals",
            value: "1024.5"
          )
        ]
      ) ]
    )
    assert query3.advanced_query?
    assert query3.valid?
    results3 = query3.results

    assert_includes results3, we1
    assert_not_includes results3, we2

    query4 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.file_size", operator: "numeric_not_equals",
            value: "1024"
          )
        ]
      ) ]
    )
    assert query4.advanced_query?
    assert query4.valid?
    results4 = query4.results

    assert_includes results4, we1
    assert_includes results4, we2
  end

  test "metadata date operators" do
    we1 = workflow_executions(:workflow_execution_with_metadata_dates)
    we2 = workflow_executions(:workflow_execution_with_metadata_dates2)

    query1 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.start_date", operator: "date_greater_than_equals",
                                                 value: "2024-01-01")
        ]
      ) ]
    )
    assert query1.advanced_query?
    assert query1.valid?
    results1 = query1.results

    assert_includes results1, we1
    assert_includes results1, we2

    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.start_date", operator: "date_less_than_equals",
            value: "2024-01-15"
          )
        ]
      ) ]
    )
    assert query2.advanced_query?
    assert query2.valid?
    results2 = query2.results

    assert_includes results2, we1
    assert_not_includes results2, we2

    query3 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.start_date", operator: "date_equals",
            value: "2024-01-15"
          )
        ]
      ) ]
    )
    assert query3.advanced_query?
    assert query3.valid?
    results3 = query3.results

    assert_includes results3, we1
    assert_not_includes results3, we2

    query4 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(
            field: "metadata.start_date", operator: "date_not_equals",
            value: "2024-01-15"
          )
        ]
      ) ]
    )
    assert query4.advanced_query?
    assert query4.valid?
    results4 = query4.results

    assert_not_includes results4, we1
    assert_includes results4, we2
  end

  test "metadata text operators" do
    we1 = workflow_executions(:workflow_execution_with_metadata_dates)
    we2 = workflow_executions(:workflow_execution_with_metadata_dates2)

    query1 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_in",
                                                 value: [ "phac-nml/iridanextexample", "phac-nml/gasclustering" ])
        ]
      ) ]
    )
    assert query1.advanced_query?
    assert query1.valid?
    results1 = query1.results

    assert_includes results1, we1
    assert_includes results1, we2

    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_not_in",
                                                 value: [ "phac-nml/iridanextexample", "phac-nml/gasclustering" ])
        ]
      ) ]
    )
    assert query2.advanced_query?
    assert query2.valid?
    results2 = query2.results

    assert_not_includes results2, we1
    assert_not_includes results2, we2

    query3 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_contains",
                                                 value: "x")
        ]
      ) ]
    )
    assert query3.advanced_query?
    assert query3.valid?
    results3 = query3.results

    assert_includes results3, we1
    assert_not_includes results3, we2

    query4 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_not_contains",
                                                 value: "x")
        ]
      ) ]
    )
    assert query4.advanced_query?
    assert query4.valid?
    results4 = query4.results

    assert_not_includes results4, we1
    assert_includes results4, we2

    query5 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_equals",
                                                 value: "phac-nml/iridanextexample")
        ]
      ) ]
    )
    assert query5.advanced_query?
    assert query5.valid?
    results5 = query5.results

    assert_includes results5, we1
    assert_not_includes results5, we2

    query6 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_not_equals",
                                                 value: "phac-nml/iridanextexample")
        ]
      ) ]
    )
    assert query6.advanced_query?
    assert query6.valid?
    results6 = query6.results

    assert_not_includes results6, we1
    assert_includes results6, we2
  end

  test "between operators" do
    we1 = workflow_executions(:workflow_execution_with_metadata_dates)
    we2 = workflow_executions(:workflow_execution_with_metadata_dates2)

    query1 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.pipeline_id", operator: "text_between",
                                                 value: [ "phac-nml/h", "phac-nml/j" ])
        ]
      ) ]
    )
    assert query1.advanced_query?
    assert query1.valid?
    results1 = query1.results

    assert_includes results1, we1
    assert_not_includes results1, we2

    query2 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.start_date", operator: "date_between",
                                                 value: %w[2024-01-01 2024-01-31])
        ]
      ) ]
    )
    assert query2.advanced_query?
    assert query2.valid?
    results2 = query2.results

    assert_includes results2, we1
    assert_not_includes results2, we2

    query3 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "metadata.file_size", operator: "numeric_between",
                                                 value: [ "1024", "2048.7" ])
        ]
      ) ]
    )
    assert query3.advanced_query?
    assert query3.valid?
    results3 = query3.results

    assert_includes results3, we1
    assert_not_includes results3, we2

    query4 = WorkflowExecution::Query.new(
      namespace_ids: [ we1.namespace_id, we2.namespace_id ],
      groups: [ WorkflowExecution::SearchGroup.new(
        conditions: [
          WorkflowExecution::SearchCondition.new(field: "name", operator: "between",
                                                 value: %w[workflow_with_metadata_dates workflow_with_metadata_dates_1])
        ]
      ) ]
    )
    assert query4.advanced_query?
    assert query4.valid?
    results4 = query4.results

    assert_includes results4, we1
    assert_not_includes results4, we2
  end
end
