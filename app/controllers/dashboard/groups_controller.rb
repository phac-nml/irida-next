# frozen_string_literal: true

module Dashboard
  # Dashboard groups controller
  class GroupsController < ApplicationController
    before_action :current_page
    before_action :render_flat_list, only: %i[index]
    before_action :page_title

    def index
      return respond_to { |format| format.turbo_stream { expand_group } } if expanding_group?

      all_groups = authorized_groups
      @q = build_ransack_query(all_groups)
      set_default_sort
      @pagy, @groups = pagy(@q.result.include_route, raise_range_error: true)
      @has_groups = @pagy.count.positive? || (@q.conditions.any? && all_groups.exists?)
      Namespace.preload_row_details(@groups, Current.user)
      set_tab_variables

      respond_to(&:html)
    end

    private

    def build_ransack_query(all_groups)
      if Flipper.enabled?(:global_groups) && params[:public] == "true"
        all_groups.ransack(params[:public_groups_q], search_key: :public_groups_q)
      else
        all_groups.ransack(params[:all_groups_q], search_key: :all_groups_q)
      end
    end

    def set_tab_variables
      @tab = if Flipper.enabled?(:global_groups) && params[:public] == "true"
               "public"
      else
               "private"
      end

      @tab_index = if Flipper.enabled?(:global_groups)
                     @tab == "public" ? 1 : 0
      else
                     0
      end
    end

    def render_flat_list
      params_key = if Flipper.enabled?(:global_groups)
                     params.key?(:public_groups_q) ? :public_groups_q : :all_groups_q
      else
                     :all_groups_q
      end
      @render_flat_list = params.dig(params_key, :name_or_puid_i_cont).present?
    end

    def set_default_sort
      @q.sorts = "created_at desc" if @q.sorts.empty?
    end

    def expanding_group?
      params.key? :parent_id
    end

    def expand_group
      @group = Group.include_route.find(params.expect(:parent_id))
      # Access to a group extends to all of its descendants, so its children need no further checks.
      authorize! @group, to: :read?
      @level = params[:level].to_i
      @posinset = params[:posinset].to_i
      @setsize = params[:setsize].to_i
      @tabindex = params[:tabindex].to_i
      @children = @group.children.include_route.to_a
      Namespace.preload_row_details([ @group, *@children ], Current.user)
      render :group
    end

    def authorized_groups
      if Flipper.enabled?(:global_groups) && params[:public] == "true"
        if @render_flat_list
          authorized_scope(Group, type: :relation, as: :public_groups)
        else
          authorized_scope(Group, type: :relation, as: :public_groups).without_descendants
        end
      elsif @render_flat_list
        authorized_scope(Group, type: :relation)
      else
        authorized_scope(Group, type: :relation).without_descendants
      end
    end

    def current_page
      @current_page = t(:'general.default_sidebar.groups')
    end

    def page_title
      @title = t(:'general.default_sidebar.groups')
    end
  end
end
