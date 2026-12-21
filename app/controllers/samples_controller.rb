# frozen_string_literal: true

# root controller for samples
class SamplesController < ApplicationController
  before_action :sample, only: %i[show edit]

  def show
    authorize! @sample.project, to: :read_sample?

    redirect_to(namespace_project_sample_path(@sample.project.namespace.parent, @sample.project, @sample))
  end

  def edit
    authorize! @sample.project, to: :update_sample?

    redirect_to(edit_namespace_project_sample_path(@sample.project.namespace.parent, @sample.project, @sample))
  end

  # samples scoped based on namespace
  def list
    @page = params[:page].to_i
    namespace = Namespace.find(params.expect(:namespace_id))
    @samples = authorized_scope(Sample, type: :relation, as: :namespace_samples,
                                        scope_options: { namespace: }).where(id: params[:sample_ids])

    respond_to do |format|
      format.turbo_stream do
        render status: :ok
      end
    end
  end

  private

  def sample
    @sample = Sample.includes(:project).find_by(id: params[:id] || params[:sample_id]) || not_found
  end
end
