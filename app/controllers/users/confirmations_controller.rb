# frozen_string_literal: true

module Users
  # Devise confirmations controller
  class ConfirmationsController < Devise::ConfirmationsController
    layout "devise"

    before_action :page_title

    # GET /resource/confirmation/new
    # def new
    #   super
    # end

    # POST /resource/confirmation
    # def create
    #   super
    # end

    # GET /resource/confirmation?confirmation_token=abcdef
    # def show
    #   super
    # end

    # protected

    # The path used after resending confirmation instructions.
    # def after_resending_confirmation_instructions_path_for(resource_name)
    #   super(resource_name)
    # end

    # The path used after confirmation.
    # def after_confirmation_path_for(resource_name, resource)
    #   super(resource_name, resource)
    # end

    protected

    def page_title
      @title = t(:'devise.confirmations.new.title')
    end
  end
end
