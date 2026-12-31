# frozen_string_literal: true

require "test_helper"

class MetadataSortableTest < ActiveSupport::TestCase
  test "metadata_sort orders by the metadata key with numeric collation in the given direction" do
    asc = Sample.metadata_sort("metadatafield1", "asc")
    desc = Sample.metadata_sort("metadatafield1", :desc)

    assert_instance_of Arel::Nodes::Ascending, asc
    assert_instance_of Arel::Nodes::Descending, desc
    assert_equal %("samples"."metadata" ->> 'metadatafield1' collate numeric DESC),
                 Sample.where(id: nil).order(desc).to_sql[/ORDER BY (.*)\z/, 1]
  end
end
