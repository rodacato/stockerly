module NavigationHelper
  MAIN_NAV = [
    { key: "panorama", icon: "device_thermostat", path: :dashboard_path, controllers: %w[today dashboard signals] },
    { key: "activos",  icon: "bar_chart",     path: :holdings_path,  controllers: %w[holdings savings savings_statements scheduled_purchases assets portfolios trades trade_imports positions watchlist_items market asset_decisions] },
    { key: "reglas",   icon: "bookmark",      path: :decisions_path, controllers: %w[decisions purchases alerts notifications] },
    { key: "platicalo", icon: "chat",         path: :assistant_path, controllers: %w[assistant/questions assistant/conversations] }
  ].freeze

  OFF_MENU = [
    { key: "discover", controllers: %w[discover] },
    { key: "ajustes",  controllers: %w[settings settings/assistants settings/backups profiles totp_enrollments plans help] }
  ].freeze

  def current_section_key
    (MAIN_NAV + OFF_MENU).find { |item| nav_active?(item) }&.fetch(:key) || "panorama"
  end

  def main_nav_items
    MAIN_NAV.map { |item| item.merge(href: send(item[:path]), active: nav_active?(item)) }
  end

  private

  # Matching on the controller rather than the exact path keeps a tab lit across
  # the screens it owns — /trades belongs to Activos even though the tab links
  # to /portfolio.
  def nav_active?(item)
    item[:controllers].include?(controller_path.delete_prefix("admin/")) ||
      (item[:key] == "ajustes" && controller_path.start_with?("admin/"))
  end
end
