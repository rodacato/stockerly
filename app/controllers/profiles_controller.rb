class ProfilesController < AuthenticatedController
  skip_before_action :redirect_to_onboarding, only: :update_preferences

  rate_limit to: 5, within: 1.minute, only: [ :update, :change_password ]

  def update
    result = Identity::UseCases::UpdateInfo.call(
      user: current_user,
      params: profile_params.to_h,
      current_password: params.dig(:profile, :current_password).to_s
    )

    case result
    in Dry::Monads::Success
      redirect_to edit_account_settings_path, notice: t("profiles.flash.actualizado")
    in Dry::Monads::Failure[ :unauthorized, _ ]
      flash.now[:alert] = t("profiles.flash.contrasena_incorrecta")
      @user = current_user
      render "settings/account", status: :unprocessable_content
    in Dry::Monads::Failure[ :validation, errors ]
      flash.now[:alert] = errors.values.flatten.first
      @user = current_user
      render "settings/account", status: :unprocessable_content
    end
  end

  # Dedicated endpoint for the preferred-currency pill in Ajustes. Splitting
  # this out of #update avoids the hidden-field pattern (which risks
  # stale-data overwrites of full_name/email when the profile is open in
  # another tab). UpdateInfo still owns the canonical write — we just pass
  # current values explicitly. The pill commits on select and has no page to
  # land on, so the answer is a status.
  def update_currency
    currency = params.dig(:profile, :preferred_currency).to_s.strip
    return head :unprocessable_content unless Asset::SUPPORTED_CURRENCIES.include?(currency)

    result = Identity::UseCases::UpdateInfo.call(
      user: current_user,
      params: { full_name: current_user.full_name, email: current_user.email, preferred_currency: currency }
    )

    case result
    in Dry::Monads::Success then head :ok
    in Dry::Monads::Failure[ :validation, _errors ] then head :unprocessable_content
    end
  end

  def update_preferences
    Notifications::UseCases::UpdatePreferences.call(
      user: current_user,
      params: preference_params.to_h.symbolize_keys
    )
    head :ok
  rescue ActiveRecord::RecordInvalid
    head :unprocessable_content
  end

  def change_password
    result = Identity::UseCases::ChangePassword.call(user: current_user, params: password_params.to_h)

    case result
    in Dry::Monads::Success
      redirect_to edit_password_settings_path, notice: t("profiles.flash.contrasena_cambiada")
    in Dry::Monads::Failure[ :unauthorized, _ ]
      redirect_to edit_password_settings_path, alert: t("profiles.flash.contrasena_incorrecta")
    in Dry::Monads::Failure[ :validation, errors ]
      redirect_to edit_password_settings_path, alert: errors.values.flatten.first
    end
  end

  private

  def profile_params
    params.expect(profile: [ :full_name, :email, :preferred_currency ])
  end

  def password_params
    params.expect(password_change: [ :current_password, :password, :password_confirmation ])
  end

  def preference_params
    params.permit(:email_digest, :urgent_email, :push, :daily_push)
  end
end
