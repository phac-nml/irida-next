# frozen_string_literal: true

require "test_helper"

module Groups
  module Samples
    class DestroyTest < ActionDispatch::IntegrationTest
      setup do
        @user = users(:john_doe)
        sign_in @user
        @sample1 = samples(:sample1)
        @sample2 = samples(:sample2)
        @sample23 = samples(:sample23)
        @sample69 = samples(:sample69)
        @group1 = groups(:group_one)
      end

      test "should destroy multiple samples at group level" do
        assert_samples_page(@group1, 26)
        assert_difference("Sample.count", -2) do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        assert_redirected_to group_samples_path(@group1)
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.success", count: 2)
        assert_samples_page(@group1, 24)
      end

      test "should not destroy multiple samples at group level with active workflow executions" do
        Flipper.enable(:prevent_sample_deletions_and_transfers_with_active_workflows)
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :unprocessable_content
        assert_samples_page(@group1, 26)
      ensure
        Flipper.disable(:prevent_sample_deletions_and_transfers_with_active_workflows)
      end

      test "should not destroy sample, if it does not belong to the group" do
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "single",
                 deletion: {
                   sample_ids: [ @sample69.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        assert_redirected_to group_samples_path(@group1)
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.no_deleted_samples"), type: :error
        assert_samples_page(@group1, 26)
      end

      test "should not destroy sample, if the current user role is < Owner in group" do
        sign_in users(:marie_dupont)

        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "single",
                 deletion: {
                   sample_ids: [ @sample23.id ]
                 }
               }, as: :turbo_stream
        end

        assert_response :unauthorized
        assert_flash_message I18n.t("action_policy.policy.group.destroy_sample?", name: @group1.name), type: :error
      end

      test "new destroy with proper authorization from group" do
        assert_samples_page(@group1, 26)
        get new_samples_deletions_path,
            params: {
              namespace_id: @group1.id,
              deletion_type: "multiple"
            }, as: :turbo_stream

        assert_response :success
      end

      test "should not get new destroy with role < Owner at group level" do
        sign_in users(:marie_dupont)
        get new_samples_deletions_path,
            params: {
              namespace_id: @group1.id,
              deletion_type: "multiple"
            }, as: :turbo_stream

        assert_response :unauthorized
        assert_flash_message I18n.t("action_policy.policy.group.destroy_sample?", name: @group1.name), type: :error
      end

      test "partially deleting multiple samples at group level" do
        assert_samples_page(@group1, 26)
        assert_difference("Sample.count", -2) do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id, "invalid_sample_id" ]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        assert_redirected_to group_samples_path(@group1)
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.partial_success", deleted: "2/3")
        assert_flash_message I18n.t("samples.deletions.destroy.partial_error", not_deleted: "1/3"), type: :error
        assert_samples_page(@group1, 24)
      end

      test "delete no samples at group level" do
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: %w[invalid_sample_id_1 invalid_sample_id_2 invalid_sample_id_3]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        assert_redirected_to group_samples_path(@group1)
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.no_deleted_samples"), type: :error
        assert_samples_page(@group1, 26)
      end

      test "should not destroy group sample when deletion reason exceeds max length" do
        Flipper.enable(:sample_deletion_reason)
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id ],
                   reason: "a" * 501
                 }
               }, as: :turbo_stream
        end

        assert_response :unprocessable_content
        assert_dialog_error "Reason is too long"
        assert_samples_page(@group1, 26)
      ensure
        Flipper.disable(:sample_deletion_reason)
      end

      test "plural description within delete samples dialog" do
        assert_samples_page(@group1, 26)
        get new_samples_deletions_path,
            params: {
              namespace_id: @group1.id,
              deletion_type: "multiple"
            }, as: :turbo_stream

        assert_response :success
        assert_select 'turbo-stream[target="samples_dialog"]' do
          assert_select "dialog h1", text: I18n.t("samples.deletions.destroy_multiple_confirmation_dialog.title")
        end
      end

      test "samples listing within delete samples dialog" do
        assert_samples_page(@group1, 26)
        get new_samples_deletions_path,
            params: {
              namespace_id: @group1.id,
              deletion_type: "multiple"
            }, as: :turbo_stream

        assert_response :success
        assert_select 'turbo-stream[target="samples_dialog"]' do
          assert_select "turbo-frame#list_selections"
        end
      end

      test "samples listing within delete samples dialog with reason" do
        Flipper.enable(:sample_deletion_reason)
        assert_samples_page(@group1, 26)
        get new_samples_deletions_path,
            params: {
              namespace_id: @group1.id,
              deletion_type: "multiple",
              deletion: {
                reason: "cleanup"
              }
            }, as: :turbo_stream

        assert_response :success
        assert_select 'turbo-stream[target="samples_dialog"]' do
          assert_select "turbo-frame#list_selections"
        end
      ensure
        Flipper.disable(:sample_deletion_reason)
      end

      test "delete samples belonging to group" do
        assert_samples_page(@group1, 26)
        assert_difference("Sample.count", -2) do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id ]
                 }
               }, as: :turbo_stream
        end

        assert_response :redirect
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.success", count: 2)
        assert_samples_page(@group1, 24)
      end

      test "delete samples belonging to group with reason" do
        Flipper.enable(:sample_deletion_reason)
        assert_samples_page(@group1, 26)
        assert_difference("Sample.count", -2) do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id ],
                   reason: "cleanup"
                 }
               }, as: :turbo_stream
        end

        assert_response :redirect
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.success", count: 2)
        assert_samples_page(@group1, 24)
      ensure
        Flipper.disable(:sample_deletion_reason)
      end

      test "prevent sample deletion during active workflow execution" do
        Flipper.enable(:prevent_sample_deletions_and_transfers_with_active_workflows)
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ @sample1.id, @sample2.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :unprocessable_content
        assert_samples_page(@group1, 26)
      ensure
        Flipper.disable(:prevent_sample_deletions_and_transfers_with_active_workflows)
      end

      test "delete group samples with partial success" do
        sample25 = samples(:sample25)
        sample28 = samples(:sample28)
        assert_samples_page(@group1, 26)
        assert_difference("Sample.count", -1) do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ sample25.id, sample28.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.partial_success", deleted: "1/2")
        assert_flash_message I18n.t("samples.deletions.destroy.partial_error", not_deleted: "1/2"), type: :error
        assert_samples_page(@group1, 25)
      end

      test "delete group samples unsuccessfully" do
        sample28 = samples(:sample28)
        assert_samples_page(@group1, 26)
        assert_no_difference("Sample.count") do
          post samples_deletions_path,
               params: {
                 namespace_id: @group1.id,
                 deletion_type: "multiple",
                 deletion: {
                   sample_ids: [ sample28.id ]
                 }
               }, as: :turbo_stream
        end
        assert_response :redirect
        follow_redirect!
        assert_flash_message I18n.t("samples.deletions.destroy.no_deleted_samples"), type: :error
        assert_samples_page(@group1, 26)
      end

      private

      def assert_flash_message(message, type: :success)
        status = I18n.t(type == :success ? "common.statuses.success" : "common.statuses.error")
        assert_select "div[role='alert'][aria-live='assertive'][data-viral--flash-type-value='#{type}']" do
          assert_select "div", "#{status}: #{message}"
        end
      end

      def assert_dialog_error(message)
        assert_select 'turbo-stream[target="samples_dialog"]' do
          assert_select "dialog" do
            assert_select '[data-controller="form-error-summary"]' do
              assert_select "li", text: /#{Regexp.escape(message)}/
            end
          end
        end
      end

      def assert_samples_page(group, count)
        get group_samples_path(group)

        assert_response :success
        assert_select "tbody#samples-table-body tr", count: [ count, 20 ].min
        assert_select "tfoot", text: /#{I18n.t('samples.table_component.counts.samples')}:\s*#{count}/
      end
    end
  end
end
