# frozen_string_literal: true

require "test_helper"

class Attachment::QueryTest < ActiveSupport::TestCase # rubocop:disable Style/ClassAndModuleChildren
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
