module Administration
  module Queries
    # What the owner has to fix on the instance, worst first; empty when all is well.
    class NeedsAttention < SimpleUseCase
      Item = Data.define(:kind, :subject)

      # What stops updating without each key, as the assets that depend on it.
      KEY_NEEDED_BY = {
        "CoinGecko" => [ { asset_type: :crypto } ],
        "ExchangeRate" => [ { currency: "USD" } ],
        "Banxico" => [ { asset_type: :fixed_income }, { currency: "USD" } ]
      }.freeze

      def call(user:, held: [])
        @held = held
        [ queue, paused, *broken_sources, assistant, *missing_keys, *stale_data, failed_jobs, recovery_codes(user) ].compact
      end

      private

      def item(kind, subject = nil) = Item.new(kind:, subject:)

      def queue = (item(:queue) unless HealthMetrics.queue_attended?)

      def paused = (item(:paused) if paused?)

      def paused? = !SiteConfig.enabled?(PausableSync::KEY, default: true)

      # A source nobody has asked yet is also disconnected; only a failed answer counts.
      def broken_sources
        failed = Integration.where.not(last_failure_at: nil).pluck(:provider_name)
        with_state(:blocked).intersection(failed).sort.map { |provider| item(:source, provider) }
      end

      def assistant
        connection = AssistantConnection.call
        item(:assistant) if connection && connection[:status] == :disconnected && connection[:failure_tag].present?
      end

      def missing_keys
        without_key = with_state(:no_key)
        KEY_NEEDED_BY.filter_map { |provider, assets| item(:key, provider) if without_key.include?(provider) && assets.any? { |kind| chosen.exists?(kind) } }
      end

      # The benchmark is followed for him, so it asks for a key only when he holds it.
      def chosen = Asset.syncing.where.not(symbol: UseCases::Onboarding::LaunchInitialSync::BENCHMARK).or(Asset.syncing.where(symbol: @held))

      # Silence is expected while it is paused, unattended or newer than the wait itself.
      def stale_data
        return [] if paused? || queue

        started = User.minimum(:created_at)
        DataFreshness.stale_for_owner.select { |_, window| started < window.ago }.keys.map { |route| item(:stale, route) }
      end

      def failed_jobs
        count = HealthMetrics.failed_jobs.to_i
        item(:failed_jobs, count) if count.positive?
      end

      def recovery_codes(user) = (item(:recovery_codes) if user.otp_enrolled? && user.unused_recovery_codes_count.zero?)

      def with_state(state) = states.select { |_, current| current == state }.keys

      def states = @states ||= MarketData::Domain::SourceCatalogue.states
    end
  end
end
