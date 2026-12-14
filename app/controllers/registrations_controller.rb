# frozen_string_literal: true

# Devise registrations controller
class RegistrationsController < Devise::RegistrationsController
  layout "devise"

  before_action :ensure_signup_enabled, only: %i[new create]
  before_action :page_title
  before_action :configure_sign_up_params, :configure_account_update_params

  # GET /resource/sign_up
  def new
    super
  end

  # POST /resource
  def create
    super do
      resource.errors.delete(:'namespace.name') unless resource.persisted?
      resource.errors.delete(:'namespace.path') unless resource.persisted?
      User.sync_system_account_access!(resource) if resource.persisted?
    end
  end

  # GET /resource/edit
  # def edit
  #   super
  # end

  # PUT /resource
  # def update
  #   super
  # end

  # DELETE /resource
  # def destroy
  #   super
  # end

  # GET /resource/cancel
  # Forces the session data which is usually expired after sign
  # in to be expired now. This is useful if the user wants to
  # cancel oauth signing in/up in the middle of the process,
  # removing all OAuth session data.
  # def cancel
  #   super
  # end

  protected

  # If you have extra params to permit, append them to the sanitizer.
  def configure_sign_up_params
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[first_name last_name locale])
  end

  # If you have extra params to permit, append them to the sanitizer.
  def configure_account_update_params
    devise_parameter_sanitizer.permit(:account_update, keys: %i[first_name last_name locale])
  end

  # The path used after sign up.
  # def after_sign_up_path_for(resource)
  #   super(resource)
  # end

  # The path used after sign up for inactive accounts.
  # def after_inactive_sign_up_path_for(resource)
  #   super(resource)
  # end

  def page_title
    @title = t(:'devise.registrations.new.register')
  end

  def ensure_signup_enabled
    return if Irida::CurrentSettings.signup_enabled?

    redirect_to new_user_session_path, alert: t(:'devise.registrations.signup_disabled')
  end
end
