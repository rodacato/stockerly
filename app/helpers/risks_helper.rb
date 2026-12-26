module RisksHelper
  # Why there is no sheet, and where to fix it when it is his to fix.
  def risk_state_sentence(sheet)
    case sheet.state
    when :fund then t("market.riesgos.fondo")
    when :not_listed then t("market.riesgos.otra_autoridad")
    when :no_contact then safe_join([ t("market.riesgos.sin_contacto"), link_to(t("market.riesgos.ponerlo"), admin_settings_path(anchor: "reportes"), class: "underline") ], " ")
    when :not_yet then t("market.riesgos.todavia_no")
    when :unread then safe_join([ t("market.riesgos.sin_resumen"), link_to(t("market.riesgos.ver_asistente"), settings_assistant_path, class: "underline") ], " ")
    end
  end

  def report_name(report) = report.quarterly? ? t("market.riesgos.fuente.trimestral") : t("market.riesgos.fuente.anual")
end
