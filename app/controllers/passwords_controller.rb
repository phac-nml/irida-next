# frozen_string_literal: true

# Devise Passwords Controller
class PasswordsController < Devise::PasswordsController
  layout "devise"

  prepend_before_action :ensure_password_authentication_enabled!
  before_action :page_title

  # GET /resource/password/new
  # def new
  #   super
  # end

  # POST /resource/password
  # def create
  #   super
  # end

  # GET /resource/password/edit?reset_password_token=abcdef
  # def edit
  #   super
  # end

  # PUT /resource/password
  # def update
  #   super
  # end

  protected

  # def after_resetting_password_path_for(resource)
  #   super(resource)
  # end

  # The path used after sending reset password instructions
  def after_sending_reset_password_instructions_path_for(resource_name)
    new_session_path(resource_name, { locale: params[:locale] || I18n.locale }) if is_navigational_format?
  end

  def ensure_password_authentication_enabled!
    return if Irida::CurrentSettings.password_authentication_enabled?

    respond_to do |format|
      format.html { render "shared/error/not_authorized", status: :forbidden, locals: { authorization_message: "" } }
      format.any { head :forbidden }
    end
  end

  def page_title
    case action_name

    when "new"
      @title = t(:'devise.passwords.new.forgot_password')
    when "edit"
      @title = t(:'devise.passwords.edit.reset_password')
    end
  end
end
