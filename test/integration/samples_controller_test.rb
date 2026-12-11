# frozen_string_literal: true

require "test_helper"

class SamplesControllerTest < ActionDispatch::IntegrationTest
  test "should list samples visible in the originating project's samples table" do
    sign_in users(:john_doe)
    sample1 = samples(:sample1)
    namespace = sample1.project.namespace

    post list_samples_path(format: :turbo_stream), params: {
      page: 1,
      sample_ids: [ sample1.id ],
      namespace_id: namespace.id,
      list_class: "sample"
    }

    assert_response :success
    assert_match sample1.puid, response.body
  end

  test "should exclude samples the user cannot read in that namespace" do
    sign_in users(:micha_doe)
    sample1 = samples(:sample1)
    namespace = sample1.project.namespace

    post list_samples_path(format: :turbo_stream), params: {
      page: 1,
      sample_ids: [ sample1.id ],
      namespace_id: namespace.id,
      list_class: "sample"
    }

    assert_response :success
    assert_no_match sample1.puid, response.body
  end
end
