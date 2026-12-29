# frozen_string_literal: true

require "test_helper"

class Attachment::QueryTest < ActiveSupport::TestCase # rubocop:disable Style/ClassAndModuleChildren
  setup do
    @sample_b = samples(:sampleB)
    @forward = attachments(:attachmentPEFWD1)
    @reverse = attachments(:attachmentPEREV1)
  end

  test "groups_attributes= builds Attachment search groups and conditions" do
    query = Attachment::Query.new(groups_attributes: {
                                    "0" => { "conditions_attributes" => {
                                      "0" => { "field" => "filename", "operator" => "=", "value" => "a.txt" }
                                    } }
                                  })

    assert query.advanced_query?
    assert_instance_of Attachment::SearchGroup, query.groups.sole
    assert_instance_of Attachment::SearchCondition, query.groups.sole.conditions.sole
  end

  test "results hide reverse reads of a single attachable unless a filter is requested" do
    results = Attachment::Query.new(attachables: [ @sample_b ]).results

    assert_includes results, @forward
    assert_not_includes results, @reverse
    assert(results.all? { |attachment| attachment.attachable == @sample_b })
  end

  test "results include reverse reads when filtering by puid or filename" do
    results = Attachment::Query.new(attachables: [ @sample_b ],
                                    puid_or_file_blob_filename_i_cont: "test_file_rev_1").results

    assert_equal [ @reverse ], results.to_a
  end

  test "results include reverse reads for advanced queries" do
    query = Attachment::Query.new(attachables: [ @sample_b ],
                                  groups_attributes: { "0" => { "conditions_attributes" => {
                                    "0" => { "field" => "id", "operator" => "in", "value" => [ @forward.puid ] }
                                  } } })

    assert_equal [ @forward, @reverse ].sort_by(&:id), query.results.sort_by(&:id)
  end

  test "results for multiple attachables combine each attachable's attachments" do
    sample_a = samples(:sampleA)
    results = Attachment::Query.new(attachables: [ sample_a, @sample_b ]).results

    assert_includes results, attachments(:attachmentA)
    assert_includes results, @forward
    assert_not_includes results, @reverse
  end

  test "results for a single workflow execution use its combined attachments" do
    workflow_execution = workflow_executions(:irida_next_example_completed_with_output)
    results = Attachment::Query.new(attachables: [ workflow_execution ]).results

    assert_includes results, attachments(:workflow_execution_completed_output_attachment)
    assert_includes results, attachments(:samples_workflow_execution_completed_output_attachment)
  end

  test "results use the provided scope over attachables and default to all attachments" do
    scope = Attachment.where(id: @reverse.id)

    assert_equal [ @reverse ], Attachment::Query.new(scope:, attachables: [ @sample_b ]).results.to_a
    assert_equal Attachment.count, Attachment::Query.new.results.count
  end

  test "results sort by blob filename or byte size with an id tie-breaker" do
    attachments = @sample_b.attachments.includes(:file_blob).to_a

    { "file_blob_filename" => ->(attachment) { attachment.file.blob.filename.to_s },
      "file_blob_byte_size" => ->(attachment) { attachment.file.blob.byte_size } }.each do |column, sort_key|
      expected = attachments.sort_by { |attachment| [ sort_key.call(attachment), attachment.id ] }
      asc = Attachment::Query.new(scope: @sample_b.attachments, sort: "#{column} asc").results
      desc = Attachment::Query.new(scope: @sample_b.attachments, sort: "#{column} desc").results

      assert_equal expected.map(&:id), asc.map(&:id), column
      assert_equal expected.reverse.map(&:id), desc.map(&:id), column
    end
  end

  test "apply_sort leaves the scope unsorted without a column or direction" do
    scope = @sample_b.attachments

    query = Attachment::Query.new
    query.column = nil
    assert_same scope, query.send(:apply_sort, scope)

    query = Attachment::Query.new(sort: "file_blob_filename asc")
    query.direction = nil
    assert_same scope, query.send(:apply_sort, scope)
  end

  test "results sort by the requested attachment column" do
    expected = @sample_b.attachments.sort_by { |attachment| [ attachment.puid, attachment.id ] }

    assert_equal expected.map(&:id),
                 Attachment::Query.new(scope: @sample_b.attachments, sort: "puid asc").results.map(&:id)
  end

  test "results default to created_at desc when no sort is given" do
    attachments = @sample_b.attachments.to_a
    assert_operator attachments.size, :>=, 2
    attachments.each_with_index { |attachment, index| attachment.update_columns(created_at: index.days.ago) } # rubocop:disable Rails/SkipsModelValidations

    assert_equal attachments.map(&:id), Attachment::Query.new(scope: @sample_b.attachments).results.map(&:id)
  end

  test "advanced query with multiple groups joins file_blob without wrapping conditions in an id subquery" do
    # Only the first group's condition (filename) needs the file_blob join;
    # Attachment::Query#group_base_scope pre-joins it for every group so the
    # groups stay structurally compatible when combined with `.or`.
    query = Attachment::Query.new(
      groups: [
        Attachment::SearchGroup.new(
          conditions: [ Attachment::SearchCondition.new(field: "filename", operator: "=", value: "a.txt") ]
        ),
        Attachment::SearchGroup.new(
          conditions: [ Attachment::SearchCondition.new(field: "id", operator: "=", value: "test") ]
        )
      ]
    )
    sql = query.send(:advanced_query_scope).to_sql

    assert_equal 1, sql.scan(/SELECT/).size
    assert_not_includes sql, "IN (SELECT"
    assert_equal 1, sql.scan('INNER JOIN "active_storage_blobs"').size
  end
end
