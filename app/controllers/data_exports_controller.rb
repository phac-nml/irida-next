# frozen_string_literal: true

# Controller actions for Data Exports
class DataExportsController < ApplicationController # rubocop:disable Metrics/ClassLength
  include BreadcrumbNavigation
  include Metadata

  before_action :data_export, only: %i[destroy show]
  before_action :data_exports, only: %i[destroy]
  before_action :namespace, only: :new
  before_action :current_page
  before_action :set_tab_variables, only: :show
  before_action :page_title

  TABS = %w[summary preview].freeze

  def index
    all_data_exports = load_data_exports
    @has_data_exports = all_data_exports.any?
    @q = all_data_exports.ransack(params[:q])
    set_default_sort
    @pagy, @data_exports = pagy(@q.result, raise_range_error: true)
  end

  def show
    authorize! @data_export, to: :read_export?

    return if @data_export.manifest.empty? || @data_export.export_type == "linelist"

    @manifest = JSON.parse(@data_export.manifest)
  end

  def new
    authorize! @namespace.project, to: :export_data? if @namespace&.project_namespace?
    authorize! @namespace, to: :export_data? if @namespace&.group_namespace?

    @data_export = DataExport.new

    send(export_dialog_render_method)
  end

  def create
    @data_export = DataExports::CreateService.new(current_user, data_export_params).execute

    if @data_export.errors.any?
      render status: :unprocessable_content,
             locals: { type: "alert", message: error_message(@data_export, exclude: [ :basename ]),
                       export_type: data_export_params["export_type"],
                       data_export: @data_export,
                       keep_dialog_open: keep_dialog_open?(@data_export) }
    else
      flash[:success] = t(".success", name: @data_export.name || @data_export.id)
      redirect_to data_export_path(@data_export), status: :see_other
    end
  end

  def redirect
    if params["identifier"].include?("INXT_SAM")
      redirect_to_sample
    elsif params["identifier"].include?("INXT_PRJ")
      redirect_to_project
    else
      redirect_to_workflow_execution
    end
  end

  def destroy
    DataExports::DestroyService.new(@data_export, current_user).execute
    respond_to do |format|
      format.turbo_stream do
        if @data_export.persisted?
          render status: :unprocessable_content,
                 locals: { type: "alert",
                           message: t(".error", name: @data_export.name || @data_export.id) }
        else
          flash[:success] = t(".success", name: @data_export.name || @data_export.id)
          redirect_to data_exports_path
        end
      end
    end
  end

  def list
    @page = params[:page].to_i
    case params[:list_class]
    when "sample"
      namespace = Namespace.find(params.expect(:namespace_id))
      @samples = authorized_scope(Sample, type: :relation, as: :namespace_samples,
                                          scope_options: { namespace: }).where(id: params[:sample_ids])
    when "workflow_execution"
      @workflow_executions = workflow_executions_for_list.where(id: params[:workflow_execution_ids])
    end

    respond_to do |format|
      format.turbo_stream do
        render status: :ok
      end
    end
  end

  private

  # scopes workflow executions for the list based on the analysis_type and originating namespace
  def workflow_executions_for_list
    case params[:analysis_type]
    when "project"
      project_namespace = Namespace.find(params.expect(:namespace_id))
      project = project_namespace.project
      authorize! project, to: :export_data?
      authorized_scope(WorkflowExecution, type: :relation, as: :automated_and_shared, scope_options: { project: })
    when "group"
      group = Group.find(params.expect(:namespace_id))
      authorize! group, to: :export_data?
      authorized_scope(WorkflowExecution, type: :relation, as: :group_shared, scope_options: { group: })
    else
      authorized_scope(WorkflowExecution, type: :relation, as: :user, scope_options: { user: current_user })
    end
  end

  def export_dialog_render_method
    return :render_analysis_single_workflow_export_dialog if analysis_single_workflow_export_dialog?
    return :render_linelist_export_dialog if params[:export_type] == "linelist"

    :render_sample_or_analysis_export_dialog
  end

  def analysis_single_workflow_export_dialog?
    params[:export_type] == "analysis" && params[:single_workflow]
  end

  def render_analysis_single_workflow_export_dialog
    render(
      turbo_stream: turbo_stream.update(
        "export_dialog",
        partial: "new_single_analysis_export_dialog",
        locals: new_locals
      ),
      status: :ok
    )
  end

  def render_linelist_export_dialog
    linelist_dialog = render_to_string(DataExports::LinelistExportDialogComponent.new(**new_locals))
    render(
      turbo_stream: turbo_stream.update("samples_dialog", linelist_dialog),
      status: :ok
    )
  end

  def render_sample_or_analysis_export_dialog
    render(
      turbo_stream: turbo_stream.update(
        params[:export_type] == "analysis" ? "export_dialog" : "samples_dialog",
        partial: "new_#{params[:export_type]}_export_dialog",
        locals: new_locals
      ),
      status: :ok
    )
  end

  def set_default_sort
    @q.sorts = "created_at desc" if @q.sorts.empty?
  end

  def data_export_params
    permitted_attributes = [ :name, :export_type, :email_notification,
                            { export_parameters: [ :linelist_format, :namespace_id, :analysis_type,
                                                  { ids: [], metadata_fields: [], attachment_formats: [] } ] } ]
    permitted_attributes.insert(1, :basename) if Flipper.enabled?(:data_export_custom_basename, current_user)

    params.expect(data_export: permitted_attributes)
  end

  def data_export
    @data_export = DataExport.find(params.expect(:id))
  end

  def data_exports
    @data_exports = load_data_exports
  end

  def load_data_exports
    DataExport.where(user: current_user)
  end

  def namespace
    return unless params[:export_type] == "linelist"

    @namespace = Namespace.find(params.expect(:namespace_id))
  end

  def current_page
    @current_page = t(:'general.default_sidebar.data_exports')
  end

  def set_tab_variables
    requested_tab = params[:tab]

    @tab = if requested_tab == "preview" && preview_tab_available?
             "preview"
    else
             "summary"
    end

    @tab_index = @tab == "preview" ? 1 : 0
  end

  def context_crumbs
    @context_crumbs =
      [ {
        name: I18n.t("data_exports.index.title"),
        path: data_exports_path
      } ]
    return unless action_name == "show"

    @context_crumbs +=
      [ {
        name: @data_export.id,
        path: data_export_path(@data_export)
      } ]
  end

  def new_locals
    case params[:export_type]
    when "analysis"
      analysis_locals
    when "sample"
      { open: true, namespace_id: params[:namespace_id], formats: Attachment::FORMAT_REGEX.keys.sort,
        data_export: @data_export, selected: false }
    when "linelist"
      templates = metadata_templates_ancestral.map do |template|
        { id: template.id, name: template.name, fields: template.fields }
      end
      { open: true, namespace_id: params[:namespace_id], namespace: @namespace, templates: templates,
        data_export: @data_export, selected: false }
    else
      raise ActionController::BadRequest, "Unsupported data export type: #{params[:export_type]}"
    end
  end

  def analysis_locals
    local = { open: true,
              analysis_type: params["analysis_type"],
              namespace_id: %w[group project].include?(params["analysis_type"]) ? params[:namespace_id] : nil,
              data_export: @data_export,
              selected: false }
    if params[:single_workflow]
      local[:workflow_execution] =
        WorkflowExecution.find(params.expect(:workflow_execution_id))
    end
    local
  end

  def redirect_to_sample
    sample = Sample.find_by(puid: params["identifier"])
    project = Project.find(sample.project_id)
    namespace = project.namespace.parent
    redirect_to namespace_project_sample_path(namespace, project, sample, tab: "files")
  end

  def redirect_to_project
    project = Namespace.find_by(puid: params["identifier"]).project
    redirect_to namespace_project_path(project.parent, project)
  end

  def redirect_to_workflow_execution
    workflow_execution = WorkflowExecution.find_by(id: params["identifier"])
    if workflow_execution.submitter == current_user
      redirect_to workflow_execution_path(workflow_execution)
    else
      namespace = workflow_execution.namespace
      if namespace.type == "Group"
        redirect_to group_workflow_execution_path(namespace, workflow_execution)
      else
        redirect_to namespace_project_workflow_execution_path(namespace.parent, namespace.project, workflow_execution)
      end
    end
  end

  def page_title
    @title = case action_name
    when "index"
               t(:'general.default_sidebar.data_exports').to_s
    when "show"
               "#{t('activerecord.models.data_export.one')}: #{@data_export.name.presence || @data_export.id}"
    else
               t(:'general.default_sidebar.data_exports')
    end
  end

  def preview_tab_available?
    @data_export.manifest.present? && @data_export.status == "ready" && @data_export.export_type != "linelist"
  end

  def max_data_export_size_exceeded?(data_export)
    data_export.errors.details.fetch(:base, []).any? do |error|
      error[:error] == :max_data_export_size_exceeded
    end
  end

  def keep_dialog_open?(data_export)
    max_data_export_size_exceeded?(data_export) || data_export.errors.include?(:basename)
  end
end
