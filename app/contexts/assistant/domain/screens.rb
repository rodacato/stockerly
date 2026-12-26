module Assistant
  module Domain
    # Where the question was asked: what the planner is told the screen shows,
    # and what the selector reads when the question does not say.
    module Screens
      DESCRIBED = {
        "panorama" => "Hoy: what waits for the user's answer, how the market is, and what is coming for their holdings.",
        "senales" => "Señales: the indicator signals of the last week for what the user holds and watches.",
        "activos" => "Compras: what the user bought and how it is going.",
        "consolidado" => "Consolidado: the portfolio's value and return over time.",
        "reglas" => "Decisiones: what the user wrote when they decided, and the exits they set.",
        "discover" => "Descubrir: market movers outside what the user follows.",
        "ajustes" => "Ajustes: settings."
      }.freeze

      READS = {
        "panorama" => [ [ "market.pulse", {} ], [ "portfolio.events", {} ] ],
        "senales" => [ [ "signals.recent", {} ] ],
        "activos" => [ [ "portfolio.positions", {} ] ],
        "consolidado" => [ [ "portfolio.positions", {} ] ],
        "reglas" => [ [ "portfolio.decisions", {} ] ]
      }.freeze

      def self.described(screen) = DESCRIBED[screen.to_s]

      def self.reads(screen) = READS.fetch(screen.to_s, [])
    end
  end
end
