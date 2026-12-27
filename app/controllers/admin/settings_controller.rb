module Admin
  class SettingsController < BaseController
    TOGGLE_KEYS = %w[maintenance_mode auto_sync_enabled email_notifications_enabled developer_mode usage_tracking].freeze
    # What their readers assume while no row exists.
    ON_BY_DEFAULT = %w[auto_sync_enabled email_notifications_enabled].freeze

    rate_limit to: 5, within: 1.minute, only: %i[trigger_data_source run_maintenance]

    def show
      configs = SiteConfig.where(key: TOGGLE_KEYS).index_by(&:key)

      @maintenance_mode            = enabled?(configs, "maintenance_mode")
      @auto_sync_enabled           = enabled?(configs, "auto_sync_enabled")
      @email_notifications_enabled = enabled?(configs, "email_notifications_enabled")
      @developer_mode              = enabled?(configs, "developer_mode")
      @usage_tracking              = enabled?(configs, "usage_tracking")

      @sec_contact_email = MarketData::Gateways::SecEdgarGateway.contact
      @recent_changes = SiteConfigChange.recent.includes(:admin).limit(8)
      @diagnostics    = build_diagnostics
      @data_sources   = DataSourceRegistry.all
      @integrations   = Integration.all.index_by(&:provider_name)
      @sync_paused          = !SiteConfig.enabled?(PausableSync::KEY, default: true)
      @maintenance_tasks    = Administration::Domain::MaintenanceTasks::ALL
      @maintenance_last_run = SystemLog.where(task_name: @maintenance_tasks.map(&:log_name)).group(:task_name).maximum(:created_at)
    end

    def trigger_data_source
      # nosemgrep: check-unscoped-find -- A lookup in a fixed in-memory registry, not a record.
      source = DataSourceRegistry.find(params[:key].to_sym)
      source.job_class.perform_later(*source.job_args)
      # nosemgrep: avoid-redirect -- Fixed route; only the flash text varies.
      redirect_to admin_settings_path, notice: t(".encolada", source: source.name)
    rescue KeyError
      redirect_to admin_settings_path, alert: t(".desconocida")
    end

    def run_maintenance
      # nosemgrep: check-unscoped-find -- A lookup in a fixed in-memory list, not a record.
      task = Administration::Domain::MaintenanceTasks.find(params[:key])
      task.job_class.perform_later
      # nosemgrep: avoid-redirect -- Fixed route; only the flash text varies.
      redirect_to admin_settings_path, notice: t(".encolada", task: t("admin.settings.mantenimiento.#{task.key}.nombre"))
    rescue KeyError
      redirect_to admin_settings_path, alert: t(".desconocida")
    end

    # The SEC asks who runs each client. Kept out of the change history: it is a person's address.
    def reports_contact
      email = params[:sec_contact_email].to_s.strip
      return redirect_to admin_settings_path(anchor: "reportes"), alert: t(".correo_invalido") unless email.empty? || email.match?(URI::MailTo::EMAIL_REGEXP)

      key = MarketData::Gateways::SecEdgarGateway::CONTACT_KEY
      email.empty? ? SiteConfig.where(key: key).destroy_all : SiteConfig.set(key, email)
      redirect_to admin_settings_path(anchor: "reportes"), notice: t("admin.settings.flash.guardados")
    end

    def update
      configs = SiteConfig.where(key: TOGGLE_KEYS).index_by(&:key)

      changes = TOGGLE_KEYS.each_with_object([]) do |key, memo|
        next unless params.key?(key)
        new_value = (params[key] == "1").to_s
        old_value = enabled?(configs, key).to_s
        next if old_value == new_value
        memo << [ key, old_value, new_value ]
      end

      SiteConfig.transaction do
        changes.each do |key, old_value, new_value|
          SiteConfig.set(key, new_value == "true")
          SiteConfigChange.create!(key: key, old_value: old_value, new_value: new_value, admin: current_user)
        end
      end

      redirect_to admin_settings_path, notice: t("admin.settings.flash.guardados")
    end

    private

    def enabled?(configs, key)
      configs.key?(key) ? configs[key].value == "true" : ON_BY_DEFAULT.include?(key)
    end

    def build_diagnostics
      {
        version:     Stockerly::VERSION,
        ruby:        RUBY_VERSION,
        rails:       Rails.version,
        environment: Rails.env,
        solid_queue: solid_queue_summary,
        queue_attended: HealthMetrics.queue_attended?,
        cache_entries: HealthMetrics.cache_entries,
        errors_last_24h: ErrorEvent.since(24.hours.ago).sum(:occurrences)
      }
    end

    # Without the worker count a dead queue and a healthy idle one read the
    # same: three zeroes either way.
    def solid_queue_summary
      workers   = HealthMetrics.queue_workers
      active    = HealthMetrics.in_progress_jobs
      failed    = HealthMetrics.failed_jobs
      scheduled = HealthMetrics.scheduled_jobs
      return "—" if [ workers, active, failed, scheduled ].all?(&:nil?)

      detail = t("admin.settings.show.trabajos_detalle",
                 active: active || 0, failed: failed || 0, scheduled: scheduled || 0)
      "#{t('admin.settings.show.trabajos_workers', count: workers.to_i)} · #{detail}"
    rescue StandardError
      "—"
    end
  end
end
