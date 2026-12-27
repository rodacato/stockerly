module SettingsHelper
  def attention_title(item)
    subject = item.kind == :stale ? t("settings.atencion.ruta.#{item.subject}") : item.subject
    t("settings.atencion.#{item.kind}.titulo", subject: subject, count: item.subject.is_a?(Integer) ? item.subject : 1)
  end

  def attention_detail(item)
    return MarketData::Domain::ProviderDirectory.for(item.subject).without if item.kind == :key

    t("settings.atencion.#{item.kind}.detalle")
  end

  def attention_path(item)
    case item.kind
    when :source, :key then admin_integrations_path
    when :assistant then settings_assistant_path
    when :stale then admin_logs_path
    when :failed_jobs then "/admin/jobs"
    when :recovery_codes then settings_path(anchor: "dos_pasos")
    else admin_settings_path
    end
  end
end
