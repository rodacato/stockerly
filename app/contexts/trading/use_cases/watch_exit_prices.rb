module Trading
  module UseCases
    class WatchExitPrices < SimpleUseCase
      # With no price it reads the current one, after the exit is saved, so a sync in between is not missed.
      def call(asset_id:, price: nil)
        asset = Asset.uncached { Asset.find_by(id: asset_id) }
        price ||= asset&.current_price
        return [] unless asset && price.to_d.positive? && Domain::QuoteFreshness.current?(asset)

        held = Portfolio.joins(:positions).merge(Position.open.where(asset: asset))
        reached = ExitPrice.waiting.where(asset: asset, portfolio: held).select { |exit_price| exit_price.reached_by?(price.to_d) }
        reached.select { |exit_price| exit_price.cross!(price.to_d) }.each { |exit_price| notify(exit_price) }
      end

      private

      def notify(exit_price)
        asset = exit_price.asset
        Notifications::UseCases::CreateNotification.call(
          user_id: exit_price.portfolio.user_id,
          title: I18n.t("notificaciones.salidas.titulo", symbol: asset.symbol),
          body: I18n.t("notificaciones.salidas.cuerpo", price: money(exit_price.price), now: money(exit_price.crossed_price), currency: asset.currency),
          notification_type: :alert_triggered,
          notifiable: exit_price,
          path: Rails.application.routes.url_helpers.market_asset_path(asset.symbol)
        )
      end

      def money(amount)
        ActiveSupport::NumberHelper.number_to_delimited(ActiveSupport::NumberHelper.number_to_rounded(amount, precision: 2, strip_insignificant_zeros: true))
      end
    end
  end
end
