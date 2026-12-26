module RisksHelper
  # Why there is no sheet, and where to fix it when it is his to fix.
  def risk_state_sentence(sheet)
    case sheet.state
    when :fund then t("market.riesgos.fondo")
    when :not_listed then t("market.riesgos.otra_autoridad")
    when :no_contact then safe_join([ t("market.riesgos.sin_contacto"), link_to(t("market.riesgos.ponerlo"), admin_settings_path(anchor: "reportes"), class: "underline") ], " ")
    when :not_held then t("market.riesgos.no_la_tienes")
    when :not_yet then t("market.riesgos.todavia_no")
    when :unread then unread_sentence
    end
  end

  def unread_sentence
    connection = Administration::Queries::AssistantConnection.call
    missing = t("market.riesgos.falta_conectar") unless connection&.dig(:status) == :connected
    missing ||= t("market.riesgos.falta_permiso") unless connection&.dig(:read_holdings)
    return t("market.riesgos.sin_resumen") unless missing

    safe_join([ missing, link_to(t("market.riesgos.ver_asistente"), settings_assistant_path, class: "underline") ], " ")
  end

  # Added to what he had written, never in its place.
  def exit_note_with(note, title)
    note.blank? || note.include?(title) ? note.presence || title : "#{note}; #{title}"
  end

  def report_name(report) = report.quarterly? ? t("market.riesgos.fuente.trimestral") : t("market.riesgos.fuente.anual")
end
