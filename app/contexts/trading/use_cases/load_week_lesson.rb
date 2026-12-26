module Trading
  module UseCases
    # One thing his own purchases show, a different one each week. It describes; whether a
    # purchase was good is not said.
    class LoadWeekLesson < SimpleUseCase
      LEANS_FROM = 40

      Lesson = Data.define(:kind, :data)

      def call(user:, day: LocalDay.today)
        holdings = LoadHoldings.call(user: user)
        return if holdings[:empty]

        lessons = [ leaning(holdings), elsewhere(holdings), unwritten(user.portfolio) ].compact
        lessons[day.cweek % lessons.size] if lessons.any?
      end

      private

      def leaning(holdings)
        top = holdings[:concentration].find { |part| part.kind == :sector }
        Lesson.new(kind: :leaning, data: { sector: top.name, percent: top.percent.round }) if top && top.percent.round >= LEANS_FROM
      end

      def elsewhere(holdings)
        mine, index = [ %i[mine mine_with_sales], %i[index] ].map { |places| holdings[:elsewhere].find { |row| places.include?(row.place) }&.gain }
        Lesson.new(kind: :elsewhere, data: { mine: mine, index: index }) if mine && index
      end

      def unwritten(portfolio)
        held = portfolio.open_positions.joins(:asset).where.not(assets: { asset_type: :fixed_income }).distinct.pluck(:asset_id)
        missing = held.size - portfolio.decisions.reasons.where(asset_id: held).distinct.count(:asset_id)
        Lesson.new(kind: :unwritten, data: { count: missing, total: held.size }) if missing.positive?
      end
    end
  end
end
