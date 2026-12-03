# frozen_string_literal: true

require "test_helper"

class SamplesQueryRansackTest < ActiveSupport::TestCase
  SAMPLES_QUERY = <<~GRAPHQL
    query($filter: SampleFilter, $orderBy: SampleOrder) {
      samples(filter: $filter, orderBy: $orderBy) {
        nodes {
          name
          description
          id
          puid
          createdAt
          project {
            id
          }
        }
        totalCount
      }
    }
  GRAPHQL

  SAMPLES_WITH_GROUP_QUERY = <<~GRAPHQL
    query($filter: SampleFilter, $group_id: ID!, $orderBy: SampleOrder) {
      samples(filter: $filter, groupId: $group_id, orderBy: $orderBy) {
        nodes {
          name
          description
          id
          puid
          createdAt
          project {
            id
          }
        }
        totalCount
      }
    }
  GRAPHQL

  def setup
    @user = users(:john_doe)
    @sample = samples(:sample1)
    @sample32 = samples(:sample32)
  end

  test "filter samples should work" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { name_or_puid_i_cont: @sample.name } })
    assert_nil result["errors"], "should work and have no errors."
    data = result["data"]["samples"]["nodes"]
    assert_equal 1, data.count
    assert_equal @sample.puid, data[0]["puid"]
  end

  test "filter samples should work with order by" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { name_or_puid_i_cont: "Project 1" },
                                              orderBy: { field: "created_at", direction: "asc" } })
    assert_nil result["errors"], "should work and have no errors."
    data = result["data"]["samples"]["nodes"]
    assert_equal 3, data.count
    assert_equal samples(:sample2).name, data[0]["name"]
    assert_equal samples(:sample2).puid, data[0]["puid"]
    assert_equal samples(:sample1).name, data[1]["name"]
    assert_equal samples(:sample1).puid, data[1]["puid"]
    assert_equal samples(:sample37).name, data[2]["name"]
    assert_equal samples(:sample37).puid, data[2]["puid"]
  end

  test "filter group samples should work" do
    result = IridaSchema.execute(SAMPLES_WITH_GROUP_QUERY,
                                 context: { current_user: @user },
                                 variables: { group_id: groups(:group_one).to_global_id.to_s,
                                              filter: { name_or_puid_i_cont: @sample.name } })
    assert_nil result["errors"], "should work and have no errors."
    data = result["data"]["samples"]["nodes"]
    assert_equal 1, data.count
    assert_equal @sample.puid, data[0]["puid"]
  end

  test "filter group samples should work with order by" do
    result = IridaSchema.execute(SAMPLES_WITH_GROUP_QUERY,
                                 context: { current_user: @user },
                                 variables: { group_id: groups(:group_one).to_global_id.to_s,
                                              orderBy: { field: "created_at", direction: "asc" } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 25, data.count

    assert_equal samples(:sample30).name, data[0]["name"]
    assert_equal samples(:sample30).puid, data[0]["puid"]

    assert_equal samples(:sample29).name, data[1]["name"]
    assert_equal samples(:sample29).puid, data[1]["puid"]

    assert_equal samples(:sample28).name, data[2]["name"]
    assert_equal samples(:sample28).puid, data[2]["puid"]
  end

  test "filter group samples should throw authorization error" do
    result = IridaSchema.execute(SAMPLES_WITH_GROUP_QUERY,
                                 context: { current_user: @user },
                                 variables: { group_id: groups(:group_a).to_global_id.to_s,
                                              filter: { advanced_search: [ [ {
                                                field: "name", operator: "EQUALS", value: @sample.name
                                              } ] ] } })

    assert_not_nil result["errors"], "should not work and have authorization errors."

    assert_equal "You are not authorized to view samples for group #{groups(:group_a).name} on this server.",
                 result["errors"].first["message"]

    data = result["data"]["samples"]

    assert_nil data
  end

  test "filter group samples should throw authorization error due to expired token for uploader access level" do
    user = users(:user_bot_account0)
    token = personal_access_tokens(:user_bot_account0_valid_pat)
    group = groups(:group_one)

    result = IridaSchema.execute(SAMPLES_WITH_GROUP_QUERY,
                                 context: { current_user: user, token: },
                                 variables: { group_id: group.to_global_id.to_s,
                                              filter: { advanced_search: [ [ {
                                                field: "name", operator: "EQUALS", value: @sample.name
                                              } ] ] } })

    assert_not_nil result["errors"], "should not work and have authorization errors."

    assert_equal "You are not authorized to view samples for group #{group.name} on this server.",
                 result["errors"].first["message"]

    data = result["data"]["samples"]

    assert_nil data
  end

  test "filter samples using advanced search should work" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "metadata.metadatafield1", operator: "EQUALS", value: "value1"
                                 } ] ] } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 4, data.count
  end

  test "filter samples with ignoring case using advanced search should work" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "metadata.metadatafield1", operator: "EQUALS", value: "Value1"
                                 } ] ] } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 4, data.count
  end

  test "filter samples with non-existent metadata key using advanced search should work" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "non_existent", operator: "EXISTS"
                                 } ] ] } })

    assert_not_nil result["errors"], "should work and have no errors."

    assert_equal "filter.advanced_search.0.0.field: 'non_existent' is an invalid metadata field",
                 result["errors"].first["message"]

    data = result["data"]["samples"]

    assert_nil data
  end

  test "filter samples with an array of values using advanced search should work" do
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "name", operator: "IN", value: [ "Project 1 Sample 1", "Project 1 Sample 2" ]
                                 } ] ] } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 3, data.count
  end

  test "advanced search with standard field should still work with feature flag enabled" do
    Flipper.enable(:advanced_search_metadata_operators)
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "name", operator: "IN", value: [ "Project 1 Sample 1", "Project 1 Sample 2" ]
                                 } ] ] } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 3, data.count
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
  end

  test "advanced search with metadata operator" do
    Flipper.enable(:advanced_search_metadata_operators)
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "metadata.metadatafield1", operator: "TEXT_EQUALS", value: "Value1"
                                 } ] ] } })

    assert_nil result["errors"], "should work and have no errors."

    data = result["data"]["samples"]["nodes"]

    assert_equal 4, data.count
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
  end

  test "filtering metadata with standard operators and feature flags" do
    result1 = IridaSchema.execute(SAMPLES_QUERY,
                                  context: { current_user: @user },
                                  variables: { filter: { advanced_search: [ [ {
                                    field: "metadata.metadatafield1", operator: "EQUALS", value: "Value1"
                                  } ] ] } })

    assert_nil result1["errors"], "should work and have no errors."

    data = result1["data"]["samples"]["nodes"]

    assert_equal 4, data.count

    Flipper.enable(:advanced_search_metadata_operators)

    result2 = IridaSchema.execute(SAMPLES_QUERY,
                                  context: { current_user: @user },
                                  variables: { filter: { advanced_search: [ [ {
                                    field: "metadata.metadatafield1", operator: "EQUALS", value: "Value1"
                                  } ] ] } })

    assert_nil result2["errors"], "should work and have no errors."

    data = result2["data"]["samples"]["nodes"]

    assert_equal 4, data.count

    Flipper.enable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
    result3 = IridaSchema.execute(SAMPLES_QUERY,
                                  context: { current_user: @user },
                                  variables: { filter: { advanced_search: [ [ {
                                    field: "metadata.metadatafield1", operator: "EQUALS", value: "Value1"
                                  } ] ] } })

    assert_not_nil result3["errors"], "should work and have no errors."

    assert_equal "filter.advanced_search.0.0.operator: 'EQUALS' is an invalid operator for metadata fields",
                 result3["errors"].first["message"]

    data = result3["data"]["samples"]

    assert_nil data
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
    Flipper.disable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
  end

  test "cannot filter non-metadata field with metadata operator when feature flag is enabled" do
    Flipper.enable(:advanced_search_metadata_operators)
    result = IridaSchema.execute(SAMPLES_QUERY,
                                 context: { current_user: @user },
                                 variables: { filter: { advanced_search: [ [ {
                                   field: "name", operator: "TEXT_EQUALS", value: "Value1"
                                 } ] ] } })

    assert_not_nil result["errors"], "should work and have no errors."

    assert_equal "filter.advanced_search.0.0.operator: 'TEXT_EQUALS' is an invalid operator for " \
                 "non-metadata fields",
                 result["errors"].first["message"]

    data = result["data"]["samples"]

    assert_nil data
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
  end
end
