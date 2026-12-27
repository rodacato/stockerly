class AuthenticatedController < ApplicationController
  # Before first boot ends only a few screens open, and the app's menu would bounce out of them.
  layout -> { current_user && !current_user.onboarded? ? "onboarding" : "app" }

  helper_method :unless_first_boot

  before_action :check_session_timeout
  before_action :require_authentication
  before_action :redirect_to_onboarding

  private

  def require_authentication
    unless current_user
      redirect_to login_path, info: t("auth.flash.requiere_sesion")
    end
  end

  def redirect_to_onboarding
    return unless current_user
    return if current_user.onboarded?

    redirect_to onboarding_start_path
  end

  # A screen first boot borrows hands him back to it instead of going on into the app.
  def unless_first_boot(path) = current_user.onboarded? ? path : onboarding_notices_path
end
