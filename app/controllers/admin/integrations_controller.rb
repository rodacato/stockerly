module Admin
  class IntegrationsController < BaseController
    rate_limit to: 5, within: 1.minute, only: :refresh_sync

    def index
      @sources = MarketData::Domain::SourceCatalogue.all
      @integrations = Integration.where(provider_name: @sources.map(&:provider)).index_by(&:provider_name)
    end

    def create
      result = Administration::UseCases::Integrations::ConnectProvider.call(
        params: integration_params.to_h
      )

      if result.success?
        redirect_to admin_integrations_path, notice: t("admin.integrations.flash.conectada")
      else
        redirect_to admin_integrations_path, alert: result.failure.last
      end
    end

    def update
      result = Administration::UseCases::Integrations::UpdateProvider.call(
        params: update_params.to_h.merge(id: params[:id].to_i)
      )

      if result.success?
        redirect_to admin_integrations_path, notice: t("admin.integrations.flash.actualizada")
      else
        # nosemgrep: avoid-redirect -- Fixed route; only the flash text varies.
        redirect_to admin_integrations_path, alert: result.failure.last
      end
    end

    def destroy
      result = Administration::UseCases::Integrations::DeleteProvider.call(
        params: { id: params[:id].to_i }
      )

      if result.success?
        redirect_to admin_integrations_path, notice: t("admin.integrations.flash.eliminada")
      else
        # nosemgrep: avoid-redirect -- Fixed route; only the flash text varies.
        redirect_to admin_integrations_path, alert: result.failure.last
      end
    end

    def refresh_sync
      result = Administration::UseCases::Integrations::RefreshSync.call(integration_id: params[:id])

      if result.success?
        redirect_back_or_to(admin_integrations_path, notice: t("admin.integrations.flash.sincronizacion_encolada"))
      else
        redirect_back_or_to(admin_integrations_path, alert: result.failure.last)
      end
    end

    private

    def integration_params
      params.expect(integration: [ :provider_name, :provider_type ])
    end

    def update_params
      params.expect(integration: [ :daily_call_limit, :max_requests_per_minute, :api_key_encrypted ])
    end
  end
end
