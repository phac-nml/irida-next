# frozen_string_literal: true

require "test_helper"

class CurrentTest < ActiveSupport::TestCase
  test "user and token are only set for the duration of a request" do
    user = users(:john_doe)
    token = personal_access_tokens(:john_doe_valid_pat)

    Current.set(user:, token:) do
      assert_equal [ user, token ], [ Current.user, Current.token ]
    end

    assert_nil Current.user
    assert_nil Current.token
  end
end
