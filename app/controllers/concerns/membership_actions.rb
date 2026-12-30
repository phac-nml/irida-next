# frozen_string_literal: true

# Common Members actions
module MembershipActions # rubocop:disable Metrics/ModuleLength
  extend ActiveSupport::Concern

  included do
    before_action proc { namespace }
    before_action proc { member }, only: %i[destroy update edit]
    before_action proc { available_users }, only: %i[new create]
    before_action proc { access_levels }
    before_action proc { context_crumbs }, only: %i[index new]
    before_action proc { tab }, only: %i[index new create]
    before_action proc { view_authorizations }, only: %i[index]
  end

  def index
    authorize! @namespace, to: :member_listing?
    @q = load_members.ransack(params[:members_q], search_key: :members_q)
    @has_members = load_members.size.positive?
    set_default_sort
    @pagy, @members = pagy(@q.result, raise_range_error: true)
    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def new
    authorize! @namespace, to: :create_member? unless @namespace.parent.nil? && @namespace.owner == current_user
    @new_member = Member.new(namespace_id: @namespace.id)

    respond_to do |format|
      format.html do
        render status: :ok
      end
    end
  end

  def create # rubocop:disable Metrics/MethodLength
    authorize! @namespace, to: :create_member? unless @namespace.parent.nil? && @namespace.owner == current_user

    @new_member = Member.new(member_params)
    @new_member.namespace = @namespace
    @new_member.create_member(current_user, true)

    if @new_member.persisted?
      respond_to do |format|
        format.turbo_stream do
          render status: :ok, locals: { member: @new_member, type: "success",
                                        message: t("concerns.membership_actions.create.success",
                                                   user: @new_member.user.email) }
        end
      end
    else
      respond_to do |format|
        format.turbo_stream do
          render status: :unprocessable_content, locals: { member: @new_member, type: "alert",
                                                           message: error_message(@new_member) }
        end
      end
    end
  end

  def destroy # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity
    if current_user != @member.user
      authorize! @namespace, to: :destroy_member?
    end

    @member.destroy_member(current_user)

    if @member.deleted?
      if current_user == @member.user
        flash[:success] = t("concerns.membership_actions.destroy.leave_success", name: @namespace.name)
        if @namespace.group_namespace?
          redirect_to dashboard_groups_path
        else
          redirect_to dashboard_projects_path
        end
      else
        respond_to do |format|
          format.turbo_stream do
            render status: :ok, locals: { member: @member, type: "success",
                                          message: t("concerns.membership_actions.destroy.success",
                                                     user: @member.user.email) }
          end
        end
      end
    else
      message = if @member.user == current_user
                  I18n.t("activerecord.errors.models.member.destroy.last_member_self",
                         namespace_type: @namespace.class.model_name.human)
      else
                  error_message(@member)
      end

      respond_to do |format|
        format.turbo_stream do
          render status: :unprocessable_content, locals: { member: @member, type: "alert",
                                                           message: }
        end
      end
    end
  end

  def edit
    authorize! @namespace, to: :update_member?
    respond_to do |format|
      format.turbo_stream do
        render status: :ok
      end
    end
  end

  def update
    authorize! @namespace, to: :update_member?

    updated = @member.update_member(@namespace, current_user, member_params)

    respond_to do |format|
      if updated
        format.turbo_stream do
          render status: :ok, locals: { member: @member, access_levels: @access_levels, namespace: @namespace,
                                        type: "success",
                                        message: t("concerns.membership_actions.update.success",
                                                   user_email: @member.user.email) }
        end
      else
        format.turbo_stream do
          render status: :unprocessable_content
        end
      end
    end
  end

  private

  def view_authorizations
    @allowed_to = {
      link_namespace_with_group: allowed_to?(:link_namespace_with_group?, @namespace),
      create_member: allowed_to?(:create_member?, @namespace),
      update_member: allowed_to?(:update_member?, @namespace),
      destroy_member: allowed_to?(:destroy_member?, @namespace)
    }
  end

  def access_levels
    @access_levels = Member::AccessLevel.access_level_options_for_user(@namespace, current_user)
  end

  def available_users
    # Remove current user from available users as a user cannot add themselves
    available_users = User.human_users.where.not(id: Member.select(:user_id).where(namespace: @namespace))
                          .where.not(id: current_user.id)

    @available_users = User.where(id: available_users.select(:id) + available_bots.select(:id)).order(:email)
  end

  def available_bots # rubocop:disable Metrics/AbcSize
    member_user_ids = Member.select(:user_id).where(namespace: @namespace)
    namespace_type = @namespace.type

    return User.none unless [ Namespaces::ProjectNamespace.sti_name, Group.sti_name ].include?(namespace_type)

    if namespace_type == Namespaces::ProjectNamespace.sti_name
      @namespace.bots.without_automation_bots.where.not(
        id: member_user_ids
      ).or(
        User.bots.without_automation_bots.where(user_type: User.user_types[:group_bot])
            .where.not(id: member_user_ids)
      )
    elsif namespace_type == Group.sti_name
      User.bots.without_automation_bots.where(user_type: User.user_types[:group_bot])
          .where.not(id: member_user_ids)
    end
  end

  def load_members
    authorized_scope(Member, type: :relation, scope_options: { namespace: @namespace })
  end

  def tab
    @tab = params[:tab]
  end

  def set_default_sort
    @q.sorts = "user_email asc" if @q.sorts.empty?
  end

  protected

  def member_namespace
    raise NotImplementedError
  end

  def authorize_view_members
    raise NotImplementedError
  end

  def authorize_modify_members
    raise NotImplementedError
  end
end
