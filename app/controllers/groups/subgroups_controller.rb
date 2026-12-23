# frozen_string_literal: true

module Groups
  # Controller actions for group subgroups and projects
  class SubgroupsController < Groups::ApplicationController
    before_action :group, only: %i[index]

    def index
      authorize! @group, to: :read?
      render_subgroup
    end

    private

    def render_subgroup
      # The expanded group may be a namespace shared into the route group rather than a descendant of it,
      # so authorize it directly instead of scoping the lookup to the route group's hierarchy.
      @group = Group.include_route.find(params.expect(:parent_id))
      authorize! @group, to: :read?
      @children = namespace_children.include_route.to_a
      Namespace.preload_row_details([ @group, *@children ], Current.user)
      @level = params[:level].to_i
      @posinset = params[:posinset].to_i
      @setsize = params[:setsize].to_i
      @tabindex = params[:tabindex].to_i
      render :subgroup
    end

    def namespace_children
      @group.children_of_type(
        [
          Namespaces::ProjectNamespace.sti_name, Group.sti_name
        ]
      )
    end
  end
end
